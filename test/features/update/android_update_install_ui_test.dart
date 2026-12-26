import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/services/update/github_release_source.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:jiumi_inventory/services/update/update_platform_installer.dart';
import 'package:jiumi_inventory/services/update/update_prefs_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_update_platform_installer.dart';
import '../../support/test_database.dart';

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

Future<({HttpServer server, int Function() apkDownloads, String apkName})>
    _startAndroidReleaseServer(WidgetTester tester) async {
  final apkBytes = utf8.encode('verified-android-apk-bytes-v1.3.0');
  final apkSha = sha256.convert(apkBytes).toString();
  const apkName = 'JiuMi-Inventory-v1.3.0-android-arm64-v8a.apk';
  var apkDownloads = 0;

  final server = await tester.runAsync(
    () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
  );
  server!.listen((req) async {
    if (req.uri.path == '/repos/ZLiLiang/JiuMi-Inventory/releases') {
      req.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode([
            {
              'tag_name': 'v1.3.0',
              'draft': false,
              'prerelease': false,
              'body': '1. 支持应用内覆盖安装 APK',
              'html_url':
                  'https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/v1.3.0',
              'published_at': '2026-12-26T00:00:00Z',
              'assets': [
                {
                  'name': apkName,
                  'browser_download_url':
                      'http://127.0.0.1:${server.port}/files/$apkName',
                  'size': apkBytes.length,
                },
                {
                  'name': 'SHA256SUMS-android.txt',
                  'browser_download_url':
                      'http://127.0.0.1:${server.port}/files/SHA256SUMS-android.txt',
                  'size': 128,
                },
              ],
            },
          ]),
        );
      await req.response.close();
      return;
    }
    if (req.uri.path == '/files/$apkName') {
      apkDownloads++;
      req.response
        ..statusCode = HttpStatus.ok
        ..add(apkBytes);
      await req.response.close();
      return;
    }
    if (req.uri.path == '/files/SHA256SUMS-android.txt') {
      req.response
        ..statusCode = HttpStatus.ok
        ..write('$apkSha  $apkName\n');
      await req.response.close();
      return;
    }
    req.response.statusCode = HttpStatus.notFound;
    await req.response.close();
  });

  return (
    server: server,
    apkDownloads: () => apkDownloads,
    apkName: apkName,
  );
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

  group('Android APK overwrite install & unknown-sources guidance UI', () {
    testWidgets(
      'when unknown-sources permission is granted, confirming 立即替换更新 directly invokes Android APK installer',
      (tester) async {
        final tempDir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_android_ui_ok_'),
        );
        addTearDown(() => tempDir!.delete(recursive: true));
        final cacheDir = p.join(tempDir!.path, 'updates');
        final prefsPath = p.join(tempDir.path, 'update_prefs.json');

        final mock = await _startAndroidReleaseServer(tester);
        addTearDown(() => mock.server.close(force: true));

        final installer = FakeUpdatePlatformInstaller(
          supportedAndroidAbis: const ['arm64-v8a', 'armeabi-v7a'],
          androidInstallResult: const UpdateInstallResult.launched(),
        );
        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${mock.server.port}'),
          ),
          prefsStore: UpdatePrefsStore(filePath: prefsPath),
          updatesCacheDir: cacheDir,
          platformInstaller: installer,
          storageMode: StorageMode.androidPrivate,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        final db = createInMemoryTestDatabase();
        addTearDown(db.close);

        await tester.binding.setSurfaceSize(const Size(430, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          JiuMiInventoryApp(
            targetPlatformOverride: TargetPlatform.android,
            sessionFuture: Future.value(
              AppSession(
                database: db,
                storageMode: StorageMode.androidPrivate,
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
          find.byKey(const Key('update_ready_dialog')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('update_ready_install_button')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('unknown_sources_guidance_dialog')),
          findsNothing,
        );
        expect(
          installer.installedAndroidApks,
          [p.join(cacheDir, mock.apkName)],
        );
        expect(mock.apkDownloads(), 1);
      },
    );

    testWidgets(
      'when permission is denied, shows Chinese guidance dialog, opens settings, and resumes install in one tap upon returning without re-downloading',
      (tester) async {
        final tempDir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_android_ui_perm_'),
        );
        addTearDown(() => tempDir!.delete(recursive: true));
        final cacheDir = p.join(tempDir!.path, 'updates');
        final prefsPath = p.join(tempDir.path, 'update_prefs.json');

        final mock = await _startAndroidReleaseServer(tester);
        addTearDown(() => mock.server.close(force: true));

        final installer = FakeUpdatePlatformInstaller(
          supportedAndroidAbis: const ['arm64-v8a', 'armeabi-v7a'],
          androidInstallResult:
              const UpdateInstallResult.needsUnknownSourcesPermission(),
          canRequestPackageInstallsResult: false,
        );
        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${mock.server.port}'),
          ),
          prefsStore: UpdatePrefsStore(filePath: prefsPath),
          updatesCacheDir: cacheDir,
          platformInstaller: installer,
          storageMode: StorageMode.androidPrivate,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        final db = createInMemoryTestDatabase();
        addTearDown(db.close);

        await tester.binding.setSurfaceSize(const Size(430, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          JiuMiInventoryApp(
            targetPlatformOverride: TargetPlatform.android,
            sessionFuture: Future.value(
              AppSession(
                database: db,
                storageMode: StorageMode.androidPrivate,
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
          find.byKey(const Key('update_ready_dialog')),
        );
        await tester.pumpAndSettle();

        // Confirm "立即替换更新" -> permission denied -> guidance dialog appears.
        await tester.tap(find.byKey(const Key('update_ready_install_button')));
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('unknown_sources_guidance_dialog')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('unknown_sources_guidance_dialog')),
          findsOneWidget,
        );
        expect(find.textContaining('允许安装未知应用'), findsWidgets);
        expect(
          find.byKey(const Key('unknown_sources_open_settings_button')),
          findsOneWidget,
        );

        // Tap "前往系统设置" -> opens Android settings and shows one-tap "继续安装".
        await tester.tap(
          find.byKey(const Key('unknown_sources_open_settings_button')),
        );
        await tester.pumpAndSettle();

        expect(installer.openUnknownSourcesSettingsCalls, 1);
        expect(
          find.byKey(const Key('unknown_sources_resume_install_button')),
          findsOneWidget,
        );

        // User grants permission in system settings and returns to the app.
        installer.canRequestPackageInstallsResult = true;
        installer.androidInstallResult = const UpdateInstallResult.launched();
        tester.binding
            .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('已检测到安装权限已开启'), findsOneWidget);

        // One-tap "继续安装" launches APK installer with zero re-downloads.
        await tester.tap(
          find.byKey(const Key('unknown_sources_resume_install_button')),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('unknown_sources_guidance_dialog')),
          findsNothing,
        );
        expect(mock.apkDownloads(), 1);
        expect(
          installer.installedAndroidApks,
          [
            p.join(cacheDir, mock.apkName),
            p.join(cacheDir, mock.apkName),
          ],
        );
      },
    );

    testWidgets(
      'if permission is still denied when tapping 继续安装, dialog stays open with hint and AboutPage also opens guidance dialog',
      (tester) async {
        final tempDir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_android_ui_retry_'),
        );
        addTearDown(() => tempDir!.delete(recursive: true));
        final cacheDir = p.join(tempDir!.path, 'updates');
        final prefsPath = p.join(tempDir.path, 'update_prefs.json');

        final mock = await _startAndroidReleaseServer(tester);
        addTearDown(() => mock.server.close(force: true));

        final installer = FakeUpdatePlatformInstaller(
          supportedAndroidAbis: const ['arm64-v8a', 'armeabi-v7a'],
          androidInstallResult:
              const UpdateInstallResult.needsUnknownSourcesPermission(),
          canRequestPackageInstallsResult: false,
        );
        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${mock.server.port}'),
          ),
          prefsStore: UpdatePrefsStore(filePath: prefsPath),
          updatesCacheDir: cacheDir,
          platformInstaller: installer,
          storageMode: StorageMode.androidPrivate,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        final db = createInMemoryTestDatabase();
        addTearDown(db.close);

        await tester.binding.setSurfaceSize(const Size(430, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          JiuMiInventoryApp(
            targetPlatformOverride: TargetPlatform.android,
            sessionFuture: Future.value(
              AppSession(
                database: db,
                storageMode: StorageMode.androidPrivate,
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
          find.byKey(const Key('update_ready_dialog')),
        );
        await tester.pumpAndSettle();

        // Defer install first, then trigger from Settings → About.
        await tester.tap(find.byKey(const Key('update_ready_later_button')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('mobile_more_menu_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('mobile_menu_settings')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('mobile_settings_about_card')));
        await tester.pumpAndSettle();

        // Tap "立即安装 v1.3.0" in AboutPage -> guidance dialog opens.
        await tester.tap(find.byKey(const Key('about_check_update_button')));
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('unknown_sources_guidance_dialog')),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('unknown_sources_open_settings_button')),
        );
        await tester.pumpAndSettle();

        // Tap "继续安装" while permission is still denied -> shows hint & keeps dialog open.
        await tester.tap(
          find.byKey(const Key('unknown_sources_resume_install_button')),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('unknown_sources_guidance_dialog')),
          findsOneWidget,
        );
        expect(find.textContaining('尚未开启'), findsOneWidget);

        // Now grant permission and tap "继续安装" -> succeeds and closes dialog.
        installer.androidInstallResult = const UpdateInstallResult.launched();
        await tester.tap(
          find.byKey(const Key('unknown_sources_resume_install_button')),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('unknown_sources_guidance_dialog')),
          findsNothing,
        );
        expect(mock.apkDownloads(), 1);
      },
    );
  });
}
