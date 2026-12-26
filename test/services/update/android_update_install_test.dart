import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/services/update/github_release_source.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:jiumi_inventory/services/update/update_platform_installer.dart';
import 'package:jiumi_inventory/services/update/update_prefs_store.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_update_platform_installer.dart';

void main() {
  HttpOverrides? previousHttpOverrides;

  setUp(() {
    previousHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
  });

  tearDown(() {
    HttpOverrides.global = previousHttpOverrides;
  });

  group('Android ABI selection and APK overwrite install controller flow', () {
    test(
      'selects armeabi-v7a APK when device reports 32-bit ABI, verifies SHA-256, and hands off to installAndroidApk',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('jiumi_android_abi_v7a_');
        addTearDown(() => tempDir.delete(recursive: true));
        final cacheDir = p.join(tempDir.path, 'updates');
        final prefsPath = p.join(tempDir.path, 'update_prefs.json');

        final arm64Bytes = utf8.encode('fake-arm64-apk-payload');
        final armV7Bytes = utf8.encode('fake-armeabi-v7a-apk-payload');
        final arm64Sha = sha256.convert(arm64Bytes).toString();
        final armV7Sha = sha256.convert(armV7Bytes).toString();
        const arm64Name = 'JiuMi-Inventory-v1.3.0-android-arm64-v8a.apk';
        const armV7Name = 'JiuMi-Inventory-v1.3.0-android-armeabi-v7a.apk';

        final requestedPaths = <String>[];
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          requestedPaths.add(req.uri.path);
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
                    'body': 'Android ABI release',
                    'html_url':
                        'https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/v1.3.0',
                    'published_at': '2026-12-26T00:00:00Z',
                    'assets': [
                      {
                        'name': arm64Name,
                        'browser_download_url':
                            'http://127.0.0.1:${server.port}/files/$arm64Name',
                        'size': arm64Bytes.length,
                      },
                      {
                        'name': armV7Name,
                        'browser_download_url':
                            'http://127.0.0.1:${server.port}/files/$armV7Name',
                        'size': armV7Bytes.length,
                      },
                      {
                        'name': 'SHA256SUMS-android.txt',
                        'browser_download_url':
                            'http://127.0.0.1:${server.port}/files/SHA256SUMS-android.txt',
                        'size': 256,
                      },
                    ],
                  },
                ]),
              );
            await req.response.close();
            return;
          }
          if (req.uri.path == '/files/$armV7Name') {
            req.response
              ..statusCode = HttpStatus.ok
              ..add(armV7Bytes);
            await req.response.close();
            return;
          }
          if (req.uri.path == '/files/$arm64Name') {
            req.response
              ..statusCode = HttpStatus.ok
              ..add(arm64Bytes);
            await req.response.close();
            return;
          }
          if (req.uri.path == '/files/SHA256SUMS-android.txt') {
            req.response
              ..statusCode = HttpStatus.ok
              ..write('$arm64Sha  $arm64Name\n$armV7Sha  $armV7Name\n');
            await req.response.close();
            return;
          }
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
        });

        final installer = FakeUpdatePlatformInstaller(
          supportedAndroidAbis: const ['armeabi-v7a', 'armeabi'],
        );
        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
          prefsStore: UpdatePrefsStore(filePath: prefsPath),
          updatesCacheDir: cacheDir,
          platformInstaller: installer,
          storageMode: StorageMode.androidPrivate,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        await controller.initializeAndAutoCheck();
        expect(controller.supportedAndroidAbis, ['armeabi-v7a', 'armeabi']);
        expect(controller.matchedAsset?.name, armV7Name);

        final downloaded = await controller.startUpdateDownload();
        expect(downloaded, isTrue);
        expect(controller.verifiedCachedPackage?.fileName, armV7Name);
        expect(requestedPaths, contains('/files/$armV7Name'));
        expect(requestedPaths, isNot(contains('/files/$arm64Name')));

        final result = await controller.installVerifiedUpdate();
        expect(result.kind, UpdateInstallOutcomeKind.launched);
        expect(installer.installedAndroidApks, [p.join(cacheDir, armV7Name)]);
      },
    );

    test(
      'retains verified cached APK when unknown-sources permission is missing and resumes without re-downloading',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('jiumi_android_perm_');
        addTearDown(() => tempDir.delete(recursive: true));
        final cacheDir = p.join(tempDir.path, 'updates');
        final prefsPath = p.join(tempDir.path, 'update_prefs.json');

        final arm64Bytes = utf8.encode('fake-arm64-apk-payload');
        final arm64Sha = sha256.convert(arm64Bytes).toString();
        const arm64Name = 'JiuMi-Inventory-v1.3.0-android-arm64-v8a.apk';
        var apkDownloadCount = 0;

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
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
                    'body': 'Android release',
                    'html_url':
                        'https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/v1.3.0',
                    'published_at': '2026-12-26T00:00:00Z',
                    'assets': [
                      {
                        'name': arm64Name,
                        'browser_download_url':
                            'http://127.0.0.1:${server.port}/files/$arm64Name',
                        'size': arm64Bytes.length,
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
          if (req.uri.path == '/files/$arm64Name') {
            apkDownloadCount++;
            req.response
              ..statusCode = HttpStatus.ok
              ..add(arm64Bytes);
            await req.response.close();
            return;
          }
          if (req.uri.path == '/files/SHA256SUMS-android.txt') {
            req.response
              ..statusCode = HttpStatus.ok
              ..write('$arm64Sha  $arm64Name\n');
            await req.response.close();
            return;
          }
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
        });

        final installer = FakeUpdatePlatformInstaller(
          supportedAndroidAbis: const ['arm64-v8a', 'armeabi-v7a'],
          androidInstallResult:
              const UpdateInstallResult.needsUnknownSourcesPermission(),
          canRequestPackageInstallsResult: false,
        );
        final controller = UpdateController(
          releaseSource: GitHubReleaseSource(
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}'),
          ),
          prefsStore: UpdatePrefsStore(filePath: prefsPath),
          updatesCacheDir: cacheDir,
          platformInstaller: installer,
          storageMode: StorageMode.androidPrivate,
          appBuildInfo: const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
        );
        addTearDown(controller.dispose);

        await controller.initializeAndAutoCheck();
        expect(await controller.startUpdateDownload(), isTrue);
        expect(apkDownloadCount, 1);

        // First install attempt reports missing unknown-sources permission.
        final denied = await controller.installVerifiedUpdate();
        expect(
          denied.kind,
          UpdateInstallOutcomeKind.needsUnknownSourcesPermission,
        );
        expect(controller.status, UpdateStatus.readyToInstall);
        expect(controller.lastError, isNull);
        expect(controller.verifiedCachedPackage?.fileName, arm64Name);

        // User opens unknown-sources settings and grants permission.
        expect(await controller.openUnknownSourcesSettings(), isTrue);
        expect(installer.openUnknownSourcesSettingsCalls, 1);

        installer.canRequestPackageInstallsResult = true;
        installer.androidInstallResult = const UpdateInstallResult.launched();
        expect(await controller.canRequestPackageInstalls(), isTrue);

        // Resuming install uses the already-verified APK with zero re-downloads.
        final resumed = await controller.installVerifiedUpdate();
        expect(resumed.kind, UpdateInstallOutcomeKind.launched);
        expect(apkDownloadCount, 1);
        expect(
          installer.installedAndroidApks,
          [p.join(cacheDir, arm64Name), p.join(cacheDir, arm64Name)],
        );
      },
    );
  });
}
