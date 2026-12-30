import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:jiumi_inventory/domain/lan_sync/lan_sync_exceptions.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_network_utils.dart';

/// Exception raised when `GET /sync/events` returns a non-200 HTTP status.
class LanSyncSseHttpException implements Exception {
  const LanSyncSseHttpException(this.statusCode);

  final int statusCode;

  @override
  String toString() => 'LanSyncSseHttpException(statusCode: $statusCode)';
}

typedef LanSyncEventStreamOpener = Stream<LanSyncSseEvent> Function(
  SyncPeerRecord peer,
);

/// Minimal HTTP/SSE client for subscribing to a host's `GET /sync/events`.
///
/// Designed as a clean seam so connection resilience (heartbeat timeout,
/// backoff reconnect, UDP rediscovery, 404/401 fallback) can layer on top
/// without rewriting SSE framing or socket lifecycle management.
class LanSyncEventClient {
  const LanSyncEventClient({
    this.connectionTimeout = const Duration(seconds: 5),
    this.readTimeout = LanSyncProtocol.defaultSseReadTimeout,
  });

  final Duration connectionTimeout;
  final Duration readTimeout;

  Stream<LanSyncSseEvent> openEventStream(SyncPeerRecord peer) {
    final trimmedHost = peer.lastHost.trim();
    final parsedHost = InternetAddress.tryParse(trimmedHost);
    if (parsedHost == null ||
        !isPrivateOrLoopbackAddress(parsedHost) ||
        peer.lastPort <= 0 ||
        peer.lastPort > 65535) {
      return Stream<LanSyncSseEvent>.error(
        const LanSyncException(LanSyncErrorCode.nonPrivateNetwork),
      );
    }

    late final StreamController<LanSyncSseEvent> controller;
    HttpClient? httpClient;
    StreamSubscription<String>? lineSub;
    Timer? readTimeoutTimer;
    var cancelled = false;

    void cancelReadTimer() {
      readTimeoutTimer?.cancel();
      readTimeoutTimer = null;
    }

    void cleanup() {
      cancelled = true;
      cancelReadTimer();
      final sub = lineSub;
      lineSub = null;
      if (sub != null) {
        unawaited(sub.cancel());
      }
      final client = httpClient;
      httpClient = null;
      client?.close(force: true);
    }

    void armReadTimeout() {
      cancelReadTimer();
      if (cancelled || readTimeout <= Duration.zero) return;
      readTimeoutTimer = Timer(readTimeout, () {
        if (cancelled) return;
        if (!controller.isClosed) {
          controller.addError(
            TimeoutException('SSE read timeout', readTimeout),
          );
          unawaited(controller.close());
        }
        cleanup();
      });
    }

    controller = StreamController<LanSyncSseEvent>(
      onListen: () {
        unawaited(() async {
          final client = HttpClient()..connectionTimeout = connectionTimeout;
          httpClient = client;
          try {
            final uri = Uri(
              scheme: 'http',
              host: trimmedHost,
              port: peer.lastPort,
              path: '/sync/events',
            );
            final request = await client.getUrl(uri).timeout(connectionTimeout);
            request.headers.set(
              HttpHeaders.authorizationHeader,
              'Bearer ${peer.pairToken}',
            );
            request.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
            request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');

            final response = await request.close().timeout(connectionTimeout);
            if (cancelled) {
              cleanup();
              return;
            }
            if (response.statusCode != HttpStatus.ok) {
              await response.drain<void>().catchError((_) {});
              if (!cancelled && !controller.isClosed) {
                controller.addError(
                  LanSyncSseHttpException(response.statusCode),
                );
                await controller.close();
              }
              cleanup();
              return;
            }

            String? currentEvent;
            final dataLines = <String>[];

            void dispatchFrame() {
              if (dataLines.isEmpty) {
                currentEvent = null;
                return;
              }
              final eventName = currentEvent ?? 'message';
              final rawData = dataLines.join('\n');
              currentEvent = null;
              dataLines.clear();

              final parsed = LanSyncSseEvent.fromSseData(
                eventName: eventName,
                rawData: rawData,
              );
              if (parsed != null && !cancelled && !controller.isClosed) {
                controller.add(parsed);
              }
            }

            armReadTimeout();
            lineSub = response
                .transform(utf8.decoder)
                .transform(const LineSplitter())
                .listen(
              (line) {
                if (cancelled) return;
                armReadTimeout();
                if (line.isEmpty) {
                  dispatchFrame();
                  return;
                }
                if (line.startsWith(':')) {
                  // SSE comment / heartbeat frame (e.g. `: ping`).
                  return;
                }
                if (line.startsWith('event:')) {
                  currentEvent = line.substring('event:'.length).trim();
                } else if (line.startsWith('data:')) {
                  var value = line.substring('data:'.length);
                  if (value.startsWith(' ')) {
                    value = value.substring(1);
                  }
                  dataLines.add(value);
                }
              },
              onError: (Object error, StackTrace stackTrace) {
                if (!cancelled && !controller.isClosed) {
                  controller.addError(error, stackTrace);
                  unawaited(controller.close());
                }
                cleanup();
              },
              onDone: () {
                if (!cancelled) {
                  dispatchFrame();
                  if (!controller.isClosed) {
                    unawaited(controller.close());
                  }
                }
                cleanup();
              },
              cancelOnError: true,
            );
          } catch (error, stackTrace) {
            if (!cancelled && !controller.isClosed) {
              controller.addError(error, stackTrace);
              await controller.close();
            }
            cleanup();
          }
        }());
      },
      onCancel: () {
        cleanup();
      },
    );

    return controller.stream;
  }
}
