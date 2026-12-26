import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/services/update/github_release_source.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:jiumi_inventory/services/update/update_prefs_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_update_platform_installer.dart';
import '../../support/test_database.dart';

Map<String, Object?> _releasePayload(int port, {required int sizeBytes}) {
  return {
    'tag_name': 'v1.3.0',
    'draft': false,
    'prerelease': false,
    'body': '1. 新增后台下载与校验\n2. 优化更新体验',
    'html_url':
        'https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/v1.3.0',
    'published_at': '2026-12-26T00:00:00Z',
    'assets': [
      {
        'name': 'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe',
        'browser_download_url':
            'http://127.0.0.1:$port/download/JiuMi-Inventory-v1.3.0-windows-x64-setup.exe',
        'size': sizeBytes,
      },
      {
        'name': 'SHA256SUMS-windows.txt',
        'browser_download_url':
            'http://127.0.0.1:$port/download/SHA256SUMS-windows.txt',
        'size': 128,
      },
    ],
  };
}

Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  int maxAttempts = 40,
}) async {
  for (var i = 0; i < maxAttempts; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
    if (finder.evaluate().isNotEmpty) {
      return;
    }
  }
}

void main() {
  HttpOverrides? previousHttpOverrides;

  setUp(() {
    previousHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
  });

  tearDown(() {
    HttpOverrides.global = previousHttpOverrides;
  });

  group('Update download overlay, ready-to-install modal, and cache reuse UI',
      () {
    testWidgets(
      'confirming 立即更新 shows non-blocking progress overlay, pops ready modal on SHA-256 pass, and 稍后安装 enables one-tap install in AboutPage',
      (tester) async {
        final tempDir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_dl_ui_ok_'),
        );
        addTearDown(() => tempDir!.delete(recursive: true));
        final cacheDir = p.join(tempDir!.path, 'updates');
        final prefsPath = p.join(tempDir.path, 'update_prefs.json');

        final chunk1 = List<int>.filled(32 * 1024, 0x31);
        final chunk2 = List<int>.filled(32 * 1024, 0x32);
        final fullPayload = <int>[...chunk1, ...chunk2];
        final expectedSha = sha256.convert(fullPayload).toString();
        const fileName = 'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe';

        final releaseSecondChunk = Completer<void>();
        var downloadHits = 0;

        final server = await tester.runAsync(
          () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
        );
        addTearDown(() => server!.close(force: true));
        server!.listen((req) async {
          if (req.uri.path == '/repos/ZLiLiang/JiuMi-Inventory/releases') {
            req.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.json
              ..write(
                jsonEncode(
                  [_releasePayload(server.port, sizeBytes: fullPayload.length)],
                ),
              );
            await req.response.close();
            return;
          }
          if (req.uri.path == '/download/$fileName') {
            downloadHits++;
            req.response
              ..bufferOutput = false
              ..statusCode = HttpStatus.ok
              ..headers.contentLength = fullPayload.length;
            req.response.add(chunk1);
            await req.response.flush();
            await releaseSecondChunk.future;
            req.response.add(chunk2);
            await req.response.close();
            return;
          }
          if (req.uri.path == '/download/SHA256SUMS-windows.txt') {
            req.response
              ..statusCode = HttpStatus.ok
              ..write('$expectedSha  $fileName\n');
            await req.response.close();
            return;
          }
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
        });

        final installer = FakeUpdatePlatformInstaller();
        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
          prefsStore: UpdatePrefsStore(filePath: prefsPath),
          updatesCacheDir: cacheDir,
          platformInstaller: installer,
          storageMode: StorageMode.windowsInstalled,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        final db = createInMemoryTestDatabase();
        addTearDown(db.close);

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          JiuMiInventoryApp(
            targetPlatformOverride: TargetPlatform.windows,
            sessionFuture: Future.value(
              AppSession(
                database: db,
                storageMode: StorageMode.windowsInstalled,
                deviceId: kTestDeviceId,
                appBuildInfo: const AppBuildInfo(
                  semver: '1.2.0',
                  buildNumber: '3',
                ),
                updateController: controller,
              ),
            ),
          ),
        );

        await _pumpUntilFound(
          tester,
          find.byKey(const Key('update_available_dialog')),
        );
        await tester.pumpAndSettle();

        // Confirm "立即更新" -> starts background streaming download.
        await tester.tap(find.byKey(const Key('update_dialog_primary_button')));
        await _pumpUntilFound(tester, find.text('50%'));

        // Non-blocking progress overlay shows percentage, bytes, and Cancel button.
        expect(find.byKey(const Key('update_progress_overlay')), findsOneWidget);
        expect(find.byKey(const Key('update_progress_percent')), findsOneWidget);
        expect(find.byKey(const Key('update_progress_bytes')), findsOneWidget);
        expect(
          find.byKey(const Key('update_progress_cancel_button')),
          findsOneWidget,
        );
        expect(find.text('50%'), findsOneWidget);

        // Main UI remains completely interactive (non-blocking) while downloading.
        expect(find.byKey(const Key('top_settings_button')), findsOneWidget);

        // Complete the download and SHA-256 verification.
        releaseSecondChunk.complete();
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('update_ready_dialog')),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('update_ready_dialog')), findsOneWidget);
        expect(find.text('下载完成，是否立即替换更新'), findsOneWidget);
        expect(find.text('立即替换更新'), findsOneWidget);
        expect(find.text('稍后安装'), findsOneWidget);

        // Tap "稍后安装" -> preserves verified cache & keeps badge active.
        await tester.tap(find.byKey(const Key('update_ready_later_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('update_ready_dialog')), findsNothing);
        expect(
          find.byKey(const Key('windows_settings_update_badge')),
          findsOneWidget,
        );

        // Navigate to Settings → About -> shows "立即安装 v1.3.0" without re-downloading.
        await tester.tap(find.byKey(const Key('top_settings_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('windows_settings_about_tile')));
        await tester.pumpAndSettle();

        expect(find.text('安装包 v1.3.0 已就绪'), findsOneWidget);
        expect(find.text('立即安装 v1.3.0'), findsOneWidget);

        // One-tap install delegates to platform installer with zero extra downloads.
        await tester.tap(find.byKey(const Key('about_check_update_button')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(downloadHits, 1);
        expect(
          installer.launchedWindowsInstallers,
          [p.join(cacheDir, fileName)],
        );
      },
    );

    testWidgets(
      'canceling download from overlay deletes .part immediately and surfaces retryable error with browser fallback',
      (tester) async {
        final tempDir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_dl_ui_cancel_'),
        );
        addTearDown(() => tempDir!.delete(recursive: true));
        final cacheDir = p.join(tempDir!.path, 'updates');
        const fileName = 'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe';

        final holdStream = Completer<void>();
        final server = await tester.runAsync(
          () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
        );
        addTearDown(() {
          if (!holdStream.isCompleted) holdStream.complete();
          return server!.close(force: true);
        });
        server!.listen((req) async {
          if (req.uri.path == '/repos/ZLiLiang/JiuMi-Inventory/releases') {
            req.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.json
              ..write(
                jsonEncode([_releasePayload(server.port, sizeBytes: 64 * 1024)]),
              );
            await req.response.close();
            return;
          }
          if (req.uri.path == '/download/$fileName') {
            req.response
              ..bufferOutput = false
              ..statusCode = HttpStatus.ok
              ..headers.contentLength = 64 * 1024;
            req.response.add(List<int>.filled(16 * 1024, 0x41));
            await req.response.flush();
            await holdStream.future.timeout(
              const Duration(seconds: 3),
              onTimeout: () {},
            );
            try {
              await req.response.close();
            } catch (_) {}
            return;
          }
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
        });

        final installer = FakeUpdatePlatformInstaller();
        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
          prefsStore: UpdatePrefsStore(
            filePath: p.join(tempDir.path, 'update_prefs.json'),
          ),
          updatesCacheDir: cacheDir,
          platformInstaller: installer,
          storageMode: StorageMode.windowsInstalled,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        final db = createInMemoryTestDatabase();
        addTearDown(db.close);

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          JiuMiInventoryApp(
            targetPlatformOverride: TargetPlatform.windows,
            sessionFuture: Future.value(
              AppSession(
                database: db,
                storageMode: StorageMode.windowsInstalled,
                deviceId: kTestDeviceId,
                appBuildInfo: const AppBuildInfo(
                  semver: '1.2.0',
                  buildNumber: '3',
                ),
                updateController: controller,
              ),
            ),
          ),
        );

        await _pumpUntilFound(
          tester,
          find.byKey(const Key('update_available_dialog')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('update_dialog_primary_button')));
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('update_progress_cancel_button')),
        );

        // Tap "取消" on overlay.
        await tester.tap(find.byKey(const Key('update_progress_cancel_button')));
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('update_error_overlay')),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('update_progress_overlay')), findsNothing);
        expect(find.byKey(const Key('update_error_overlay')), findsOneWidget);
        expect(find.text('在浏览器中打开下载页'), findsOneWidget);
        expect(find.text('重试'), findsOneWidget);
        expect(File(p.join(cacheDir, '$fileName.part')).existsSync(), isFalse);

        // Browser fallback opens release URL.
        await tester.tap(
          find.byKey(const Key('update_error_overlay_browser_button')),
        );
        await tester.pumpAndSettle();
        expect(
          installer.openedUrls,
          [
            Uri.parse(
              'https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/v1.3.0',
            ),
          ],
        );
      },
    );

    testWidgets(
      'corrupted SHA-256 blocks ready modal and surfaces error overlay with retry and browser fallback',
      (tester) async {
        final tempDir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_dl_ui_badsha_'),
        );
        addTearDown(() => tempDir!.delete(recursive: true));
        final cacheDir = p.join(tempDir!.path, 'updates');
        const fileName = 'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe';

        final server = await tester.runAsync(
          () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
        );
        addTearDown(() => server!.close(force: true));
        server!.listen((req) async {
          if (req.uri.path == '/repos/ZLiLiang/JiuMi-Inventory/releases') {
            req.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.json
              ..write(
                jsonEncode([_releasePayload(server.port, sizeBytes: 1024)]),
              );
            await req.response.close();
            return;
          }
          if (req.uri.path == '/download/$fileName') {
            req.response
              ..statusCode = HttpStatus.ok
              ..add(utf8.encode('tampered-installer'));
            await req.response.close();
            return;
          }
          if (req.uri.path == '/download/SHA256SUMS-windows.txt') {
            req.response
              ..statusCode = HttpStatus.ok
              ..write('${'f' * 64}  $fileName\n');
            await req.response.close();
            return;
          }
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
        });

        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
          prefsStore: UpdatePrefsStore(
            filePath: p.join(tempDir.path, 'update_prefs.json'),
          ),
          updatesCacheDir: cacheDir,
          platformInstaller: FakeUpdatePlatformInstaller(),
          storageMode: StorageMode.windowsInstalled,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        final db = createInMemoryTestDatabase();
        addTearDown(db.close);

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          JiuMiInventoryApp(
            targetPlatformOverride: TargetPlatform.windows,
            sessionFuture: Future.value(
              AppSession(
                database: db,
                storageMode: StorageMode.windowsInstalled,
                deviceId: kTestDeviceId,
                appBuildInfo: const AppBuildInfo(
                  semver: '1.2.0',
                  buildNumber: '3',
                ),
                updateController: controller,
              ),
            ),
          ),
        );

        await _pumpUntilFound(
          tester,
          find.byKey(const Key('update_available_dialog')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('update_dialog_primary_button')));
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('update_error_overlay')),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('update_ready_dialog')), findsNothing);
        expect(find.byKey(const Key('update_error_overlay')), findsOneWidget);
        expect(find.textContaining('SHA-256'), findsOneWidget);
        expect(File(p.join(cacheDir, fileName)).existsSync(), isFalse);
      },
    );

    testWidgets(
      'progress pill stays visible above pushed child routes (Settings → AboutPage) and AboutPage shows live 下载中 XX%',
      (tester) async {
        final tempDir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_dl_ui_route_'),
        );
        addTearDown(() => tempDir!.delete(recursive: true));
        final cacheDir = p.join(tempDir!.path, 'updates');
        const fileName = 'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe';

        final chunk1 = List<int>.filled(32 * 1024, 0x41);
        final chunk2 = List<int>.filled(32 * 1024, 0x42);
        final fullPayload = <int>[...chunk1, ...chunk2];
        final expectedSha = sha256.convert(fullPayload).toString();
        final releaseSecondChunk = Completer<void>();

        final server = await tester.runAsync(
          () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
        );
        addTearDown(() {
          if (!releaseSecondChunk.isCompleted) releaseSecondChunk.complete();
          return server!.close(force: true);
        });
        server!.listen((req) async {
          if (req.uri.path == '/repos/ZLiLiang/JiuMi-Inventory/releases') {
            req.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.json
              ..write(
                jsonEncode(
                  [_releasePayload(server.port, sizeBytes: fullPayload.length)],
                ),
              );
            await req.response.close();
            return;
          }
          if (req.uri.path == '/download/$fileName') {
            req.response
              ..bufferOutput = false
              ..statusCode = HttpStatus.ok
              ..headers.contentLength = fullPayload.length;
            req.response.add(chunk1);
            await req.response.flush();
            await releaseSecondChunk.future;
            req.response.add(chunk2);
            await req.response.close();
            return;
          }
          if (req.uri.path == '/download/SHA256SUMS-windows.txt') {
            req.response
              ..statusCode = HttpStatus.ok
              ..write('$expectedSha  $fileName\n');
            await req.response.close();
            return;
          }
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
        });

        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
          prefsStore: UpdatePrefsStore(
            filePath: p.join(tempDir.path, 'update_prefs.json'),
          ),
          updatesCacheDir: cacheDir,
          platformInstaller: FakeUpdatePlatformInstaller(),
          storageMode: StorageMode.windowsInstalled,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        final db = createInMemoryTestDatabase();
        addTearDown(db.close);

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          JiuMiInventoryApp(
            targetPlatformOverride: TargetPlatform.windows,
            sessionFuture: Future.value(
              AppSession(
                database: db,
                storageMode: StorageMode.windowsInstalled,
                deviceId: kTestDeviceId,
                appBuildInfo: const AppBuildInfo(
                  semver: '1.2.0',
                  buildNumber: '3',
                ),
                updateController: controller,
              ),
            ),
          ),
        );

        await _pumpUntilFound(
          tester,
          find.byKey(const Key('update_available_dialog')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('update_dialog_primary_button')));
        await _pumpUntilFound(tester, find.text('50%'));
        expect(find.byKey(const Key('update_progress_overlay')), findsOneWidget);

        // Push child route (Settings -> AboutPage) while download is in progress.
        await tester.tap(find.byKey(const Key('top_settings_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.byKey(const Key('windows_settings_about_tile')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        // Progress pill stays mounted above the pushed AboutPage route, and
        // AboutPage renders the live "下载中 50%" button label.
        expect(find.byKey(const Key('about_software_update_card')), findsOneWidget);
        expect(find.byKey(const Key('update_progress_overlay')), findsOneWidget);
        expect(find.text('下载中 50%'), findsOneWidget);

        // Complete download while on AboutPage -> ready modal appears on top.
        releaseSecondChunk.complete();
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('update_ready_dialog')),
        );
        expect(find.byKey(const Key('update_ready_dialog')), findsOneWidget);
      },
    );
  });
}
