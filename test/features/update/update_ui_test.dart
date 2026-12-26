import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/domain/update/release_models.dart';
import 'package:jiumi_inventory/features/about/about_page.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/update/github_release_source.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:jiumi_inventory/services/update/update_prefs_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_update_platform_installer.dart';
import '../../support/test_database.dart';

Map<String, Object?> _releasePayload(
  String tag, {
  String body = '1. 新增软件更新检查\n2. 修复已知问题',
  int setupSizeBytes = 25 * 1024 * 1024,
}) {
  final ver = tag.startsWith('v') ? tag.substring(1) : tag;
  return {
    'tag_name': tag,
    'draft': false,
    'prerelease': false,
    'body': body,
    'html_url': 'https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/$tag',
    'published_at': '2026-12-26T00:00:00Z',
    'assets': [
      {
        'name': 'JiuMi-Inventory-v$ver-windows-x64-setup.exe',
        'browser_download_url':
            'https://github.com/ZLiLiang/JiuMi-Inventory/releases/download/$tag/JiuMi-Inventory-v$ver-windows-x64-setup.exe',
        'size': setupSizeBytes,
      },
    ],
  };
}

Widget _wrapLocalized(Widget home) {
  return MaterialApp(
    locale: const Locale('zh'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: home,
  );
}

Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  int maxAttempts = 20,
}) async {
  for (var i = 0; i < maxAttempts; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
    if (finder.evaluate().isNotEmpty) {
      await tester.pumpAndSettle();
      return;
    }
  }
  await tester.pumpAndSettle();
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

  group('Update UI end-to-end', () {
    testWidgets(
      'Windows startup auto-check shows discovery dialog, Later keeps badge dot, and Skip persists and clears badge',
      (tester) async {
        final tempDir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_ui_win_'),
        );
        addTearDown(() => tempDir!.delete(recursive: true));

        final server = await tester.runAsync(
          () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
        );
        addTearDown(() => server!.close(force: true));
        server!.listen((req) async {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode([_releasePayload('v1.3.0')]));
          await req.response.close();
        });

        final prefsPath = p.join(tempDir!.path, 'update_prefs.json');
        final installer = FakeUpdatePlatformInstaller();
        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
          prefsStore: UpdatePrefsStore(filePath: prefsPath),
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

        // Discovery dialog displays version transition, package size, and notes.
        expect(find.byKey(const Key('update_available_dialog')), findsOneWidget);
        expect(find.text('发现新版本'), findsOneWidget);
        expect(find.text('v1.2.0 → v1.3.0'), findsOneWidget);
        expect(find.text('安装包大小：25.0 MB'), findsOneWidget);
        expect(find.textContaining('新增软件更新检查'), findsOneWidget);
        expect(find.text('立即更新'), findsOneWidget);

        // Tap "稍后再说" -> dialog closes, badge dot stays visible on Settings button.
        await tester.tap(find.byKey(const Key('update_dialog_later_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('update_available_dialog')), findsNothing);
        expect(
          find.byKey(const Key('windows_settings_update_badge')),
          findsOneWidget,
        );

        // Open Settings dialog -> About tile shows badge dot.
        await tester.tap(find.byKey(const Key('top_settings_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('windows_about_update_badge')),
          findsOneWidget,
        );

        // Open AboutPage -> update card shows available version and dynamic action button.
        await tester.tap(find.byKey(const Key('windows_settings_about_tile')));
        await tester.pumpAndSettle();

        expect(find.byType(AboutPage), findsOneWidget);
        expect(
          find.byKey(const Key('about_software_update_card')),
          findsOneWidget,
        );
        expect(find.text('发现新版本 v1.3.0'), findsOneWidget);
        expect(find.text('下载新版本 v1.3.0'), findsOneWidget);
        expect(find.byKey(const Key('about_recheck_update_button')), findsOneWidget);

        // Re-open dialog from AboutPage and tap "跳过此版本".
        await tester.tap(find.byKey(const Key('about_check_update_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('update_available_dialog')), findsOneWidget);

        await tester.tap(find.byKey(const Key('update_dialog_skip_button')));
        await tester.pump();
        await _pumpUntilFound(tester, find.text('检查更新'));

        expect(find.byKey(const Key('update_available_dialog')), findsNothing);
        expect(find.text('检查更新'), findsOneWidget);

        // Navigate back to main screen -> badge dot is cleared.
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('windows_settings_update_badge')),
          findsNothing,
        );

        // Persisted in update_prefs.json.
        final reloaded = await tester.runAsync(
          () => UpdatePrefsStore(filePath: prefsPath).load(),
        );
        expect(reloaded!.skippedVersion, '1.3.0');
      },
    );

    testWidgets(
      'Windows startup auto-check stays completely silent when offline',
      (tester) async {
        final tempDir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_ui_offline_'),
        );
        addTearDown(() => tempDir!.delete(recursive: true));

        final closedPort = await tester.runAsync(() async {
          final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
          final port = s.port;
          await s.close(force: true);
          return port;
        });

        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:$closedPort'),
            timeout: const Duration(seconds: 2),
          ),
          prefsStore: UpdatePrefsStore(
            filePath: p.join(tempDir!.path, 'update_prefs.json'),
          ),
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

        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('update_available_dialog')), findsNothing);
        expect(
          find.byKey(const Key('windows_settings_update_badge')),
          findsNothing,
        );
        expect(find.byType(SnackBar), findsNothing);
        expect(controller.status, UpdateStatus.idle);
        expect(controller.lastError, isNull);
      },
    );

    testWidgets(
      'AboutPage manual check handles up-to-date toast, auto-check switch persistence, and error browser fallback',
      (tester) async {
        final tempDir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_ui_about_'),
        );
        addTearDown(() => tempDir!.delete(recursive: true));

        var returnError = false;
        final server = await tester.runAsync(
          () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
        );
        addTearDown(() => server!.close(force: true));
        server!.listen((req) async {
          if (returnError) {
            req.response
              ..statusCode = HttpStatus.internalServerError
              ..write('server failure');
            await req.response.close();
            return;
          }
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode([_releasePayload('v1.2.0')]));
          await req.response.close();
        });

        final prefsPath = p.join(tempDir!.path, 'update_prefs.json');
        final installer = FakeUpdatePlatformInstaller();
        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
          prefsStore: UpdatePrefsStore(filePath: prefsPath),
          platformInstaller: installer,
          storageMode: StorageMode.windowsInstalled,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _wrapLocalized(
            AboutPage(
              appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
              schemaVersion: 3,
              deviceId: kTestDeviceId,
              storageMode: StorageMode.windowsInstalled,
              updateController: controller,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Manual check when already on latest version shows "已是最新版本".
        await tester.tap(find.byKey(const Key('about_check_update_button')));
        await _pumpUntilFound(tester, find.text('已是最新版本'));
        expect(find.text('已是最新版本'), findsOneWidget);

        // Dismiss the SnackBar so it does not obscure the switch below.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Toggle auto-check switch off and verify persistence in update_prefs.json.
        final switchFinder = find.byKey(const Key('about_auto_check_switch'));
        await tester.ensureVisible(switchFinder);
        await tester.pumpAndSettle();
        expect(
          tester.widget<SwitchListTile>(switchFinder).value,
          isTrue,
        );
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();
        expect(
          tester.widget<SwitchListTile>(switchFinder).value,
          isFalse,
        );
        for (var i = 0; i < 20 && !File(prefsPath).existsSync(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        final savedPrefs = await tester.runAsync(
          () => UpdatePrefsStore(filePath: prefsPath).load(),
        );
        expect(savedPrefs!.autoCheckOnStartup, isFalse);

        // Manual check failure shows error banner and browser fallback button.
        returnError = true;
        await tester.tap(find.byKey(const Key('about_check_update_button')));
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('about_update_error_banner')),
        );
        expect(
          find.byKey(const Key('about_update_error_banner')),
          findsOneWidget,
        );
        expect(find.text('在浏览器中打开下载页'), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('about_open_release_page_button')),
        );
        await tester.pumpAndSettle();
        expect(
          installer.openedUrls,
          [Uri.parse('https://github.com/ZLiLiang/JiuMi-Inventory/releases/latest')],
        );
      },
    );

    testWidgets(
      'iOS startup auto-check shows download-page action, mobile badge dots propagate, and confirming opens Release URL',
      (tester) async {
        final tempDir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_ui_ios_'),
        );
        addTearDown(() => tempDir!.delete(recursive: true));

        final server = await tester.runAsync(
          () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
        );
        addTearDown(() => server!.close(force: true));
        server!.listen((req) async {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode([_releasePayload('v1.3.0')]));
          await req.response.close();
        });

        final installer = FakeUpdatePlatformInstaller();
        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
          prefsStore: UpdatePrefsStore(
            filePath: p.join(tempDir!.path, 'update_prefs.json'),
          ),
          platformInstaller: installer,
          storageMode: StorageMode.iosPrivate,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        final db = createInMemoryTestDatabase();
        addTearDown(db.close);

        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          JiuMiInventoryApp(
            targetPlatformOverride: TargetPlatform.iOS,
            sessionFuture: Future.value(
              AppSession(
                database: db,
                storageMode: StorageMode.iosPrivate,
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

        // iOS uses "前往下载页" and omits binary package size.
        expect(find.text('前往下载页'), findsOneWidget);
        expect(find.byKey(const Key('update_dialog_package_size')), findsNothing);

        // Dismiss with "稍后再说" -> badge dot appears on overflow menu.
        await tester.tap(find.byKey(const Key('update_dialog_later_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('mobile_more_update_badge')),
          findsOneWidget,
        );

        // Open overflow menu -> badge dot appears on Settings item.
        await tester.tap(find.byKey(const Key('mobile_more_menu_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('mobile_settings_update_badge')),
          findsOneWidget,
        );

        // Open Settings -> badge dot appears on About card.
        await tester.tap(find.byKey(const Key('mobile_menu_settings')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('mobile_about_update_badge')),
          findsOneWidget,
        );

        // Open AboutPage -> tap "前往下载页 v1.3.0" -> confirm in dialog -> opens release URL.
        await tester.tap(find.byKey(const Key('mobile_settings_about_card')));
        await tester.pumpAndSettle();
        expect(find.text('前往下载页 v1.3.0'), findsOneWidget);

        await tester.tap(find.byKey(const Key('about_check_update_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('update_dialog_primary_button')));
        await tester.pumpAndSettle();

        expect(
          installer.openedUrls,
          [Uri.parse('https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/v1.3.0')],
        );
      },
    );

    testWidgets(
      'AboutPage prioritizes newer availableRelease over older verifiedCachedPackage and keeps secondary manual re-check accessible',
      (tester) async {
        final tempDir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_ui_prio_'),
        );
        addTearDown(() => tempDir!.delete(recursive: true));
        final cacheDir = p.join(tempDir!.path, 'updates');
        final prefsPath = p.join(tempDir.path, 'update_prefs.json');
        const oldFileName = 'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe';
        final cachedFile = File(p.join(cacheDir, oldFileName));
        await tester.runAsync(() async {
          await cachedFile.parent.create(recursive: true);
          await cachedFile.writeAsBytes(const [0x4D, 0x5A]);
          await UpdatePrefsStore(filePath: prefsPath).save(
            const UpdatePreferences(
              autoCheckOnStartup: false,
              cachedPackage: CachedUpdatePackage(
                version: '1.3.0',
                fileName: oldFileName,
                sha256: 'deadbeef',
              ),
            ),
          );
        });

        final server = await tester.runAsync(
          () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
        );
        addTearDown(() => server!.close(force: true));
        server!.listen((req) async {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode([_releasePayload('v1.4.0')]));
          await req.response.close();
        });

        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
          prefsStore: UpdatePrefsStore(filePath: prefsPath),
          updatesCacheDir: cacheDir,
          platformInstaller: FakeUpdatePlatformInstaller(),
          storageMode: StorageMode.windowsInstalled,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);
        await tester.runAsync(() => controller.initializeAndAutoCheck());

        await tester.pumpWidget(
          _wrapLocalized(
            AboutPage(
              appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
              schemaVersion: 2,
              deviceId: kTestDeviceId,
              storageMode: StorageMode.windowsInstalled,
              updateController: controller,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Initially shows the verified cached v1.3.0 package + secondary re-check button.
        expect(find.text('立即安装 v1.3.0'), findsOneWidget);
        expect(find.byKey(const Key('about_recheck_update_button')), findsOneWidget);

        // Tap secondary "重新检查更新" -> discovers newer v1.4.0 -> dialog opens.
        await tester.tap(find.byKey(const Key('about_recheck_update_button')));
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('update_available_dialog')),
        );
        expect(find.text('v1.2.0 → v1.4.0'), findsOneWidget);

        // Dismiss dialog with "稍后再说" -> AboutPage promotes v1.4.0 over older cached v1.3.0.
        await tester.tap(find.byKey(const Key('update_dialog_later_button')));
        await tester.pumpAndSettle();

        expect(find.text('发现新版本 v1.4.0'), findsOneWidget);
        expect(find.text('下载新版本 v1.4.0'), findsOneWidget);
        expect(find.text('立即安装 v1.3.0'), findsNothing);
      },
    );
  });
}
