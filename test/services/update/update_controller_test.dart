import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/domain/update/semantic_version.dart';
import 'package:jiumi_inventory/services/update/github_release_source.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:jiumi_inventory/services/update/update_prefs_store.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_update_platform_installer.dart';

Map<String, Object?> _releasePayload(
  String tag, {
  String body = 'Release notes',
  bool draft = false,
  bool prerelease = false,
}) {
  final ver = tag.startsWith('v') ? tag.substring(1) : tag;
  return {
    'tag_name': tag,
    'draft': draft,
    'prerelease': prerelease,
    'body': body,
    'html_url': 'https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/$tag',
    'published_at': '2026-12-26T00:00:00Z',
    'assets': [
      {
        'name': 'JiuMi-Inventory-v$ver-windows-x64-setup.exe',
        'browser_download_url':
            'https://github.com/ZLiLiang/JiuMi-Inventory/releases/download/$tag/JiuMi-Inventory-v$ver-windows-x64-setup.exe',
        'size': 26214400,
      },
    ],
  };
}

void main() {
  group('UpdateController', () {
    test('startup auto-check discovers newer release, sets pending prompt and badge', () async {
      final tempDir = await Directory.systemTemp.createTemp('jiumi_uc_auto_');
      addTearDown(() => tempDir.delete(recursive: true));

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode([_releasePayload('v1.3.0', body: 'New features')]));
        await req.response.close();
      });

      final controller = UpdateController(
        releaseSource: GitHubReleaseSource(
          apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
        ),
        prefsStore: UpdatePrefsStore(
          filePath: p.join(tempDir.path, 'update_prefs.json'),
        ),
        platformInstaller: FakeUpdatePlatformInstaller(),
        appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        storageMode: StorageMode.windowsInstalled,
      );
      addTearDown(controller.dispose);

      await controller.initializeAndAutoCheck();

      expect(controller.status, UpdateStatus.available);
      expect(controller.availableRelease?.version, const SemanticVersion(1, 3, 0));
      expect(controller.pendingPromptRelease?.version, const SemanticVersion(1, 3, 0));
      expect(controller.hasUnreadUpdateBadge, isTrue);
      expect(
        controller.matchedAsset?.name,
        'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe',
      );
    });

    test('startup auto-check is completely silent on offline/network errors', () async {
      final tempDir = await Directory.systemTemp.createTemp('jiumi_uc_offline_');
      addTearDown(() => tempDir.delete(recursive: true));

      final closedServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = closedServer.port;
      await closedServer.close(force: true);

      final controller = UpdateController(
        releaseSource: GitHubReleaseSource(
          apiBaseUri: Uri.parse('http://127.0.0.1:$port'),
          timeout: const Duration(seconds: 2),
        ),
        prefsStore: UpdatePrefsStore(
          filePath: p.join(tempDir.path, 'update_prefs.json'),
        ),
        platformInstaller: FakeUpdatePlatformInstaller(),
        appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        storageMode: StorageMode.windowsInstalled,
      );
      addTearDown(controller.dispose);

      await controller.initializeAndAutoCheck();

      expect(controller.status, UpdateStatus.idle);
      expect(controller.lastError, isNull);
      expect(controller.pendingPromptRelease, isNull);
      expect(controller.hasUnreadUpdateBadge, isFalse);
    });

    test('autoCheckOnStartup=false skips network call on startup and persists across restarts', () async {
      final tempDir = await Directory.systemTemp.createTemp('jiumi_uc_toggle_');
      addTearDown(() => tempDir.delete(recursive: true));

      var requestCount = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        requestCount++;
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode([_releasePayload('v1.3.0')]));
        await req.response.close();
      });

      final prefsPath = p.join(tempDir.path, 'update_prefs.json');
      final source = GitHubReleaseSource(
        apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
      );

      final first = UpdateController(
        releaseSource: source,
        prefsStore: UpdatePrefsStore(filePath: prefsPath),
        platformInstaller: FakeUpdatePlatformInstaller(),
        appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        storageMode: StorageMode.windowsInstalled,
      );
      addTearDown(first.dispose);
      await first.setAutoCheckOnStartup(false);

      final restarted = UpdateController(
        releaseSource: source,
        prefsStore: UpdatePrefsStore(filePath: prefsPath),
        platformInstaller: FakeUpdatePlatformInstaller(),
        appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        storageMode: StorageMode.windowsInstalled,
      );
      addTearDown(restarted.dispose);
      await restarted.initializeAndAutoCheck();

      expect(restarted.preferences.autoCheckOnStartup, isFalse);
      expect(requestCount, 0);
    });

    test('skipVersion suppresses startup prompt and badge, manual check overrides skip, and newer version resumes auto prompt', () async {
      final tempDir = await Directory.systemTemp.createTemp('jiumi_uc_skip_');
      addTearDown(() => tempDir.delete(recursive: true));

      var currentServerTag = 'v1.3.0';
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode([_releasePayload(currentServerTag)]));
        await req.response.close();
      });

      final prefsPath = p.join(tempDir.path, 'update_prefs.json');
      final source = GitHubReleaseSource(
        apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
      );

      // Run 1: discover 1.3.0 and skip it.
      final run1 = UpdateController(
        releaseSource: source,
        prefsStore: UpdatePrefsStore(filePath: prefsPath),
        platformInstaller: FakeUpdatePlatformInstaller(),
        appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        storageMode: StorageMode.windowsInstalled,
      );
      addTearDown(run1.dispose);
      await run1.initializeAndAutoCheck();
      await run1.skipVersion(const SemanticVersion(1, 3, 0));
      expect(run1.hasUnreadUpdateBadge, isFalse);
      expect(run1.pendingPromptRelease, isNull);

      // Run 2 (restart): auto-check stays quiet for skipped 1.3.0.
      final run2 = UpdateController(
        releaseSource: source,
        prefsStore: UpdatePrefsStore(filePath: prefsPath),
        platformInstaller: FakeUpdatePlatformInstaller(),
        appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        storageMode: StorageMode.windowsInstalled,
      );
      addTearDown(run2.dispose);
      await run2.initializeAndAutoCheck();
      expect(run2.pendingPromptRelease, isNull);
      expect(run2.hasUnreadUpdateBadge, isFalse);

      // Manual check still surfaces skipped 1.3.0.
      final manualOutcome = await run2.checkForUpdates(manual: true);
      expect(manualOutcome.kind, UpdateCheckOutcomeKind.updateAvailable);
      expect(manualOutcome.release?.version, const SemanticVersion(1, 3, 0));

      // Run 3 (even newer 1.4.0 released): auto-check prompts again and shows badge.
      currentServerTag = 'v1.4.0';
      final run3 = UpdateController(
        releaseSource: source,
        prefsStore: UpdatePrefsStore(filePath: prefsPath),
        platformInstaller: FakeUpdatePlatformInstaller(),
        appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        storageMode: StorageMode.windowsInstalled,
      );
      addTearDown(run3.dispose);
      await run3.initializeAndAutoCheck();
      expect(run3.pendingPromptRelease?.version, const SemanticVersion(1, 4, 0));
      expect(run3.hasUnreadUpdateBadge, isTrue);
    });

    test('dismissPromptForSession keeps badge and does not suppress next startup check', () async {
      final tempDir = await Directory.systemTemp.createTemp('jiumi_uc_later_');
      addTearDown(() => tempDir.delete(recursive: true));

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode([_releasePayload('v1.3.0')]));
        await req.response.close();
      });

      final prefsPath = p.join(tempDir.path, 'update_prefs.json');
      final source = GitHubReleaseSource(
        apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
      );

      final run1 = UpdateController(
        releaseSource: source,
        prefsStore: UpdatePrefsStore(filePath: prefsPath),
        platformInstaller: FakeUpdatePlatformInstaller(),
        appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        storageMode: StorageMode.windowsInstalled,
      );
      addTearDown(run1.dispose);
      await run1.initializeAndAutoCheck();
      run1.dismissPromptForSession();
      expect(run1.pendingPromptRelease, isNull);
      expect(run1.hasUnreadUpdateBadge, isTrue);

      final run2 = UpdateController(
        releaseSource: source,
        prefsStore: UpdatePrefsStore(filePath: prefsPath),
        platformInstaller: FakeUpdatePlatformInstaller(),
        appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        storageMode: StorageMode.windowsInstalled,
      );
      addTearDown(run2.dispose);
      await run2.initializeAndAutoCheck();
      expect(run2.pendingPromptRelease?.version, const SemanticVersion(1, 3, 0));
    });

    test('single-flight guard coalesces concurrent checkForUpdates calls and browser fallback opens URL', () async {
      final tempDir = await Directory.systemTemp.createTemp('jiumi_uc_sf_');
      addTearDown(() => tempDir.delete(recursive: true));

      var hits = 0;
      final gate = Completer<void>();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        hits++;
        await gate.future;
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode([_releasePayload('v1.2.0')]));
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
        platformInstaller: installer,
        appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        storageMode: StorageMode.iosPrivate,
      );
      addTearDown(controller.dispose);

      final f1 = controller.checkForUpdates(manual: true);
      final f2 = controller.checkForUpdates(manual: true);
      gate.complete();
      final results = await Future.wait([f1, f2]);

      expect(hits, 1);
      expect(results[0].kind, UpdateCheckOutcomeKind.upToDate);
      expect(results[1].kind, UpdateCheckOutcomeKind.upToDate);

      final opened = await controller.openReleasePageInBrowser();
      expect(opened, isTrue);
      expect(
        installer.openedUrls.single,
        Uri.parse('https://github.com/ZLiLiang/JiuMi-Inventory/releases/latest'),
      );
    });
  });
}
