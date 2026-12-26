import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/domain/update/update_exceptions.dart';
import 'package:jiumi_inventory/services/update/update_downloader.dart';
import 'package:path/path.dart' as p;

void main() {
  HttpOverrides? previousHttpOverrides;

  setUp(() {
    previousHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
  });

  tearDown(() {
    HttpOverrides.global = previousHttpOverrides;
  });

  group('UpdateDownloader', () {
    test(
      'follows 302 redirect, streams chunked progress to .part file, and computes exact SHA-256',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('jiumi_dl_ok_');
        addTearDown(() => tempDir.delete(recursive: true));

        final chunk1 = List<int>.filled(16 * 1024, 0x41);
        final chunk2 = List<int>.filled(16 * 1024, 0x42);
        final chunk3 = List<int>.filled(8 * 1024, 0x43);
        final fullPayload = <int>[...chunk1, ...chunk2, ...chunk3];
        final expectedSha = sha256.convert(fullPayload).toString();

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          if (req.uri.path == '/redirect') {
            req.response
              ..statusCode = HttpStatus.found
              ..headers.set(
                HttpHeaders.locationHeader,
                'http://127.0.0.1:${server.port}/asset.bin',
              );
            await req.response.close();
            return;
          }
          if (req.uri.path == '/asset.bin') {
            req.response
              ..statusCode = HttpStatus.ok
              ..headers.contentLength = fullPayload.length;
            req.response.add(chunk1);
            await req.response.flush();
            await Future<void>.delayed(const Duration(milliseconds: 10));
            req.response.add(chunk2);
            await req.response.flush();
            await Future<void>.delayed(const Duration(milliseconds: 10));
            req.response.add(chunk3);
            await req.response.close();
            return;
          }
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
        });

        final partPath = p.join(tempDir.path, 'asset.bin.part');
        final progressEvents = <UpdateDownloadProgress>[];
        final downloader = UpdateDownloader();

        final file = await downloader.downloadToPartFile(
          url: Uri.parse('http://127.0.0.1:${server.port}/redirect'),
          partFilePath: partPath,
          onProgress: progressEvents.add,
        );

        expect(file.path, partPath);
        expect(file.existsSync(), isTrue);
        expect(await file.readAsBytes(), fullPayload);
        expect(progressEvents.length, greaterThanOrEqualTo(2));
        expect(progressEvents.last.bytesReceived, fullPayload.length);
        expect(progressEvents.last.totalBytes, fullPayload.length);
        expect(progressEvents.last.percent, 100);

        final actualSha = await downloader.computeFileSha256(file);
        expect(actualSha, expectedSha);
      },
    );

    test(
      'canceling mid-stream aborts transfer, deletes .part immediately, and throws downloadCancelled',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('jiumi_dl_cancel_');
        addTearDown(() => tempDir.delete(recursive: true));

        final firstChunkSent = Completer<void>();
        final releaseSecondChunk = Completer<void>();
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          req.response
            ..bufferOutput = false
            ..statusCode = HttpStatus.ok
            ..headers.contentLength = 64 * 1024;
          req.response.add(List<int>.filled(8 * 1024, 0x55));
          await req.response.flush();
          if (!firstChunkSent.isCompleted) {
            firstChunkSent.complete();
          }
          await releaseSecondChunk.future.timeout(
            const Duration(seconds: 2),
            onTimeout: () {},
          );
          try {
            await req.response.close();
          } catch (_) {
            // Client already closed connection on cancel.
          }
        });

        final partPath = p.join(tempDir.path, 'cancel.exe.part');
        final token = UpdateDownloadToken();
        final downloader = UpdateDownloader();

        final downloadFuture = downloader.downloadToPartFile(
          url: Uri.parse('http://127.0.0.1:${server.port}/slow.exe'),
          partFilePath: partPath,
          cancelToken: token,
          onProgress: (progress) {
            if (progress.bytesReceived > 0 && !token.isCancelled) {
              token.cancel();
            }
          },
        );

        await expectLater(
          downloadFuture,
          throwsA(
            isA<UpdateException>().having(
              (e) => e.code,
              'code',
              UpdateErrorCode.downloadCancelled,
            ),
          ),
        );
        if (!releaseSecondChunk.isCompleted) {
          releaseSecondChunk.complete();
        }
        expect(File(partPath).existsSync(), isFalse);
      },
    );

    test(
      'HTTP error deletes .part immediately and throws UpdateException(httpError)',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('jiumi_dl_err_');
        addTearDown(() => tempDir.delete(recursive: true));

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          req.response
            ..statusCode = HttpStatus.serviceUnavailable
            ..write('temporarily unavailable');
          await req.response.close();
        });

        final partPath = p.join(tempDir.path, 'err.exe.part');
        final downloader = UpdateDownloader();

        await expectLater(
          downloader.downloadToPartFile(
            url: Uri.parse('http://127.0.0.1:${server.port}/err.exe'),
            partFilePath: partPath,
          ),
          throwsA(
            isA<UpdateException>()
                .having((e) => e.code, 'code', UpdateErrorCode.httpError)
                .having((e) => e.statusCode, 'statusCode', 503),
          ),
        );
        expect(File(partPath).existsSync(), isFalse);
      },
    );

    test('fetchText follows redirects and returns UTF-8 text payload', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        if (req.uri.path == '/sums') {
          req.response
            ..statusCode = HttpStatus.found
            ..headers.set(
              HttpHeaders.locationHeader,
              'http://127.0.0.1:${server.port}/sums-real',
            );
          await req.response.close();
          return;
        }
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.text
          ..add(utf8.encode('abc  file.exe\n'));
        await req.response.close();
      });

      final downloader = UpdateDownloader();
      final text = await downloader.fetchText(
        Uri.parse('http://127.0.0.1:${server.port}/sums'),
      );
      expect(text, 'abc  file.exe\n');
    });
  });
}
