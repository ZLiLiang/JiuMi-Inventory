import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/domain/update/release_models.dart';
import 'package:jiumi_inventory/domain/update/release_source.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:jiumi_inventory/services/update/update_platform_installer.dart';
import 'package:jiumi_inventory/services/update/update_prefs_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../../support/fake_clock.dart';
import '../../support/fake_lan_sync_support.dart';

AppDatabase _openTestFileDb(
  File file, {
  required String deviceId,
  required Clock clock,
}) {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  file.parent.createSync(recursive: true);
  return AppDatabase(
    NativeDatabase(file, setup: AppDatabase.configureFileConnection),
    deviceId: deviceId,
    clock: clock,
  );
}

class _OfflineReleaseSource implements ReleaseSource {
  @override
  Uri get fallbackReleasePageUrl =>
      Uri.parse('https://github.com/ZLiLiang/JiuMi-Inventory/releases/latest');

  @override
  Future<ReleaseInfo?> fetchLatestRelease() async => null;
}

UpdateController _createOfflineUpdateController(StorageLayout layout) {
  return UpdateController(
    releaseSource: _OfflineReleaseSource(),
    prefsStore: UpdatePrefsStore(
      filePath: layout.updatePrefsJsonPath,
      platformIO: const DartPlatformIO(),
    ),
    updatesCacheDir: layout.updatesCacheDir,
    platformInstaller: const DefaultUpdatePlatformInstaller(),
    storageMode: layout.mode,
  );
}

Future<void> _waitForFinder(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 6),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
    if (finder.evaluate().isNotEmpty) {
      return;
    }
  }
  expect(finder, findsOneWidget);
}

StorageLayout _buildAndroidLayout(String rootPath) {
  final dataDir = p.join(rootPath, 'data');
  final backupsDir = p.join(dataDir, 'backups');
  return StorageLayout(
    mode: StorageMode.androidPrivate,
    rootDir: rootPath,
    dataDir: dataDir,
    databasePath: p.join(dataDir, 'inventory.sqlite'),
    deviceJsonPath: p.join(dataDir, 'device.json'),
    syncPeersJsonPath: p.join(dataDir, 'sync_peers.json'),
    exportPrefsJsonPath: p.join(dataDir, 'export_prefs.json'),
    updatePrefsJsonPath: p.join(dataDir, 'update_prefs.json'),
    backupsDir: backupsDir,
    autoBackupsDir: p.join(backupsDir, 'auto'),
    preRestoreBackupsDir: p.join(backupsDir, 'pre-restore'),
    preMigrationBackupsDir: p.join(backupsDir, 'pre-migration'),
    exportCacheDir: p.join(dataDir, 'export_cache'),
    backupCacheDir: p.join(dataDir, 'backup_cache'),
    updatesCacheDir: p.join(dataDir, 'updates_cache'),
  );
}

void main() {
  group('Android restore conflict dialog remote .jmbak overwrite', () {
    HttpOverrides? previousHttpOverrides;

    setUp(() {
      previousHttpOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
    });

    tearDown(() {
      HttpOverrides.global = previousHttpOverrides;
    });

    testWidgets(
      'tapping overwrite downloads host .jmbak, creates pre-restore snapshot, hot-reloads UI, clears banner/badge, and resumes SSE auto-sync',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final clockHost = FakeClock(DateTime.utc(2026, 12, 20, 14, 0, 0));
        final clockClient = FakeClock(DateTime.utc(2026, 12, 20, 14, 0, 0));
        final hostRoot = await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_ui_host_'),
        );
        final clientRoot = await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_ui_client_'),
        );
        addTearDown(() async {
          if (await hostRoot!.exists()) await hostRoot.delete(recursive: true);
          if (await clientRoot!.exists()) {
            await clientRoot.delete(recursive: true);
          }
        });

        final clientLayout = _buildAndroidLayout(clientRoot!.path);
        final hostDbFile = File(p.join(hostRoot!.path, 'host.sqlite'));
        final hostDb = _openTestFileDb(
          hostDbFile,
          deviceId: 'host-ui-overwrite-1',
          clock: clockHost,
        );
        var activeClientDb = _openTestFileDb(
          File(clientLayout.databasePath),
          deviceId: 'android-ui-overwrite-1',
          clock: clockClient,
        );
        addTearDown(() async {
          await hostDb.close();
          try {
            await activeClientDb.close();
          } catch (_) {}
        });
        await tester.runAsync(() async {
          await hostDb.listWarehouses();
          await activeClientDb.listWarehouses();
        });

        // Write device.json on Android to verify preservation.
        final deviceJsonFile = File(clientLayout.deviceJsonPath);
        await tester.runAsync(() async {
          await deviceJsonFile.parent.create(recursive: true);
          await deviceJsonFile.writeAsString(
            '{"device_id":"android-ui-overwrite-1"}',
            flush: true,
          );
        });

        final hostPeerStore = SyncPeerStore(
          filePath: p.join(hostRoot.path, 'sync_peers.json'),
        );
        final clientPeerStore = SyncPeerStore(
          filePath: clientLayout.syncPeersJsonPath,
        );

        final hostSync = LanSyncService(
          db: hostDb,
          deviceId: 'host-ui-overwrite-1',
          deviceName: 'Windows-Store-PC',
          peerStore: hostPeerStore,
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: NoopDiscoveryTransport(),
          sseDebounce: const Duration(milliseconds: 50),
          sseMaxWait: const Duration(milliseconds: 120),
        );
        addTearDown(hostSync.dispose);

        final hostInventory = InventoryService(
          db: hostDb,
          deviceId: 'host-ui-overwrite-1',
          clock: clockHost,
          onDataMutated: hostSync.notifyLocalDataChanged,
        );
        final clientInventory = InventoryService(
          db: activeClientDb,
          deviceId: 'android-ui-overwrite-1',
          clock: clockClient,
        );

        // 1. Pair host and Android, then diverge and rotate hostSyncEpoch.
        await tester.runAsync(() async {
          await hostInventory.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'HOST-TRUTH-001',
            color: '黑',
            size: 'M',
            quantity: 10,
          );
          final session = await hostSync.startHost();
          final bootstrapClientSync = LanSyncService(
            db: activeClientDb,
            deviceId: 'android-ui-overwrite-1',
            deviceName: 'Android-Phone',
            peerStore: clientPeerStore,
            clock: clockClient,
            discoveryTransport: NoopDiscoveryTransport(),
          );
          await bootstrapClientSync.syncWithPairCode(
            host: session.host,
            port: session.port,
            pairCode: session.pairCode,
          );
          await bootstrapClientSync.dispose();

          // Phone adds local-only style, host rotates epoch (simulating host restore).
          await clientInventory.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'PHONE-STALE-999',
            color: '红',
            size: 'L',
            quantity: 4,
          );
          await hostSync.rotateHostSyncEpoch();
        });

        final offlineUpdateController =
            _createOfflineUpdateController(clientLayout);
        addTearDown(offlineUpdateController.dispose);

        // 2. Mount full JiuMiInventoryApp (Android mode).
        await tester.pumpWidget(
          JiuMiInventoryApp(
            targetPlatformOverride: TargetPlatform.android,
            sessionFuture: Future.value(
              AppSession(
                database: activeClientDb,
                storageMode: StorageMode.androidPrivate,
                deviceId: 'android-ui-overwrite-1',
                clock: clockClient,
                storageLayout: clientLayout,
                syncPeersJsonPath: clientLayout.syncPeersJsonPath,
                exportPrefsJsonPath: clientLayout.exportPrefsJsonPath,
                exportCacheDir: clientLayout.exportCacheDir,
                platformIO: const DartPlatformIO(),
                updateController: offlineUpdateController,
                databaseOpener: (file) async {
                  activeClientDb = _openTestFileDb(
                    file,
                    deviceId: 'android-ui-overwrite-1',
                    clock: clockClient,
                  );
                  return activeClientDb;
                },
              ),
            ),
          ),
        );

        // Banner & badge appear due to host epoch mismatch.
        await _waitForFinder(
          tester,
          find.byKey(const Key('mobile_restore_conflict_banner')),
        );
        expect(find.text('PHONE-STALE-999'), findsOneWidget);
        expect(
          find.byKey(const Key('mobile_lan_sync_conflict_badge')),
          findsOneWidget,
        );

        // 3. Open conflict dialog and tap "以电脑数据覆盖手机".
        await tester.tap(
          find.byKey(const Key('mobile_restore_conflict_resolve_button')),
        );
        await _waitForFinder(
          tester,
          find.byKey(const Key('lan_sync_restore_conflict_dialog')),
        );
        expect(
          find.byKey(const Key('lan_sync_conflict_overwrite_button')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const Key('lan_sync_conflict_overwrite_button')),
        );

        // Wait for dialog to close and remounted screen to finish loading
        // HOST-TRUTH-001 without PHONE-STALE-999 or conflict banner.
        final deadline = DateTime.now().add(const Duration(seconds: 6));
        while (DateTime.now().isBefore(deadline)) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump();
          if (find
                  .byKey(const Key('lan_sync_restore_conflict_dialog'))
                  .evaluate()
                  .isEmpty &&
              find.text('PHONE-STALE-999').evaluate().isEmpty &&
              find.text('HOST-TRUTH-001').evaluate().isNotEmpty &&
              find
                  .byKey(const Key('mobile_restore_conflict_banner'))
                  .evaluate()
                  .isEmpty) {
            break;
          }
        }

        expect(find.text('PHONE-STALE-999'), findsNothing);
        expect(find.text('HOST-TRUTH-001'), findsOneWidget);
        expect(
          find.byKey(const Key('mobile_restore_conflict_banner')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('mobile_lan_sync_conflict_badge')),
          findsNothing,
        );

        // Verify pre-restore snapshot created and device.json preserved.
        final preRestoreFiles = await tester.runAsync(
          () async => Directory(clientLayout.preRestoreBackupsDir)
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.jmbak'))
              .toList(),
        );
        expect(preRestoreFiles, isNotEmpty);
        expect(
          await tester.runAsync(() => deviceJsonFile.readAsString()),
          '{"device_id":"android-ui-overwrite-1"}',
        );

        // 4. Verify foreground SSE auto-sync resumed after overwrite.
        await tester.runAsync(
          () => hostInventory.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'AFTER-OVERWRITE-SSE-002',
            color: '白',
            size: 'S',
            quantity: 3,
          ),
        );
        await _waitForFinder(tester, find.text('AFTER-OVERWRITE-SSE-002'));
      },
    );

    testWidgets(
      'corrupted remote snapshot shows localized error in dialog and preserves original DB and conflict guard',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final clockClient = FakeClock(DateTime.utc(2026, 12, 20, 15, 0, 0));
        final clientRoot = await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_ui_corrupt_'),
        );
        addTearDown(() async {
          if (await clientRoot!.exists()) {
            await clientRoot.delete(recursive: true);
          }
        });
        final clientLayout = _buildAndroidLayout(clientRoot!.path);
        var activeClientDb = _openTestFileDb(
          File(clientLayout.databasePath),
          deviceId: 'android-ui-corrupt-1',
          clock: clockClient,
        );
        addTearDown(() async {
          try {
            await activeClientDb.close();
          } catch (_) {}
        });
        await tester.runAsync(() => activeClientDb.listWarehouses());

        final clientInventory = InventoryService(
          db: activeClientDb,
          deviceId: 'android-ui-corrupt-1',
          clock: clockClient,
        );
        await tester.runAsync(
          () => clientInventory.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'PHONE-KEEP-INTACT',
            color: '灰',
            size: 'M',
            quantity: 6,
          ),
        );

        final corruptServer = await tester.runAsync(
          () => shelf_io.serve(
            (Request req) {
              if (req.url.path == 'sync/backup-snapshot') {
                return Response.ok(
                  utf8.encode('CORRUPTED-DATA'),
                  headers: const {
                    HttpHeaders.contentTypeHeader: 'application/octet-stream',
                    LanSyncProtocol.hostSyncEpochHeader: 'epoch-new-corrupt',
                  },
                );
              }
              return Response.notFound('not found');
            },
            InternetAddress.loopbackIPv4,
            0,
          ),
        );
        addTearDown(() => corruptServer!.close(force: true));

        final clientPeerStore = SyncPeerStore(
          filePath: clientLayout.syncPeersJsonPath,
        );
        await tester.runAsync(() async {
          await clientPeerStore.upsertPeer(
            SyncPeerRecord(
              peerDeviceId: 'host-corrupt-ui',
              displayName: 'Windows-PC',
              lastHost: '127.0.0.1',
              lastPort: corruptServer!.port,
              pairToken: 'valid-token',
              tokenExpiresAtUtc: clockClient.nowUtcEpochMs() + 100000,
              lastPeerSyncEpoch: 'epoch-old-ui',
            ),
          );
          await clientPeerStore.setRestoreConflictGuard(
            SyncRestoreConflictGuard(
              reason: SyncRestoreConflictReason.hostEpochMismatch,
              detectedAtUtc: clockClient.nowUtcEpochMs(),
              peerDeviceId: 'host-corrupt-ui',
              peerName: 'Windows-PC',
              expectedEpoch: 'epoch-old-ui',
              observedHostEpoch: 'epoch-new-corrupt',
            ),
          );
        });

        final offlineUpdateController =
            _createOfflineUpdateController(clientLayout);
        addTearDown(offlineUpdateController.dispose);

        await tester.pumpWidget(
          JiuMiInventoryApp(
            targetPlatformOverride: TargetPlatform.android,
            sessionFuture: Future.value(
              AppSession(
                database: activeClientDb,
                storageMode: StorageMode.androidPrivate,
                deviceId: 'android-ui-corrupt-1',
                clock: clockClient,
                storageLayout: clientLayout,
                syncPeersJsonPath: clientLayout.syncPeersJsonPath,
                exportPrefsJsonPath: clientLayout.exportPrefsJsonPath,
                exportCacheDir: clientLayout.exportCacheDir,
                platformIO: const DartPlatformIO(),
                updateController: offlineUpdateController,
                databaseOpener: (file) async {
                  activeClientDb = _openTestFileDb(
                    file,
                    deviceId: 'android-ui-corrupt-1',
                    clock: clockClient,
                  );
                  return activeClientDb;
                },
              ),
            ),
          ),
        );

        await _waitForFinder(
          tester,
          find.byKey(const Key('mobile_restore_conflict_banner')),
        );
        await tester.tap(
          find.byKey(const Key('mobile_restore_conflict_resolve_button')),
        );
        await _waitForFinder(
          tester,
          find.byKey(const Key('lan_sync_conflict_overwrite_button')),
        );

        await tester.tap(
          find.byKey(const Key('lan_sync_conflict_overwrite_button')),
        );

        // Localized backup validation error appears inside the dialog.
        await _waitForFinder(
          tester,
          find.textContaining('.jmbak'),
        );
        expect(
          find.byKey(const Key('lan_sync_restore_conflict_dialog')),
          findsOneWidget,
        );

        // Dismiss dialog and verify original data and conflict guard remain intact.
        await tester.tap(
          find.byKey(const Key('lan_sync_conflict_later_button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('PHONE-KEEP-INTACT'), findsOneWidget);
        expect(
          find.byKey(const Key('mobile_restore_conflict_banner')),
          findsOneWidget,
        );
        expect(
          await tester.runAsync(() => clientPeerStore.getRestoreConflictGuard()),
          isNotNull,
        );
      },
    );
  });
}
