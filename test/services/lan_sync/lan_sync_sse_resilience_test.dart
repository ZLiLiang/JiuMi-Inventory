import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_discovery_transport.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_client.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_event_client.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_foreground_watcher.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_server.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../../support/fake_clock.dart';
import '../../support/fake_lan_sync_support.dart';
import '../../support/test_database.dart';

void main() {
  late TempFileTestDatabase tempHost;
  late TempFileTestDatabase tempClient;
  late FakeClock clockHost;
  late FakeClock clockClient;
  late SyncPeerStore peerStoreHost;
  late SyncPeerStore peerStoreClient;
  late LanSyncServer server;
  late LanSyncClient client;
  late LanSyncEventClient eventClient;

  setUp(() async {
    clockHost = FakeClock(DateTime.utc(2026, 12, 15, 10, 0, 0));
    clockClient = FakeClock(DateTime.utc(2026, 12, 15, 10, 0, 0));

    tempHost = await createTempFileTestDatabase(
      deviceId: 'host-resilience-1',
      clock: clockHost,
    );
    tempClient = await createTempFileTestDatabase(
      deviceId: 'client-resilience-1',
      clock: clockClient,
    );
    await tempHost.db.listWarehouses();
    await tempClient.db.listWarehouses();

    peerStoreHost = SyncPeerStore(
      filePath: p.join(tempHost.directory.path, 'sync_peers.json'),
    );
    peerStoreClient = SyncPeerStore(
      filePath: p.join(tempClient.directory.path, 'sync_peers.json'),
    );

    server = LanSyncServer(
      db: tempHost.db,
      deviceId: 'host-resilience-1',
      deviceName: 'Windows-PC',
      peerStore: peerStoreHost,
      clock: clockHost,
      sseDebounce: const Duration(milliseconds: 40),
      sseMaxWait: const Duration(milliseconds: 120),
    );
    client = LanSyncClient(
      db: tempClient.db,
      deviceId: 'client-resilience-1',
      deviceName: 'Android-Phone',
      peerStore: peerStoreClient,
      clock: clockClient,
    );
    eventClient = const LanSyncEventClient();
  });

  tearDown(() async {
    await server.dispose();
    await tempHost.dispose();
    await tempClient.dispose();
  });

  group('Server SSE connection lifecycle safety', () {
    test(
      'new SSE connection from same peerDeviceId replaces and closes old stream',
      () async {
        final session = await server.start(
          bindAddress: InternetAddress.loopbackIPv4,
          advertisedHost: '127.0.0.1',
          port: 0,
        );
        await client.syncWithPairCode(
          host: '127.0.0.1',
          port: session.port,
          pairCode: session.pairCode,
        );
        final peer = (await peerStoreClient.listPeers()).first;

        final firstHello = Completer<LanSyncSseEvent>();
        final firstDone = Completer<void>();
        final sub1 = eventClient.openEventStream(peer).listen(
          (event) {
            if (event.type == LanSyncSseEventType.hello &&
                !firstHello.isCompleted) {
              firstHello.complete(event);
            }
          },
          onDone: () {
            if (!firstDone.isCompleted) firstDone.complete();
          },
        );
        addTearDown(sub1.cancel);

        await firstHello.future.timeout(const Duration(seconds: 2));
        expect(server.activeSseClientCount, 1);

        // Open a second SSE connection with the same peerDeviceId.
        final secondHello = Completer<LanSyncSseEvent>();
        final secondChange = Completer<LanSyncSseEvent>();
        final sub2 = eventClient.openEventStream(peer).listen((event) {
          if (event.type == LanSyncSseEventType.hello &&
              !secondHello.isCompleted) {
            secondHello.complete(event);
          } else if (event.type == LanSyncSseEventType.change &&
              !secondChange.isCompleted) {
            secondChange.complete(event);
          }
        });
        addTearDown(sub2.cancel);

        await secondHello.future.timeout(const Duration(seconds: 2));
        await firstDone.future.timeout(const Duration(seconds: 2));
        expect(server.activeSseClientCount, 1);

        // Subsequent changes are delivered to the replacement connection.
        server.notifyDataChanged();
        final change =
            await secondChange.future.timeout(const Duration(seconds: 2));
        expect(change.revision, 1);
      },
    );

    test(
      'LanSyncServer.stop() cleanly closes all active SSE streams without hanging',
      () async {
        final session = await server.start(
          bindAddress: InternetAddress.loopbackIPv4,
          advertisedHost: '127.0.0.1',
          port: 0,
        );
        await client.syncWithPairCode(
          host: '127.0.0.1',
          port: session.port,
          pairCode: session.pairCode,
        );
        final peer = (await peerStoreClient.listPeers()).first;

        final hello = Completer<LanSyncSseEvent>();
        final done = Completer<void>();
        final sub = eventClient.openEventStream(peer).listen(
          (event) {
            if (event.type == LanSyncSseEventType.hello && !hello.isCompleted) {
              hello.complete(event);
            }
          },
          onDone: () {
            if (!done.isCompleted) done.complete();
          },
        );
        addTearDown(sub.cancel);

        await hello.future.timeout(const Duration(seconds: 2));
        expect(server.activeSseClientCount, 1);

        await server.stop().timeout(const Duration(seconds: 2));
        await done.future.timeout(const Duration(seconds: 2));
        expect(server.activeSseClientCount, 0);
        expect(server.isRunning, isFalse);
      },
    );
  });

  group('SSE heartbeat keep-alive and read timeout', () {
    test('default protocol constants match 25s heartbeat and 45s read timeout', () {
      expect(
        LanSyncProtocol.defaultSseHeartbeatInterval,
        const Duration(seconds: 25),
      );
      expect(
        LanSyncProtocol.defaultSseReadTimeout,
        const Duration(seconds: 45),
      );
      expect(
        LanSyncProtocol.defaultSseReconnectBaseDelay,
        const Duration(seconds: 2),
      );
      expect(
        LanSyncProtocol.defaultSseReconnectMaxDelay,
        const Duration(seconds: 30),
      );
    });

    test(
      'Windows server sends periodic ": ping" heartbeats keeping Android client alive past readTimeout',
      () async {
        final heartbeatServer = LanSyncServer(
          db: tempHost.db,
          deviceId: 'host-resilience-1',
          deviceName: 'Windows-PC',
          peerStore: peerStoreHost,
          clock: clockHost,
          sseDebounce: const Duration(milliseconds: 30),
          sseMaxWait: const Duration(milliseconds: 90),
          sseHeartbeatInterval: const Duration(milliseconds: 50),
        );
        addTearDown(heartbeatServer.dispose);

        final session = await heartbeatServer.start(
          bindAddress: InternetAddress.loopbackIPv4,
          advertisedHost: '127.0.0.1',
          port: 0,
        );
        await client.syncWithPairCode(
          host: '127.0.0.1',
          port: session.port,
          pairCode: session.pairCode,
        );
        final peer = (await peerStoreClient.listPeers()).first;

        final strictEventClient = const LanSyncEventClient(
          readTimeout: Duration(milliseconds: 140),
        );

        final hello = Completer<LanSyncSseEvent>();
        final change = Completer<LanSyncSseEvent>();
        Object? streamError;
        var streamDone = false;

        final sub = strictEventClient.openEventStream(peer).listen(
          (event) {
            if (event.type == LanSyncSseEventType.hello && !hello.isCompleted) {
              hello.complete(event);
            } else if (event.type == LanSyncSseEventType.change &&
                !change.isCompleted) {
              change.complete(event);
            }
          },
          onError: (Object error) {
            streamError = error;
          },
          onDone: () {
            streamDone = true;
          },
        );
        addTearDown(sub.cancel);

        await hello.future.timeout(const Duration(seconds: 2));

        // Wait well past the 140ms readTimeout; 50ms ": ping\n\n" heartbeats
        // must keep the stream alive without timing out.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(streamError, isNull);
        expect(streamDone, isFalse);

        // Confirm stream is still live by receiving a real change event.
        heartbeatServer.notifyDataChanged();
        final receivedChange =
            await change.future.timeout(const Duration(seconds: 2));
        expect(receivedChange.revision, 1);
      },
    );

    test(
      'Android event client emits TimeoutException when server stops sending events or heartbeats',
      () async {
        final silentServer = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        final openResponses = <HttpResponse>[];
        silentServer.listen((request) {
          request.response.statusCode = HttpStatus.ok;
          request.response.headers.set(
            HttpHeaders.contentTypeHeader,
            'text/event-stream; charset=utf-8',
          );
          request.response.bufferOutput = false;
          request.response.write(
            const LanSyncSseEvent(
              type: LanSyncSseEventType.hello,
              hostSessionId: 'silent-session',
              revision: 0,
            ).toSseFrame(),
          );
          openResponses.add(request.response);
        });
        addTearDown(() async {
          for (final res in openResponses) {
            await res.close().catchError((_) {});
          }
          await silentServer.close(force: true);
        });

        final peer = SyncPeerRecord(
          peerDeviceId: 'silent-host',
          displayName: 'Silent-PC',
          lastHost: '127.0.0.1',
          lastPort: silentServer.port,
          pairToken: 'token-1',
          tokenExpiresAtUtc:
              clockClient.nowUtcEpochMs() + const Duration(days: 30).inMilliseconds,
        );

        final strictEventClient = const LanSyncEventClient(
          readTimeout: Duration(milliseconds: 100),
        );

        final hello = Completer<LanSyncSseEvent>();
        final errorCompleter = Completer<Object>();
        final sub = strictEventClient.openEventStream(peer).listen(
          (event) {
            if (!hello.isCompleted) hello.complete(event);
          },
          onError: (Object error) {
            if (!errorCompleter.isCompleted) errorCompleter.complete(error);
          },
        );
        addTearDown(sub.cancel);

        await hello.future.timeout(const Duration(seconds: 2));
        final error = await errorCompleter.future.timeout(
          const Duration(seconds: 2),
        );
        expect(error, isA<TimeoutException>());
      },
    );
  });

  group('Exponential backoff reconnect, reset, and background cancellation', () {
    test(
      'retries with 2s->4s->8s->16s->30s capped exponential backoff and resets on hello, resume, or manual sync',
      () async {
        await peerStoreClient.upsertPeer(
          SyncPeerRecord(
            peerDeviceId: 'host-backoff-1',
            displayName: 'Windows-PC',
            lastHost: '127.0.0.1',
            lastPort: 45890,
            pairToken: 'tok-1',
            tokenExpiresAtUtc: clockClient.nowUtcEpochMs() +
                const Duration(days: 30).inMilliseconds,
            lastSyncedAtUtc: clockClient.nowUtcEpochMs(),
          ),
        );

        var openCount = 0;
        var shouldSucceedNext = false;
        StreamController<LanSyncSseEvent>? liveController;

        final clientService = LanSyncService(
          db: tempClient.db,
          deviceId: 'client-resilience-1',
          deviceName: 'Android-Phone',
          peerStore: peerStoreClient,
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
          eventStreamOpener: (peer) {
            openCount++;
            if (shouldSucceedNext) {
              shouldSucceedNext = false;
              final controller = StreamController<LanSyncSseEvent>();
              liveController = controller;
              Future.microtask(() {
                if (!controller.isClosed) {
                  controller.add(
                    const LanSyncSseEvent(
                      type: LanSyncSseEventType.hello,
                      hostSessionId: 'session-1',
                      revision: 0,
                    ),
                  );
                }
              });
              return controller.stream;
            }
            return Stream<LanSyncSseEvent>.error(
              const SocketException('Connection refused'),
            );
          },
        );
        addTearDown(() async {
          await liveController?.close();
          await clientService.dispose();
        });

        final scheduledDelays = <Duration>[];
        final sixRetriesScheduled = Completer<void>();
        final helloReceived = Completer<void>();

        final watcher = LanSyncForegroundWatcher(
          lanSyncService: clientService,
          onRemoteChangeDetected: (_) {},
          onEvent: (event) {
            if (event.type == LanSyncSseEventType.hello &&
                !helloReceived.isCompleted) {
              helloReceived.complete();
            }
          },
          reconnectBaseDelay: const Duration(milliseconds: 20),
          reconnectMaxDelay: const Duration(milliseconds: 300),
          onReconnectScheduled: (delay, _) {
            scheduledDelays.add(delay);
            if (scheduledDelays.length == 6 &&
                !sixRetriesScheduled.isCompleted) {
              // Let the 6th retry succeed once its timer fires.
              shouldSucceedNext = true;
              sixRetriesScheduled.complete();
            }
          },
        );
        addTearDown(watcher.dispose);

        watcher.start();
        await sixRetriesScheduled.future.timeout(const Duration(seconds: 3));
        expect(
          scheduledDelays,
          const [
            Duration(milliseconds: 20),
            Duration(milliseconds: 40),
            Duration(milliseconds: 80),
            Duration(milliseconds: 160),
            Duration(milliseconds: 300),
            Duration(milliseconds: 300),
          ],
        );

        // Once the next attempt succeeds with hello, backoff resets to 0.
        await helloReceived.future.timeout(const Duration(seconds: 3));
        expect(watcher.reconnectAttempt, 0);

        // Dropping the healthy stream starts fresh from base delay (20ms).
        final afterResetDelay = Completer<Duration>();
        scheduledDelays.clear();
        await liveController!.close();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(scheduledDelays.first, const Duration(milliseconds: 20));
        expect(afterResetDelay.isCompleted, isFalse);

        // Wait until backoff climbs past base delay, then test stop() cancels timers.
        await Future<void>.delayed(const Duration(milliseconds: 90));
        expect(watcher.reconnectAttempt, greaterThanOrEqualTo(2));
        watcher.stop();
        expect(watcher.hasScheduledReconnect, isFalse);

        final countAtStop = openCount;
        await Future<void>.delayed(const Duration(milliseconds: 250));
        expect(openCount, countAtStop);

        // Resume (start()) resets backoff and immediately reconnects.
        scheduledDelays.clear();
        watcher.start();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(openCount, greaterThan(countAtStop));
        expect(scheduledDelays.first, const Duration(milliseconds: 20));

        // Let backoff climb again, then call resetBackoff() (manual sync success).
        await Future<void>.delayed(const Duration(milliseconds: 90));
        expect(watcher.reconnectAttempt, greaterThanOrEqualTo(2));
        scheduledDelays.clear();
        final countBeforeReset = openCount;
        watcher.resetBackoff();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(openCount, greaterThan(countBeforeReset));
        expect(scheduledDelays.first, const Duration(milliseconds: 20));
      },
    );
  });

  group('Periodic UDP discovery fallback on unreachable host', () {
    test(
      'rediscovers moved host endpoint during backoff, updates cached peer address, and reconnects SSE',
      () async {
        final bus = _InMemoryDiscoveryBus();
        final hostService = LanSyncService(
          db: tempHost.db,
          deviceId: 'host-resilience-1',
          deviceName: 'Windows-PC',
          peerStore: peerStoreHost,
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: _InMemoryDiscoveryEndpoint(bus),
          sseDebounce: const Duration(milliseconds: 30),
          sseMaxWait: const Duration(milliseconds: 90),
        );
        final clientService = LanSyncService(
          db: tempClient.db,
          deviceId: 'client-resilience-1',
          deviceName: 'Android-Phone',
          peerStore: peerStoreClient,
          clock: clockClient,
          discoveryTransport: _InMemoryDiscoveryEndpoint(bus),
          discoveryTimeout: const Duration(milliseconds: 200),
        );
        addTearDown(hostService.dispose);
        addTearDown(clientService.dispose);

        final session1 = await hostService.startHost();
        await clientService.syncWithPairCode(
          host: session1.host,
          port: session1.port,
          pairCode: session1.pairCode,
        );

        final firstHello = Completer<LanSyncSseEvent>();
        final secondHello = Completer<LanSyncSseEvent>();
        final remoteChange = Completer<int>();

        final watcher = LanSyncForegroundWatcher(
          lanSyncService: clientService,
          onRemoteChangeDetected: (rev) {
            if (!remoteChange.isCompleted) remoteChange.complete(rev);
          },
          onEvent: (event) {
            if (event.type == LanSyncSseEventType.hello) {
              if (!firstHello.isCompleted) {
                firstHello.complete(event);
              } else if (!secondHello.isCompleted) {
                secondHello.complete(event);
              }
            }
          },
          reconnectBaseDelay: const Duration(milliseconds: 30),
          reconnectMaxDelay: const Duration(milliseconds: 200),
        );
        addTearDown(watcher.dispose);

        watcher.start();
        final hello1 =
            await firstHello.future.timeout(const Duration(seconds: 2));

        // Simulate host restarting on a new port/IP so cached lastHost:lastPort is unreachable.
        await hostService.stopHost();
        final session2 = await hostService.startHost();
        expect(session2.port, isNot(session1.port));

        final hello2 =
            await secondHello.future.timeout(const Duration(seconds: 3));
        expect(hello2.hostSessionId, isNot(hello1.hostSessionId));

        // Cached peer address in SyncPeerStore must be updated to the rediscovered endpoint.
        final updatedPeer = await peerStoreClient.findPeer('host-resilience-1');
        expect(updatedPeer, isNotNull);
        expect(updatedPeer!.lastPort, session2.port);

        // Live SSE push works on the rediscovered host.
        hostService.notifyLocalDataChanged();
        final rev =
            await remoteChange.future.timeout(const Duration(seconds: 2));
        expect(rev, 1);
      },
    );
  });

  group('Legacy host 404 degradation', () {
    test(
      '404 on GET /sync/events marks host unsupported for current session and silently stops SSE reconnecting while syncWithPeer keeps working',
      () async {
        final session = await server.start(
          bindAddress: InternetAddress.loopbackIPv4,
          advertisedHost: '127.0.0.1',
          port: 0,
        );
        final realHandler = server.buildHandler(
          remoteAddressResolver: (_) => InternetAddress.loopbackIPv4,
        );
        var sseRequests = 0;
        final legacyProxy = await shelf_io.serve(
          (shelf.Request request) async {
            if (request.method == 'GET' && request.url.path == 'sync/events') {
              sseRequests++;
              return shelf.Response.notFound(
                '{"error":"not_found"}',
                headers: const {
                  HttpHeaders.contentTypeHeader:
                      'application/json; charset=utf-8',
                },
              );
            }
            return realHandler(request);
          },
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => legacyProxy.close(force: true));

        final clientService = LanSyncService(
          db: tempClient.db,
          deviceId: 'client-resilience-1',
          deviceName: 'Android-Phone',
          peerStore: peerStoreClient,
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        addTearDown(clientService.dispose);

        await clientService.syncWithPairCode(
          host: '127.0.0.1',
          port: legacyProxy.port,
          pairCode: session.pairCode,
        );

        final watcher = LanSyncForegroundWatcher(
          lanSyncService: clientService,
          onRemoteChangeDetected: (_) {},
          reconnectBaseDelay: const Duration(milliseconds: 20),
          reconnectMaxDelay: const Duration(milliseconds: 100),
        );
        addTearDown(watcher.dispose);

        watcher.start();
        await Future<void>.delayed(const Duration(milliseconds: 150));

        expect(sseRequests, 1);
        expect(watcher.isPeerSseUnsupported('host-resilience-1'), isTrue);
        expect(watcher.hasScheduledReconnect, isFalse);

        // App resume and manual sync must not re-attempt SSE for the same
        // unsupported host during this session, while syncWithPeer still works.
        watcher.stop();
        watcher.start();
        final peer = (await clientService.listRememberedPeers()).first;
        final summary = await clientService.syncWithPeer(peer);
        expect(summary.peerDeviceId, 'host-resilience-1');
        watcher.resetBackoff();

        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(sseRequests, 1);
        expect(watcher.hasScheduledReconnect, isFalse);
      },
    );
  });

  group('401 Unauthorized rotating token renewal and silent stop', () {
    test(
      '401 on GET /sync/events runs one silent syncWithPeer to renew rotating token and resumes SSE',
      () async {
        final session = await server.start(
          bindAddress: InternetAddress.loopbackIPv4,
          advertisedHost: '127.0.0.1',
          port: 0,
        );
        final realHandler = server.buildHandler(
          remoteAddressResolver: (_) => InternetAddress.loopbackIPv4,
        );

        String? rejectedOldToken;
        var sseAttempts = 0;
        final proxy = await shelf_io.serve(
          (shelf.Request request) async {
            if (request.method == 'GET' && request.url.path == 'sync/events') {
              sseAttempts++;
              final auth = request.headers[HttpHeaders.authorizationHeader];
              if (rejectedOldToken != null &&
                  auth == 'Bearer $rejectedOldToken') {
                return shelf.Response(
                  HttpStatus.unauthorized,
                  body: '{"error":"unauthorized"}',
                  headers: const {
                    HttpHeaders.contentTypeHeader:
                        'application/json; charset=utf-8',
                  },
                );
              }
            }
            return realHandler(request);
          },
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => proxy.close(force: true));

        final clientService = LanSyncService(
          db: tempClient.db,
          deviceId: 'client-resilience-1',
          deviceName: 'Android-Phone',
          peerStore: peerStoreClient,
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        addTearDown(clientService.dispose);

        await clientService.syncWithPairCode(
          host: '127.0.0.1',
          port: proxy.port,
          pairCode: session.pairCode,
        );
        final initialPeer = (await clientService.listRememberedPeers()).first;
        rejectedOldToken = initialPeer.pairToken;

        // Advance host clock into the 30-day renewal window so handshake rotates the token.
        clockHost.advance(const Duration(days: 340));

        final hello = Completer<LanSyncSseEvent>();
        final remoteChange = Completer<int>();
        final watcher = LanSyncForegroundWatcher(
          lanSyncService: clientService,
          onRemoteChangeDetected: (rev) {
            if (!remoteChange.isCompleted) remoteChange.complete(rev);
          },
          onEvent: (event) {
            if (event.type == LanSyncSseEventType.hello && !hello.isCompleted) {
              hello.complete(event);
            }
          },
          reconnectBaseDelay: const Duration(milliseconds: 20),
          reconnectMaxDelay: const Duration(milliseconds: 100),
        );
        addTearDown(watcher.dispose);

        watcher.start();
        await hello.future.timeout(const Duration(seconds: 3));

        final renewedPeer = (await clientService.listRememberedPeers()).first;
        expect(renewedPeer.pairToken, isNot(initialPeer.pairToken));
        expect(sseAttempts, 2);
        expect(watcher.isPeerAuthStopped('host-resilience-1'), isFalse);

        // Live SSE push works with the renewed token.
        server.notifyDataChanged();
        final rev =
            await remoteChange.future.timeout(const Duration(seconds: 2));
        expect(rev, 1);
      },
    );

    test(
      '401 with unrecoverable token attempts one silent syncWithPeer, then silently stops SSE until manual re-pair',
      () async {
        final session = await server.start(
          bindAddress: InternetAddress.loopbackIPv4,
          advertisedHost: '127.0.0.1',
          port: 0,
        );
        final realHandler = server.buildHandler(
          remoteAddressResolver: (_) => InternetAddress.loopbackIPv4,
        );

        var sseAttempts = 0;
        var handshakeAttempts = 0;
        final proxy = await shelf_io.serve(
          (shelf.Request request) async {
            if (request.method == 'GET' && request.url.path == 'sync/events') {
              sseAttempts++;
            } else if (request.method == 'POST' &&
                request.url.path == 'sync/handshake') {
              handshakeAttempts++;
            }
            return realHandler(request);
          },
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => proxy.close(force: true));

        final clientService = LanSyncService(
          db: tempClient.db,
          deviceId: 'client-resilience-1',
          deviceName: 'Android-Phone',
          peerStore: peerStoreClient,
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        addTearDown(clientService.dispose);

        await clientService.syncWithPairCode(
          host: '127.0.0.1',
          port: proxy.port,
          pairCode: session.pairCode,
        );
        expect(handshakeAttempts, 1);

        // Expire the issued token completely so both SSE and handshake return 401.
        clockHost.advance(const Duration(days: 366));

        final recoveredHello = Completer<LanSyncSseEvent>();
        final watcher = LanSyncForegroundWatcher(
          lanSyncService: clientService,
          onRemoteChangeDetected: (_) {},
          onEvent: (event) {
            if (event.type == LanSyncSseEventType.hello &&
                !recoveredHello.isCompleted) {
              recoveredHello.complete(event);
            }
          },
          reconnectBaseDelay: const Duration(milliseconds: 20),
          reconnectMaxDelay: const Duration(milliseconds: 100),
        );
        addTearDown(watcher.dispose);

        watcher.start();
        await Future<void>.delayed(const Duration(milliseconds: 200));

        // Exactly one SSE attempt + one silent syncWithPeer handshake attempt.
        expect(sseAttempts, 1);
        expect(handshakeAttempts, 2);
        expect(watcher.isPeerAuthStopped('host-resilience-1'), isTrue);
        expect(watcher.hasScheduledReconnect, isFalse);

        // App resume must NOT spam SSE while token is still revoked.
        watcher.stop();
        watcher.start();
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(sseAttempts, 1);
        expect(handshakeAttempts, 2);

        // Manual re-pair issues a fresh token and automatically resumes SSE.
        await clientService.syncWithPairCode(
          host: '127.0.0.1',
          port: proxy.port,
          pairCode: session.pairCode,
        );
        await recoveredHello.future.timeout(const Duration(seconds: 2));
        expect(watcher.isPeerAuthStopped('host-resilience-1'), isFalse);
      },
    );

    test(
      'transient SSE disconnect and reconnect to same hostSessionId with higher revision triggers catch-up sync',
      () async {
        await peerStoreClient.upsertPeer(
          const SyncPeerRecord(
            peerDeviceId: 'host-resilience-1',
            displayName: 'Windows-PC',
            lastHost: '127.0.0.1',
            lastPort: 45890,
            pairToken: 'token-1',
            tokenExpiresAtUtc: 4102444800000,
            lastSyncedAtUtc: 1700000000000,
          ),
        );

        var openCount = 0;
        late StreamController<LanSyncSseEvent> firstStream;
        late StreamController<LanSyncSseEvent> secondStream;
        final secondOpened = Completer<void>();

        final clientService = LanSyncService(
          db: tempClient.db,
          deviceId: 'client-resilience-1',
          deviceName: 'Android-Phone',
          peerStore: peerStoreClient,
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
          eventStreamOpener: (_) {
            openCount++;
            if (openCount == 1) {
              firstStream = StreamController<LanSyncSseEvent>();
              return firstStream.stream;
            }
            secondStream = StreamController<LanSyncSseEvent>();
            if (!secondOpened.isCompleted) {
              secondOpened.complete();
            }
            return secondStream.stream;
          },
        );
        addTearDown(clientService.dispose);

        final detectedRevisions = <int>[];
        final watcher = LanSyncForegroundWatcher(
          lanSyncService: clientService,
          onRemoteChangeDetected: detectedRevisions.add,
          reconnectBaseDelay: const Duration(milliseconds: 20),
          reconnectMaxDelay: const Duration(milliseconds: 100),
        );
        addTearDown(() async {
          watcher.dispose();
          if (!firstStream.isClosed) await firstStream.close();
          if (openCount >= 2 && !secondStream.isClosed) {
            await secondStream.close();
          }
        });

        watcher.start();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(openCount, 1);

        // Initial hello establishes baseline at revision 2.
        firstStream.add(
          const LanSyncSseEvent(
            type: LanSyncSseEventType.hello,
            hostSessionId: 'session-A',
            revision: 2,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(detectedRevisions, isEmpty);

        // Simulate a transient disconnect (e.g. Wi-Fi hiccup / heartbeat timeout).
        firstStream.addError(const SocketException('Connection reset'));
        await firstStream.close();

        // Wait for watcher to reconnect automatically.
        await secondOpened.future.timeout(const Duration(seconds: 2));
        expect(openCount, 2);

        // Reconnect hello in the SAME hostSessionId with a higher revision (5)
        // MUST trigger catch-up sync.
        secondStream.add(
          const LanSyncSseEvent(
            type: LanSyncSseEventType.hello,
            hostSessionId: 'session-A',
            revision: 5,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(detectedRevisions, [5]);
      },
    );
  });
}

class _InMemoryDiscoveryBus {
  final List<_InMemoryDiscoveryEndpoint> _endpoints = [];
  int discoveryRequests = 0;

  void register(_InMemoryDiscoveryEndpoint endpoint) {
    if (!_endpoints.contains(endpoint)) {
      _endpoints.add(endpoint);
    }
  }

  void unregister(_InMemoryDiscoveryEndpoint endpoint) {
    _endpoints.remove(endpoint);
  }

  LanDiscoveryAnnouncement? query(String targetDeviceId) {
    discoveryRequests++;
    for (final endpoint in _endpoints) {
      final info = endpoint._activeHostInfo;
      if (info != null && info.deviceId == targetDeviceId) {
        return LanDiscoveryAnnouncement(
          deviceId: info.deviceId,
          deviceName: info.deviceName,
          host: info.host ?? '127.0.0.1',
          port: info.port,
          protocolVersion: info.protocolVersion,
        );
      }
    }
    return null;
  }
}

class _InMemoryDiscoveryEndpoint implements LanDiscoveryTransport {
  _InMemoryDiscoveryEndpoint(this._bus);

  final _InMemoryDiscoveryBus _bus;
  LanDiscoveryHostInfo? _activeHostInfo;

  @override
  bool get isResponderRunning => _activeHostInfo != null;

  @override
  Future<void> startResponder({required LanDiscoveryHostInfo hostInfo}) async {
    _activeHostInfo = hostInfo;
    _bus.register(this);
  }

  @override
  Future<void> stopResponder() async {
    _activeHostInfo = null;
    _bus.unregister(this);
  }

  @override
  Future<LanDiscoveryAnnouncement?> discoverPeer({
    required String targetDeviceId,
    Duration timeout = LanSyncProtocol.defaultDiscoveryTimeout,
  }) async {
    return _bus.query(targetDeviceId);
  }
}
