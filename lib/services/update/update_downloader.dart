import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:jiumi_inventory/domain/update/update_exceptions.dart';
import 'package:path/path.dart' as p;

/// Snapshot of an in-progress streaming update download.
@immutable
class UpdateDownloadProgress {
  const UpdateDownloadProgress({
    required this.bytesReceived,
    this.totalBytes,
  });

  final int bytesReceived;
  final int? totalBytes;

  double? get ratio {
    final total = totalBytes;
    if (total == null || total <= 0) return null;
    return (bytesReceived / total).clamp(0.0, 1.0);
  }

  int? get percent {
    final r = ratio;
    if (r == null) return null;
    return (r * 100).round().clamp(0, 100);
  }
}

/// Cooperative cancellation token for an active [UpdateDownloader] transfer.
class UpdateDownloadToken {
  bool _isCancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isCancelled => _isCancelled;

  void addCancelListener(void Function() listener) {
    if (_isCancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void cancel() {
    if (_isCancelled) return;
    _isCancelled = true;
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      try {
        listener();
      } catch (_) {
        // Ignore individual abort callback errors.
      }
    }
  }
}

/// Streaming HTTP downloader for release installer packages and `SHA256SUMS`
/// manifests. Writes directly to a `.part` file without HTTP Range resume and
/// cleans up `.part` immediately on cancel or error.
class UpdateDownloader {
  UpdateDownloader({
    HttpClient Function()? httpClientFactory,
    this.connectTimeout = const Duration(seconds: 15),
    this.chunkTimeout = const Duration(seconds: 30),
    this.maxRedirects = 5,
    this.userAgent = 'JiuMi-Inventory-Updater',
  }) : _httpClientFactory = httpClientFactory ?? HttpClient.new;

  final HttpClient Function() _httpClientFactory;
  final Duration connectTimeout;
  final Duration chunkTimeout;
  final int maxRedirects;
  final String userAgent;

  /// Downloads [url] as UTF-8 text (e.g., `SHA256SUMS-*.txt`).
  Future<String> fetchText(
    Uri url, {
    UpdateDownloadToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      throw const UpdateException(UpdateErrorCode.downloadCancelled);
    }

    final client = _httpClientFactory()..connectionTimeout = connectTimeout;
    cancelToken?.addCancelListener(() => client.close(force: true));

    try {
      final request = await client.getUrl(url).timeout(connectTimeout);
      request.followRedirects = true;
      request.maxRedirects = maxRedirects;
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);

      final response = await request.close().timeout(connectTimeout);
      if (cancelToken?.isCancelled ?? false) {
        throw const UpdateException(UpdateErrorCode.downloadCancelled);
      }
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw UpdateException(
          UpdateErrorCode.httpError,
          statusCode: response.statusCode,
        );
      }
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(chunkTimeout);
      if (cancelToken?.isCancelled ?? false) {
        throw const UpdateException(UpdateErrorCode.downloadCancelled);
      }
      return text;
    } on UpdateException {
      rethrow;
    } on TimeoutException catch (error) {
      if (cancelToken?.isCancelled ?? false) {
        throw const UpdateException(UpdateErrorCode.downloadCancelled);
      }
      throw UpdateException(
        UpdateErrorCode.networkError,
        detail: error.toString(),
      );
    } on SocketException catch (error) {
      if (cancelToken?.isCancelled ?? false) {
        throw const UpdateException(UpdateErrorCode.downloadCancelled);
      }
      throw UpdateException(
        UpdateErrorCode.networkError,
        detail: error.message,
      );
    } on HttpException catch (error) {
      if (cancelToken?.isCancelled ?? false) {
        throw const UpdateException(UpdateErrorCode.downloadCancelled);
      }
      throw UpdateException(
        UpdateErrorCode.networkError,
        detail: error.message,
      );
    } catch (error) {
      if (cancelToken?.isCancelled ?? false) {
        throw const UpdateException(UpdateErrorCode.downloadCancelled);
      }
      throw UpdateException(
        UpdateErrorCode.networkError,
        detail: error.toString(),
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Streams [url] into [partFilePath], reporting live [UpdateDownloadProgress]
  /// events. On cancellation or any error, deletes [partFilePath] immediately.
  Future<File> downloadToPartFile({
    required Uri url,
    required String partFilePath,
    int? expectedSizeBytes,
    UpdateDownloadToken? cancelToken,
    void Function(UpdateDownloadProgress progress)? onProgress,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      throw const UpdateException(UpdateErrorCode.downloadCancelled);
    }

    final partFile = File(partFilePath);
    try {
      await Directory(p.dirname(partFilePath)).create(recursive: true);
      if (await partFile.exists()) {
        await partFile.delete();
      }
    } on FileSystemException catch (error) {
      throw UpdateException(
        UpdateErrorCode.storageError,
        detail: error.message,
      );
    }

    final client = _httpClientFactory()..connectionTimeout = connectTimeout;
    StreamSubscription<List<int>>? subscription;
    IOSink? sink;
    var cancelled = false;

    void abortActive() {
      cancelled = true;
      unawaited(subscription?.cancel());
      client.close(force: true);
    }

    cancelToken?.addCancelListener(abortActive);

    try {
      final request = await client.getUrl(url).timeout(connectTimeout);
      request.followRedirects = true;
      request.maxRedirects = maxRedirects;
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);

      final response = await request.close().timeout(connectTimeout);
      if (cancelled || (cancelToken?.isCancelled ?? false)) {
        throw const UpdateException(UpdateErrorCode.downloadCancelled);
      }

      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw UpdateException(
          UpdateErrorCode.httpError,
          statusCode: response.statusCode,
        );
      }

      final responseLength = response.contentLength;
      final totalBytes = responseLength > 0
          ? responseLength
          : (expectedSizeBytes != null && expectedSizeBytes > 0
              ? expectedSizeBytes
              : null);

      sink = partFile.openWrite(mode: FileMode.writeOnly);
      var bytesReceived = 0;

      final completer = Completer<void>();
      Timer? idleTimer;

      void resetIdleTimer() {
        idleTimer?.cancel();
        idleTimer = Timer(chunkTimeout, () {
          if (!completer.isCompleted) {
            completer.completeError(
              TimeoutException('Download stream stalled', chunkTimeout),
            );
            unawaited(subscription?.cancel());
            client.close(force: true);
          }
        });
      }

      resetIdleTimer();
      subscription = response.listen(
        (chunk) {
          if (cancelled || (cancelToken?.isCancelled ?? false)) {
            if (!completer.isCompleted) {
              completer.completeError(
                const UpdateException(UpdateErrorCode.downloadCancelled),
              );
            }
            unawaited(subscription?.cancel());
            return;
          }
          resetIdleTimer();
          sink!.add(chunk);
          bytesReceived += chunk.length;
          onProgress?.call(
            UpdateDownloadProgress(
              bytesReceived: bytesReceived,
              totalBytes: totalBytes,
            ),
          );
          if (cancelled || (cancelToken?.isCancelled ?? false)) {
            if (!completer.isCompleted) {
              completer.completeError(
                const UpdateException(UpdateErrorCode.downloadCancelled),
              );
            }
            unawaited(subscription?.cancel());
          }
        },
        onDone: () {
          idleTimer?.cancel();
          if (!completer.isCompleted) {
            if (cancelled || (cancelToken?.isCancelled ?? false)) {
              completer.completeError(
                const UpdateException(UpdateErrorCode.downloadCancelled),
              );
            } else {
              completer.complete();
            }
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          idleTimer?.cancel();
          if (!completer.isCompleted) {
            if (cancelled || (cancelToken?.isCancelled ?? false)) {
              completer.completeError(
                const UpdateException(UpdateErrorCode.downloadCancelled),
              );
            } else {
              completer.completeError(error, stackTrace);
            }
          }
        },
        cancelOnError: true,
      );

      // Also wake completer immediately if cancel() is triggered between chunks.
      cancelToken?.addCancelListener(() {
        idleTimer?.cancel();
        if (!completer.isCompleted) {
          completer.completeError(
            const UpdateException(UpdateErrorCode.downloadCancelled),
          );
        }
      });

      await completer.future;
      await sink.flush();
      await sink.close();
      sink = null;

      if (cancelled || (cancelToken?.isCancelled ?? false)) {
        throw const UpdateException(UpdateErrorCode.downloadCancelled);
      }

      return partFile;
    } on UpdateException {
      await _cleanupFailedPart(sink, partFile);
      rethrow;
    } on FileSystemException catch (error) {
      await _cleanupFailedPart(sink, partFile);
      throw UpdateException(
        UpdateErrorCode.storageError,
        detail: error.message,
      );
    } on TimeoutException catch (error) {
      await _cleanupFailedPart(sink, partFile);
      if (cancelled || (cancelToken?.isCancelled ?? false)) {
        throw const UpdateException(UpdateErrorCode.downloadCancelled);
      }
      throw UpdateException(
        UpdateErrorCode.networkError,
        detail: error.toString(),
      );
    } on SocketException catch (error) {
      await _cleanupFailedPart(sink, partFile);
      if (cancelled || (cancelToken?.isCancelled ?? false)) {
        throw const UpdateException(UpdateErrorCode.downloadCancelled);
      }
      throw UpdateException(
        UpdateErrorCode.networkError,
        detail: error.message,
      );
    } on HttpException catch (error) {
      await _cleanupFailedPart(sink, partFile);
      if (cancelled || (cancelToken?.isCancelled ?? false)) {
        throw const UpdateException(UpdateErrorCode.downloadCancelled);
      }
      throw UpdateException(
        UpdateErrorCode.networkError,
        detail: error.message,
      );
    } catch (error) {
      await _cleanupFailedPart(sink, partFile);
      if (cancelled || (cancelToken?.isCancelled ?? false)) {
        throw const UpdateException(UpdateErrorCode.downloadCancelled);
      }
      throw UpdateException(
        UpdateErrorCode.networkError,
        detail: error.toString(),
      );
    } finally {
      await subscription?.cancel();
      client.close(force: true);
    }
  }

  /// Streams [file] through `crypto.sha256` and returns the lowercase hex digest.
  Future<String> computeFileSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase();
  }

  Future<void> _cleanupFailedPart(IOSink? sink, File partFile) async {
    if (sink != null) {
      try {
        await sink.close();
      } catch (_) {
        // Ignore sink close errors during cleanup.
      }
    }
    try {
      if (await partFile.exists()) {
        await partFile.delete();
      }
    } catch (_) {
      // Best-effort cleanup of partial file.
    }
  }
}
