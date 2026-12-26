import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/domain/update/release_models.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:jiumi_inventory/services/update/update_platform_installer.dart';
import 'package:jiumi_inventory/services/update/update_prefs_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_clock.dart';
import '../../support/test_database.dart';

class _CapturingWindowsInstaller implements UpdatePlatformInstaller {
  _CapturingWindowsInstaller({
    required this.onLaunchObserved,
  });

  final Future<void> Function(String path) onLaunchObserved;
  final List<String> launchedInstallers = <String>[];
  final List<String> launchedPortableZips = <String>[];

  @override
  Future<bool> openExternalUrl(Uri url) async => true;

  @override
  Future<List<String>> getSupportedAndroidAbis() async => const <String>[];

  @override
  Future<UpdateInstallResult> launchWindowsInstaller({
    required String installerPath,
    Future<void> Function()? onBeforeExit,
  }) async {
    if (onBeforeExit != null) {
      await onBeforeExit();
    }
    await onLaunchObserved(installerPath);
    launchedInstallers.add(installerPath);
    return const UpdateInstallResult.launched();
  }

  @override
  Future<UpdateInstallResult> launchWindowsPortableUpdater({
    required String zipPath,
    Future<void> Function()? onBeforeExit,
  }) async {
    if (onBeforeExit != null) {
      await onBeforeExit();
    }
    await onLaunchObserved(zipPath);
    launchedPortableZips.add(zipPath);
    return const UpdateInstallResult.launched();
  }

  @override
  Future<UpdateInstallResult> installAndroidApk({
    required String apkPath,
  }) async =>
      const UpdateInstallResult.unsupported();

  @override
  Future<bool> canRequestPackageInstalls() async => false;

  @override
  Future<bool> openUnknownSourcesSettings() async => false;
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
  group('Windows pre-exit shutdown hook', () {
    test(
      'performPreExitShutdown stops running LanSyncService and closes AppDatabase cleanly',
      () async {
        final tempDb = await createTempFileTestDatabase();
        addTearDown(() async {
          if (await tempDb.directory.exists()) {
            await tempDb.directory.delete(recursive: true);
          }
        });

        final lanSync = LanSyncService(
          db: tempDb.db,
          deviceId: kTestDeviceId,
          deviceName: 'Test-Win',
          peerStore: SyncPeerStore(
            filePath: p.join(tempDb.directory.path, 'sync_peers.json'),
          ),
          clock: FakeClock(DateTime.utc(2026, 12, 26, 7, 0, 0)),
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostPreferredPort: 0,
        );
        await lanSync.startHost(port: 0);
        expect(lanSync.isHosting, isTrue);

        // Sanity check that DB is open and queryable before shutdown.
        final beforeWarehouses =
            await tempDb.db.select(tempDb.db.warehouses).get();
        expect(beforeWarehouses, isNotNull);

        await performPreExitShutdown(
          lanSyncService: lanSync,
          database: tempDb.db,
        );

        expect(lanSync.isHosting, isFalse);
        // Attempting to query after close must throw, confirming DB is closed.
        await expectLater(
          tempDb.db.select(tempDb.db.warehouses).get(),
          throwsA(anything),
        );
      },
    );

    testWidgets(
      'confirming 立即替换更新 in JiuMiInventoryApp runs pre-exit shutdown hook before handing off to Windows installer',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final tempDb = await tester.runAsync(createTempFileTestDatabase);
        addTearDown(() async {
          if (await tempDb!.directory.exists()) {
            await tempDb.directory.delete(recursive: true);
          }
        });

        final layout = StorageLayout.fromRoot(
          mode: StorageMode.windowsInstalled,
          rootDir: tempDb!.directory.path,
        );
        await tester.runAsync(() async {
          await Directory(layout.updatesCacheDir).create(recursive: true);
          const fileName = 'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe';
          await File(p.join(layout.updatesCacheDir, fileName))
              .writeAsBytes(const [0x4D, 0x5A]);
          await UpdatePrefsStore(filePath: layout.updatePrefsJsonPath).save(
            const UpdatePreferences(
              autoCheckOnStartup: false,
              cachedPackage: CachedUpdatePackage(
                version: '1.3.0',
                fileName: fileName,
                sha256:
                    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
              ),
            ),
          );
        });

        final lanSync = LanSyncService(
          db: tempDb.db,
          deviceId: kTestDeviceId,
          deviceName: 'Win-Shutdown-Test',
          peerStore: SyncPeerStore(filePath: layout.syncPeersJsonPath),
          clock: FakeClock(DateTime.utc(2026, 12, 26, 7, 0, 0)),
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostPreferredPort: 0,
        );
        await tester.runAsync(() => lanSync.startHost(port: 0));
        expect(lanSync.isHosting, isTrue);

        var lanSyncRunningAtHandoff = true;
        var dbClosedAtHandoff = false;

        final installer = _CapturingWindowsInstaller(
          onLaunchObserved: (_) async {
            lanSyncRunningAtHandoff = lanSync.isHosting;
            try {
              await tempDb.db.select(tempDb.db.warehouses).get();
              dbClosedAtHandoff = false;
            } catch (_) {
              dbClosedAtHandoff = true;
            }
          },
        );

        await tester.pumpWidget(
          JiuMiInventoryApp(
            targetPlatformOverride: TargetPlatform.windows,
            sessionFuture: Future.value(
              AppSession(
                database: tempDb.db,
                storageMode: StorageMode.windowsInstalled,
                deviceId: kTestDeviceId,
                storageLayout: layout,
                lanSyncService: lanSync,
                updatePlatformInstaller: installer,
                appBuildInfo:
                    const AppBuildInfo(semver: '1.2.0', buildNumber: '3'),
              ),
            ),
          ),
        );

        // Wait for home screen and startup cache restoration.
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('top_settings_button')),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();

        // Open Settings -> About.
        await tester.tap(find.byKey(const Key('top_settings_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('windows_settings_about_tile')));
        await tester.pumpAndSettle();

        // Wait for startup cache restoration to show "立即安装 v1.3.0" in AboutPage.
        await _pumpUntilFound(
          tester,
          find.textContaining('立即安装'),
        );
        await tester.tap(find.byKey(const Key('about_check_update_button')));
        await tester.pump();

        // Allow real async File.exists(), LanSyncService.dispose(), and AppDatabase.close().
        for (var i = 0; i < 40 && installer.launchedInstallers.isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
        }

        expect(installer.launchedInstallers, hasLength(1));
        expect(lanSyncRunningAtHandoff, isFalse);
        expect(dbClosedAtHandoff, isTrue);
      },
    );
  });
}
