import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/domain/update/release_models.dart';
import 'package:jiumi_inventory/domain/update/update_exceptions.dart';
import 'package:jiumi_inventory/services/update/github_release_source.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:jiumi_inventory/services/update/update_platform_installer.dart';
import 'package:jiumi_inventory/services/update/update_prefs_store.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_update_platform_installer.dart';

Map<String, Object?> _releaseJson({
  required int port,
  String tag = 'v1.3.0',
  List<Map<String, Object?>>? assets,
}) {
  final ver = tag.startsWith('v') ? tag.substring(1) : tag;
  return {
    'tag_name': tag,
    'draft': false,
    'prerelease': false,
    'body': 'Release $tag notes',
    'html_url': 'https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/$tag',
    'published_at': '2026-12-26T00:00:00Z',
    'assets': assets ??
        [
          {
            'name': 'JiuMi-Inventory-v$ver-windows-x64-setup.exe',
            'browser_download_url':
                'http://127.0.0.1:$port/redirect/JiuMi-Inventory-v$ver-windows-x64-setup.exe',
            'size': 24 * 1024,
          },
          {
            'name': 'JiuMi-Inventory-v$ver-windows-x64-portable.zip',
            'browser_download_url':
                'http://127.0.0.1:$port/files/JiuMi-Inventory-v$ver-windows-x64-portable.zip',
            'size': 24 * 1024,
          },
          {
            'name': 'JiuMi-Inventory-v$ver-android-arm64-v8a.apk',
            'browser_download_url':
                'http://127.0.0.1:$port/files/JiuMi-Inventory-v$ver-android-arm64-v8a.apk',
            'size': 24 * 1024,
          },
          {
            'name': 'JiuMi-Inventory-v$ver-android-armeabi-v7a.apk',
            'browser_download_url':
                'http://127.0.0.1:$port/files/JiuMi-Inventory-v$ver-android-armeabi-v7a.apk',
            'size': 24 * 1024,
          },
          {
            'name': 'SHA256SUMS-windows.txt',
            'browser_download_url':
                'http://127.0.0.1:$port/files/SHA256SUMS-windows.txt',
            'size': 256,
          },
          {
            'name': 'SHA256SUMS-android.txt',
            'browser_download_url':
                'http://127.0.0.1:$port/files/SHA256SUMS-android.txt',
            'size': 256,
          },
        ],
  };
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

  group('UpdateController download, SHA-256 verification, and cache lifecycle',
      () {
    test(
      'downloads via redirect, verifies SHA-256, atomically renames .part, persists cache, and delegates install',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('jiumi_ctrl_dl_ok_');
        addTearDown(() => tempDir.delete(recursive: true));
        final cacheDir = p.join(tempDir.path, 'updates');
        final prefsPath = p.join(tempDir.path, 'update_prefs.json');

        final payload = List<int>.generate(24 * 1024, (i) => i % 251);
        final payloadSha = sha256.convert(payload).toString();
        const fileName = 'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe';

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          if (req.uri.path == '/repos/ZLiLiang/JiuMi-Inventory/releases') {
            req.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.json
              ..write(jsonEncode([_releaseJson(port: server.port)]));
            await req.response.close();
            return;
          }
          if (req.uri.path == '/redirect/$fileName') {
            req.response
              ..statusCode = HttpStatus.found
              ..headers.set(
                HttpHeaders.locationHeader,
                'http://127.0.0.1:${server.port}/files/$fileName',
              );
            await req.response.close();
            return;
          }
          if (req.uri.path == '/files/$fileName') {
            req.response
              ..statusCode = HttpStatus.ok
              ..headers.contentLength = payload.length;
            req.response.add(payload);
            await req.response.close();
            return;
          }
          if (req.uri.path == '/files/SHA256SUMS-windows.txt') {
            req.response
              ..statusCode = HttpStatus.ok
              ..write('$payloadSha  $fileName\n');
            await req.response.close();
            return;
          }
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
        });

        final installer = FakeUpdatePlatformInstaller();
        final statuses = <UpdateStatus>[];
        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
          prefsStore: UpdatePrefsStore(filePath: prefsPath),
          platformInstaller: installer,
          storageMode: StorageMode.windowsInstalled,
          updatesCacheDir: cacheDir,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);
        controller.addListener(() => statuses.add(controller.status));

        final outcome = await controller.checkForUpdates(manual: true);
        expect(outcome.kind, UpdateCheckOutcomeKind.updateAvailable);

        final ok = await controller.startUpdateDownload();
        expect(ok, isTrue);
        expect(statuses, contains(UpdateStatus.downloading));
        expect(statuses, contains(UpdateStatus.verifying));
        expect(controller.status, UpdateStatus.readyToInstall);
        expect(controller.hasPendingInstallPrompt, isTrue);
        expect(controller.verifiedCachedPackage, isNotNull);
        expect(controller.verifiedCachedPackage!.version, '1.3.0');
        expect(controller.verifiedCachedPackage!.fileName, fileName);
        expect(controller.verifiedCachedPackage!.sha256, payloadSha);

        // .part is gone, final file exists with exact bytes.
        final finalPath = p.join(cacheDir, fileName);
        expect(File('$finalPath.part').existsSync(), isFalse);
        expect(File(finalPath).existsSync(), isTrue);
        expect(await File(finalPath).readAsBytes(), payload);

        // Persisted in update_prefs.json.
        final savedPrefs = await UpdatePrefsStore(filePath: prefsPath).load();
        expect(savedPrefs.cachedPackage, controller.verifiedCachedPackage);

        // Installing delegates to UpdatePlatformInstaller.
        final installResult = await controller.installVerifiedUpdate();
        expect(installResult.kind, UpdateInstallOutcomeKind.launched);
        expect(installer.launchedWindowsInstallers, [finalPath]);
      },
    );

    test(
      'Android selects device ABI, verifies SHA256SUMS-android.txt, and falls back to browser when ABI incompatible',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('jiumi_ctrl_abi_');
        addTearDown(() => tempDir.delete(recursive: true));
        final cacheDir = p.join(tempDir.path, 'updates');

        final payload = utf8.encode('fake-armeabi-v7a-apk-bytes');
        final payloadSha = sha256.convert(payload).toString();
        const apkName = 'JiuMi-Inventory-v1.3.0-android-armeabi-v7a.apk';

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          if (req.uri.path == '/repos/ZLiLiang/JiuMi-Inventory/releases') {
            req.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.json
              ..write(jsonEncode([_releaseJson(port: server.port)]));
            await req.response.close();
            return;
          }
          if (req.uri.path == '/files/$apkName') {
            req.response
              ..statusCode = HttpStatus.ok
              ..headers.contentLength = payload.length;
            req.response.add(payload);
            await req.response.close();
            return;
          }
          if (req.uri.path == '/files/SHA256SUMS-android.txt') {
            req.response
              ..statusCode = HttpStatus.ok
              ..write('$payloadSha  $apkName\n');
            await req.response.close();
            return;
          }
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
        });

        // Case 1: armeabi-v7a device downloads matching APK and delegates installAndroidApk.
        final arm32Installer = FakeUpdatePlatformInstaller(
          supportedAndroidAbis: const ['armeabi-v7a'],
        );
        final arm32Controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
          prefsStore: UpdatePrefsStore(
            filePath: p.join(tempDir.path, 'prefs_arm32.json'),
          ),
          platformInstaller: arm32Installer,
          storageMode: StorageMode.androidPrivate,
          updatesCacheDir: cacheDir,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(arm32Controller.dispose);

        await arm32Controller.checkForUpdates(manual: true);
        expect(await arm32Controller.startUpdateDownload(), isTrue);
        expect(arm32Controller.verifiedCachedPackage!.fileName, apkName);
        final result = await arm32Controller.installVerifiedUpdate();
        expect(result.kind, UpdateInstallOutcomeKind.launched);
        expect(arm32Installer.installedAndroidApks, [p.join(cacheDir, apkName)]);

        // Case 2: x86_64 device has no compatible APK -> falls back to browser open.
        final x86Installer = FakeUpdatePlatformInstaller(
          supportedAndroidAbis: const ['x86_64'],
        );
        final x86Controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
          prefsStore: UpdatePrefsStore(
            filePath: p.join(tempDir.path, 'prefs_x86.json'),
          ),
          platformInstaller: x86Installer,
          storageMode: StorageMode.androidPrivate,
          updatesCacheDir: cacheDir,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(x86Controller.dispose);

        await x86Controller.checkForUpdates(manual: true);
        expect(await x86Controller.startUpdateDownload(), isFalse);
        expect(
          x86Installer.openedUrls,
          [
            Uri.parse(
              'https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/v1.3.0',
            ),
          ],
        );
      },
    );

    test(
      'corrupted SHA-256 deletes .part, blocks install, and surfaces checksumMismatch error',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('jiumi_ctrl_badsha_');
        addTearDown(() => tempDir.delete(recursive: true));
        final cacheDir = p.join(tempDir.path, 'updates');
        const fileName = 'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe';

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          if (req.uri.path == '/repos/ZLiLiang/JiuMi-Inventory/releases') {
            req.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.json
              ..write(jsonEncode([_releaseJson(port: server.port)]));
            await req.response.close();
            return;
          }
          if (req.uri.path == '/redirect/$fileName') {
            req.response
              ..statusCode = HttpStatus.ok
              ..add(utf8.encode('corrupted-binary-payload'));
            await req.response.close();
            return;
          }
          if (req.uri.path == '/files/SHA256SUMS-windows.txt') {
            req.response
              ..statusCode = HttpStatus.ok
              ..write('${'0' * 64}  $fileName\n');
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
          platformInstaller: FakeUpdatePlatformInstaller(),
          storageMode: StorageMode.windowsInstalled,
          updatesCacheDir: cacheDir,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        await controller.checkForUpdates(manual: true);
        final ok = await controller.startUpdateDownload();

        expect(ok, isFalse);
        expect(controller.status, UpdateStatus.error);
        expect(
          controller.lastError,
          isA<UpdateException>().having(
            (e) => e.code,
            'code',
            UpdateErrorCode.checksumMismatch,
          ),
        );
        expect(controller.verifiedCachedPackage, isNull);
        expect(controller.hasPendingInstallPrompt, isFalse);
        expect(File(p.join(cacheDir, '$fileName.part')).existsSync(), isFalse);
        expect(File(p.join(cacheDir, fileName)).existsSync(), isFalse);
      },
    );

    test(
      'missing SHA256SUMS asset blocks install with checksumMissing error',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('jiumi_ctrl_nosha_');
        addTearDown(() => tempDir.delete(recursive: true));
        final cacheDir = p.join(tempDir.path, 'updates');
        const fileName = 'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe';

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode([
                _releaseJson(
                  port: server.port,
                  assets: [
                    {
                      'name': fileName,
                      'browser_download_url':
                          'http://127.0.0.1:${server.port}/files/$fileName',
                      'size': 1024,
                    },
                  ],
                ),
              ]),
            );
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
          storageMode: StorageMode.windowsInstalled,
          updatesCacheDir: cacheDir,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        await controller.checkForUpdates(manual: true);
        final ok = await controller.startUpdateDownload();

        expect(ok, isFalse);
        expect(controller.status, UpdateStatus.error);
        expect(
          controller.lastError,
          isA<UpdateException>().having(
            (e) => e.code,
            'code',
            UpdateErrorCode.checksumMissing,
          ),
        );
        expect(controller.verifiedCachedPackage, isNull);
      },
    );

    test(
      'single-flight download guard coalesces concurrent calls and deferInstall reuses verified cache without re-downloading',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('jiumi_ctrl_reuse_');
        addTearDown(() => tempDir.delete(recursive: true));
        final cacheDir = p.join(tempDir.path, 'updates');
        final prefsPath = p.join(tempDir.path, 'update_prefs.json');

        final payload = utf8.encode('verified-installer-bytes');
        final payloadSha = sha256.convert(payload).toString();
        const fileName = 'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe';
        var fileDownloadHits = 0;

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          if (req.uri.path == '/repos/ZLiLiang/JiuMi-Inventory/releases') {
            req.response
              ..statusCode = HttpStatus.ok
              ..headers.contentType = ContentType.json
              ..write(jsonEncode([_releaseJson(port: server.port)]));
            await req.response.close();
            return;
          }
          if (req.uri.path == '/redirect/$fileName') {
            fileDownloadHits++;
            await Future<void>.delayed(const Duration(milliseconds: 40));
            req.response
              ..statusCode = HttpStatus.ok
              ..headers.contentLength = payload.length;
            req.response.add(payload);
            await req.response.close();
            return;
          }
          if (req.uri.path == '/files/SHA256SUMS-windows.txt') {
            req.response
              ..statusCode = HttpStatus.ok
              ..write('$payloadSha  $fileName\n');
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
          prefsStore: UpdatePrefsStore(filePath: prefsPath),
          platformInstaller: FakeUpdatePlatformInstaller(),
          storageMode: StorageMode.windowsInstalled,
          updatesCacheDir: cacheDir,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        await controller.checkForUpdates(manual: true);

        // Concurrent calls coalesce into a single download request.
        final results = await Future.wait([
          controller.startUpdateDownload(),
          controller.startUpdateDownload(),
        ]);
        expect(results, [true, true]);
        expect(fileDownloadHits, 1);

        // Choose "稍后安装" -> preserves cache & badge, clears prompt flag.
        controller.deferInstall();
        expect(controller.hasPendingInstallPrompt, isFalse);
        expect(controller.status, UpdateStatus.readyToInstall);
        expect(controller.hasUnreadUpdateBadge, isTrue);

        // Triggering startUpdateDownload again reuses cache with 0 new HTTP hits.
        expect(await controller.startUpdateDownload(), isTrue);
        expect(fileDownloadHits, 1);
        expect(controller.hasPendingInstallPrompt, isTrue);

        // Fresh controller on restart restores verified cache & badge without re-downloading.
        final restarted = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
          prefsStore: UpdatePrefsStore(filePath: prefsPath),
          platformInstaller: FakeUpdatePlatformInstaller(),
          storageMode: StorageMode.windowsInstalled,
          updatesCacheDir: cacheDir,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(restarted.dispose);

        await restarted.initializeAndAutoCheck();
        expect(restarted.status, UpdateStatus.readyToInstall);
        expect(restarted.verifiedCachedPackage!.version, '1.3.0');
        expect(restarted.hasUnreadUpdateBadge, isTrue);
        expect(fileDownloadHits, 1);
      },
    );

    test(
      'startup cleanup removes stale .part leftovers and cached packages with version <= currentSemver',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('jiumi_ctrl_prune_');
        addTearDown(() => tempDir.delete(recursive: true));
        final cacheDir = p.join(tempDir.path, 'updates');
        final prefsPath = p.join(tempDir.path, 'update_prefs.json');
        await Directory(cacheDir).create(recursive: true);

        final partLeftover = File(
          p.join(cacheDir, 'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe.part'),
        );
        await partLeftover.writeAsString('partial');

        final oldInstaller = File(
          p.join(cacheDir, 'JiuMi-Inventory-v1.2.0-windows-x64-setup.exe'),
        );
        await oldInstaller.writeAsString('already-installed');

        final prefsStore = UpdatePrefsStore(filePath: prefsPath);
        await prefsStore.save(
          const UpdatePreferences(
            autoCheckOnStartup: false,
            cachedPackage: CachedUpdatePackage(
              version: '1.2.0',
              fileName: 'JiuMi-Inventory-v1.2.0-windows-x64-setup.exe',
              sha256: 'abc',
            ),
          ),
        );

        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:1'),
          ),
          prefsStore: prefsStore,
          platformInstaller: FakeUpdatePlatformInstaller(),
          storageMode: StorageMode.windowsInstalled,
          updatesCacheDir: cacheDir,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        await controller.initializeAndAutoCheck();

        expect(partLeftover.existsSync(), isFalse);
        expect(oldInstaller.existsSync(), isFalse);
        expect(controller.verifiedCachedPackage, isNull);
        expect(controller.status, UpdateStatus.idle);
        expect(controller.hasUnreadUpdateBadge, isFalse);

        final reloaded = await prefsStore.load();
        expect(reloaded.cachedPackage, isNull);
      },
    );

    test(
      'Android empty or failed ABI query degrades to browser fallback and surfaces openBrowserFailed if browser launch fails',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode([_releaseJson(port: server.port)]));
          await req.response.close();
        });

        final installer = FakeUpdatePlatformInstaller(
          supportedAndroidAbis: const <String>[],
          openExternalUrlResult: false,
        );
        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
          platformInstaller: installer,
          storageMode: StorageMode.androidPrivate,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        final outcome = await controller.checkForUpdates(manual: true);
        expect(outcome.kind, UpdateCheckOutcomeKind.updateAvailable);
        expect(controller.supportedAndroidAbis, isEmpty);
        expect(controller.matchedAsset, isNull);

        final downloaded = await controller.startUpdateDownload();
        expect(downloaded, isFalse);
        expect(installer.openedUrls, hasLength(1));
        expect(controller.status, UpdateStatus.error);
        expect(controller.hasDownloadError, isTrue);
        expect(
          controller.lastError,
          isA<UpdateException>().having(
            (e) => e.code,
            'code',
            UpdateErrorCode.openBrowserFailed,
          ),
        );
      },
    );

    test(
      'startUpdateDownload is blocked while checkForUpdates is in flight, and concurrent installVerifiedUpdate calls share one handoff',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('jiumi_ctrl_race_');
        addTearDown(() => tempDir.delete(recursive: true));
        final cacheDir = p.join(tempDir.path, 'updates');
        final prefsPath = p.join(tempDir.path, 'update_prefs.json');
        const fileName = 'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe';
        final cachedFile = File(p.join(cacheDir, fileName));
        await cachedFile.parent.create(recursive: true);
        await cachedFile.writeAsBytes(const [0x4D, 0x5A]);

        final prefsStore = UpdatePrefsStore(filePath: prefsPath);
        await prefsStore.save(
          const UpdatePreferences(
            autoCheckOnStartup: false,
            cachedPackage: CachedUpdatePackage(
              version: '1.3.0',
              fileName: fileName,
              sha256: 'deadbeef',
            ),
          ),
        );

        final releaseCheckGate = Future<void>.delayed(
          const Duration(milliseconds: 80),
        );
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          await releaseCheckGate;
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode([_releaseJson(port: server.port)]));
          await req.response.close();
        });

        var installCalls = 0;
        final installer = _SlowInstallPlatformInstaller(
          onInstall: () async {
            installCalls++;
            await Future<void>.delayed(const Duration(milliseconds: 60));
            return const UpdateInstallResult.launched();
          },
        );

        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
          prefsStore: prefsStore,
          platformInstaller: installer,
          storageMode: StorageMode.windowsInstalled,
          updatesCacheDir: cacheDir,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        await controller.initializeAndAutoCheck();
        expect(controller.verifiedCachedPackage?.version, '1.3.0');

        // Start a check and immediately attempt a download while check is in flight.
        final checkFuture = controller.checkForUpdates(manual: true);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        final dlBlocked = await controller.startUpdateDownload();
        expect(dlBlocked, isFalse);
        await checkFuture;

        // Fire two concurrent installVerifiedUpdate calls -> only 1 OS handoff runs.
        final results = await Future.wait([
          controller.installVerifiedUpdate(),
          controller.installVerifiedUpdate(),
        ]);
        expect(results.every((r) => r.kind == UpdateInstallOutcomeKind.launched),
            isTrue);
        expect(installCalls, 1);
      },
    );
  });
}

class _SlowInstallPlatformInstaller extends FakeUpdatePlatformInstaller {
  _SlowInstallPlatformInstaller({required this.onInstall});

  final Future<UpdateInstallResult> Function() onInstall;

  @override
  Future<UpdateInstallResult> launchWindowsInstaller({
    required String installerPath,
    Future<void> Function()? onBeforeExit,
  }) async {
    return onInstall();
  }
}
