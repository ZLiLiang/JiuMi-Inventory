import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/backup/backup_models.dart';
import 'package:jiumi_inventory/services/backup/backup_restore_service.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_clock.dart';
import '../../support/fake_lan_sync_support.dart';
import '../../support/fake_platform_io.dart';

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxIterations = 80,
}) async {
  for (var i = 0; i < maxIterations && !condition(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
  }
}

void main() {
  late Directory tempRoot;
  late StorageLayout layout;
  late FakeClock clock;
  late FakePlatformIO platformIO;
  late AppDatabase db;
  final openedDbs = <AppDatabase>[];

  const deviceId = '33333333-3333-4333-8333-333333333333';

  Future<AppDatabase> openTrackedDb(File file) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final instance = AppDatabase(
      NativeDatabase(file, setup: AppDatabase.configureFileConnection),
      deviceId: deviceId,
      clock: clock,
    );
    await instance.listWarehouses();
    openedDbs.add(instance);
    return instance;
  }

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('jiumi_backup_ui_test_');
    layout = StorageLayout.fromRoot(
      mode: StorageMode.windowsInstalled,
      rootDir: p.join(tempRoot.path, 'app_root'),
    );
    for (final dir in [
      layout.rootDir,
      layout.dataDir,
      layout.exportCacheDir,
      layout.backupCacheDir,
      layout.backupsDir,
      layout.autoBackupsDir,
      layout.preRestoreBackupsDir,
      layout.preMigrationBackupsDir,
    ]) {
      await Directory(dir).create(recursive: true);
    }

    clock = FakeClock(DateTime.utc(2026, 12, 16, 11, 0, 0));
    platformIO = FakePlatformIO();
    db = await openTrackedDb(File(layout.databasePath));
  });

  tearDown(() async {
    for (final instance in openedDbs) {
      try {
        await instance.close();
      } catch (_) {}
    }
    openedDbs.clear();
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  testWidgets(
    'Windows Settings -> Backup & Restore lists manifest-only snapshots, gates overwrite behind checkbox, and hot-reloads restored data while preserving device.json & sync_peers.json',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Seed external identity files: device.json remains untouched, and
      // sync_peers.json preserves paired peers while rotating hostSyncEpoch.
      const deviceJson = '{"device_id":"$deviceId","created_at":1}\n';
      const initialHostSyncEpoch = 'epoch-before-restore';
      final syncPeersJson = '${jsonEncode({
        'version': 1,
        'hostSyncEpoch': initialHostSyncEpoch,
        'peers': [
          {
            'peerDeviceId': 'peer-android',
            'displayName': 'Android-Phone',
            'lastHost': '192.168.1.50',
            'lastPort': 45890,
            'pairToken': 'token-peer-android',
            'tokenExpiresAtUtc': 4102444800000,
            'lastSyncedAtUtc': 1700000000000,
          },
        ],
        'issuedTokens': const <Object>[],
      })}\n';
      const validSnapshotName = 'auto_20261216_110000.jmbak';
      const manifestOnlyName = 'pre_restore_20261215_090000.jmbak';

      await tester.runAsync(() async {
        await File(layout.deviceJsonPath).writeAsString(deviceJson);
        await File(layout.syncPeersJsonPath).writeAsString(syncPeersJson);

        // Seed DB with "RESTORED-ITEM" and save a valid auto snapshot.
        final inv = InventoryService(db: db, deviceId: deviceId, clock: clock);
        await inv.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'RESTORED-ITEM',
          color: '藏青',
          size: 'L',
          quantity: 18,
        );
        final helperBackup = BackupRestoreService(
          layout: layout,
          platformIO: platformIO,
          clock: clock,
          getDatabase: () => db,
          openDatabase: openTrackedDb,
          onDatabaseReplaced: (_) async {},
        );
        await helperBackup.createBackupArchiveToPath(
          p.join(layout.autoBackupsDir, validSnapshotName),
        );

        // Place a pre-restore snapshot with dummy non-SQLite database bytes to
        // prove listLocalSnapshots reads ONLY manifest.json without opening SQLite.
        final manifestOnlyArchive = Archive()
          ..addFile(ArchiveFile('database.sqlite', 5, [1, 2, 3, 4, 5]))
          ..addFile(
            ArchiveFile(
              'manifest.json',
              0,
              utf8.encode(
                BackupManifest(
                  appId: BackupConstants.appId,
                  formatVersion: 1,
                  schemaVersion: 1,
                  appVersion: '1.0.0',
                  createdAtUtc: DateTime.utc(2026, 12, 15, 9, 0, 0),
                  encrypted: false,
                  databaseSha256: 'a' * 64,
                  styleCount: 7,
                  skuCount: 14,
                  movementCount: 28,
                ).toPrettyJson(),
              ),
            ),
          );
        await File(p.join(layout.preRestoreBackupsDir, manifestOnlyName))
            .writeAsBytes(
          ZipEncoder().encode(manifestOnlyArchive)!,
          flush: true,
        );

        // Mutate live DB to have a different item "CURRENT-LIVE-ONLY".
        final existingStyles = await inv.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        await inv.softDeleteStyle(existingStyles.single.style.id);
        await inv.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'CURRENT-LIVE-ONLY',
          color: '米白',
          size: 'S',
          quantity: 3,
        );
      });

      final lanSyncService = LanSyncService(
        db: db,
        deviceId: deviceId,
        deviceName: 'Windows-Test',
        peerStore: SyncPeerStore(
          filePath: layout.syncPeersJsonPath,
          platformIO: platformIO,
        ),
        clock: clock,
        localIpResolver: () async => null,
        discoveryTransport: NoopDiscoveryTransport(),
      );
      addTearDown(lanSyncService.dispose);

      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.windows,
          sessionFuture: Future.value(
            AppSession(
              database: db,
              storageMode: layout.mode,
              deviceId: deviceId,
              clock: clock,
              storageLayout: layout,
              syncPeersJsonPath: layout.syncPeersJsonPath,
              exportPrefsJsonPath: layout.exportPrefsJsonPath,
              exportCacheDir: layout.exportCacheDir,
              platformIO: platformIO,
              lanSyncService: lanSyncService,
              databaseOpener: openTrackedDb,
            ),
          ),
        ),
      );
      await _pumpUntil(
        tester,
        () => find.text('CURRENT-LIVE-ONLY').evaluate().isNotEmpty,
      );

      // Home screen shows live item before restore.
      expect(find.text('CURRENT-LIVE-ONLY'), findsOneWidget);
      expect(find.text('RESTORED-ITEM'), findsNothing);

      // Open Settings -> Backup & Restore.
      await tester.tap(find.byKey(const Key('top_settings_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('windows_settings_backup_tile')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('windows_settings_backup_tile')));
      await _pumpUntil(
        tester,
        () => find
            .byKey(const Key('backup_snapshot_item_$validSnapshotName'))
            .evaluate()
            .isNotEmpty,
      );

      // Both snapshots are listed from manifest.json without opening SQLite.
      expect(
        find.byKey(const Key('backup_snapshot_item_$validSnapshotName')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('backup_snapshot_item_$manifestOnlyName')),
        findsOneWidget,
      );
      expect(find.text('7 款式 · 14 规格 · 28 条库存变动记录'), findsOneWidget);

      // Tap Restore on the valid snapshot -> side-by-side comparison dialog.
      await tester.tap(
        find.byKey(const Key('backup_snapshot_restore_$validSnapshotName')),
      );
      await _pumpUntil(
        tester,
        () => find
            .byKey(const Key('backup_compare_dialog'))
            .evaluate()
            .isNotEmpty,
      );
      expect(find.byKey(const Key('backup_compare_dialog')), findsOneWidget);

      // Overwrite button MUST be disabled before checking the risk checkbox.
      final confirmFinder =
          find.byKey(const Key('backup_restore_confirm_button'));
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNull);

      // Check confirmation box -> button becomes enabled.
      await tester.tap(find.byKey(const Key('backup_restore_confirm_checkbox')));
      await tester.pump();
      expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNotNull);

      // Confirm restore -> atomic swap + hot reload back to inventory home!
      await tester.tap(confirmFinder);
      await _pumpUntil(
        tester,
        () => find.text('RESTORED-ITEM').evaluate().isNotEmpty,
      );

      expect(find.text('RESTORED-ITEM'), findsOneWidget);
      expect(find.text('CURRENT-LIVE-ONLY'), findsNothing);
      expect(find.text('已恢复备份数据'), findsOneWidget);
      expect(find.textContaining('热重载'), findsNothing);

      // External identity files: device.json untouched, sync_peers.json
      // preserves peers while rotating hostSyncEpoch after Windows restore.
      expect(File(layout.deviceJsonPath).readAsStringSync(), deviceJson);
      final updatedSyncPeers = jsonDecode(
        File(layout.syncPeersJsonPath).readAsStringSync(),
      ) as Map<String, dynamic>;
      final rotatedEpoch = updatedSyncPeers['hostSyncEpoch'] as String?;
      expect(rotatedEpoch, isNotNull);
      expect(rotatedEpoch, isNotEmpty);
      expect(rotatedEpoch, isNot(initialHostSyncEpoch));
      final preservedPeers = updatedSyncPeers['peers'] as List<dynamic>;
      expect(preservedPeers, hasLength(1));
      expect(
        (preservedPeers.single as Map<String, dynamic>)['peerDeviceId'],
        'peer-android',
      );
    },
  );

  testWidgets(
    'Android Settings -> Backup & Restore supports share + SAF manual export and shows localized Chinese error on invalid external .jmbak',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final badExternal = p.join(tempRoot.path, 'broken_external.jmbak');
      File(badExternal).writeAsStringSync('corrupt');
      platformIO.onPickFile = (_, _) async => badExternal;

      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.android,
          sessionFuture: Future.value(
            AppSession(
              database: db,
              storageMode: StorageMode.androidPrivate,
              deviceId: deviceId,
              clock: clock,
              storageLayout: layout,
              syncPeersJsonPath: layout.syncPeersJsonPath,
              exportPrefsJsonPath: layout.exportPrefsJsonPath,
              exportCacheDir: layout.exportCacheDir,
              platformIO: platformIO,
              databaseOpener: openTrackedDb,
            ),
          ),
        ),
      );
      await _pumpUntil(
        tester,
        () => find
            .byKey(const Key('mobile_more_menu_button'))
            .evaluate()
            .isNotEmpty,
      );

      // Open More menu -> Settings -> Backup & Restore.
      await tester.tap(find.byKey(const Key('mobile_more_menu_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mobile_menu_settings')));
      await tester.pumpAndSettle();
      expect(find.text('本地 .jmbak 备份与恢复'), findsNothing);
      await tester.tap(find.byKey(const Key('mobile_settings_backup_tile')));
      await _pumpUntil(
        tester,
        () => find.text('暂无本机快照').evaluate().isNotEmpty,
      );

      // Streamlined copy: no manual-section subtitle, concise retention & empty state.
      expect(find.textContaining('生成自包含'), findsNothing);
      expect(find.text('自动保留近 7 份日常快照与 3 份恢复前快照'), findsOneWidget);
      expect(find.text('暂无本机快照'), findsOneWidget);

      // Both primary share button and secondary SAF button exist on Android.
      expect(
        find.byKey(const Key('backup_manual_export_button')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('backup_android_saf_button')), findsOneWidget);

      // Tapping primary manual backup shares a .jmbak file from backupCacheDir.
      await tester.tap(find.byKey(const Key('backup_manual_export_button')));
      await _pumpUntil(tester, () => platformIO.shareFileCalls.isNotEmpty);
      expect(platformIO.shareFileCalls.length, 1);
      expect(
        platformIO.shareFileCalls.single.path.endsWith('.jmbak'),
        isTrue,
      );

      // Picking an invalid external .jmbak displays clear Chinese error message.
      await tester.tap(find.byKey(const Key('backup_restore_external_button')));
      await _pumpUntil(
        tester,
        () => find
            .text('所选文件不是有效的 .jmbak 备份压缩包，请检查文件是否完整。')
            .evaluate()
            .isNotEmpty,
      );
      expect(
        find.text('所选文件不是有效的 .jmbak 备份压缩包，请检查文件是否完整。'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'iOS Settings -> Backup & Restore shares manual .jmbak via OS share sheet',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.iOS,
          sessionFuture: Future.value(
            AppSession(
              database: db,
              storageMode: StorageMode.iosPrivate,
              deviceId: deviceId,
              clock: clock,
              storageLayout: layout,
              syncPeersJsonPath: layout.syncPeersJsonPath,
              exportPrefsJsonPath: layout.exportPrefsJsonPath,
              exportCacheDir: layout.exportCacheDir,
              platformIO: platformIO,
              databaseOpener: openTrackedDb,
            ),
          ),
        ),
      );
      await _pumpUntil(
        tester,
        () => find
            .byKey(const Key('mobile_more_menu_button'))
            .evaluate()
            .isNotEmpty,
      );

      await tester.tap(find.byKey(const Key('mobile_more_menu_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mobile_menu_settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mobile_settings_backup_tile')));
      await _pumpUntil(
        tester,
        () => find.text('暂无本机快照').evaluate().isNotEmpty,
      );

      await tester.tap(find.byKey(const Key('backup_manual_export_button')));
      await _pumpUntil(tester, () => platformIO.shareFileCalls.isNotEmpty);
      expect(platformIO.shareFileCalls.length, 1);
      expect(
        platformIO.shareFileCalls.single.path.endsWith('.jmbak'),
        isTrue,
      );
    },
  );

  testWidgets(
    'backup_compare_dialog stacks comparison cards vertically on narrow viewports (< 520px) with single-line timestamp',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const snapshotName = 'auto_20261216_110000.jmbak';
      await tester.runAsync(() async {
        final helperBackup = BackupRestoreService(
          layout: layout,
          platformIO: platformIO,
          clock: clock,
          getDatabase: () => db,
          openDatabase: openTrackedDb,
          onDatabaseReplaced: (_) async {},
        );
        await helperBackup.createBackupArchiveToPath(
          p.join(layout.autoBackupsDir, snapshotName),
        );
      });

      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.android,
          sessionFuture: Future.value(
            AppSession(
              database: db,
              storageMode: StorageMode.androidPrivate,
              deviceId: deviceId,
              clock: clock,
              storageLayout: layout,
              syncPeersJsonPath: layout.syncPeersJsonPath,
              exportPrefsJsonPath: layout.exportPrefsJsonPath,
              exportCacheDir: layout.exportCacheDir,
              platformIO: platformIO,
              databaseOpener: openTrackedDb,
            ),
          ),
        ),
      );
      await _pumpUntil(
        tester,
        () => find
            .byKey(const Key('mobile_more_menu_button'))
            .evaluate()
            .isNotEmpty,
      );

      await tester.tap(find.byKey(const Key('mobile_more_menu_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mobile_menu_settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mobile_settings_backup_tile')));
      await _pumpUntil(
        tester,
        () => find
            .byKey(const Key('backup_snapshot_restore_$snapshotName'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.pumpAndSettle();

      final restoreButton = find.byKey(
        const Key('backup_snapshot_restore_$snapshotName'),
      );
      await tester.ensureVisible(restoreButton);
      await tester.pumpAndSettle();
      await tester.tap(restoreButton);
      await _pumpUntil(
        tester,
        () => find
            .byKey(const Key('backup_compare_dialog'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      final dialogFinder = find.byKey(const Key('backup_compare_dialog'));
      final currentRect = tester.getRect(
        find.descendant(of: dialogFinder, matching: find.text('当前本机数据')),
      );
      final backupRect = tester.getRect(
        find.descendant(of: dialogFinder, matching: find.text('待恢复备份数据')),
      );

      expect(
        backupRect.top,
        greaterThan(currentRect.bottom),
        reason: 'Cards must stack vertically on viewports narrower than 520px',
      );
      expect(
        (backupRect.left - currentRect.left).abs(),
        lessThan(4.0),
        reason: 'Stacked cards must share the same left edge',
      );

      final localDt = clock.nowUtc().toLocal();
      final expectedTimestamp =
          '${localDt.year.toString().padLeft(4, '0')}-'
          '${localDt.month.toString().padLeft(2, '0')}-'
          '${localDt.day.toString().padLeft(2, '0')} '
          '${localDt.hour.toString().padLeft(2, '0')}:'
          '${localDt.minute.toString().padLeft(2, '0')}:'
          '${localDt.second.toString().padLeft(2, '0')}';
      final timestampFinder = find.descendant(
        of: dialogFinder,
        matching: find.text(expectedTimestamp),
      );
      expect(timestampFinder, findsOneWidget);
      final timestampRect = tester.getRect(timestampFinder);
      expect(
        timestampRect.height,
        lessThanOrEqualTo(24.0),
        reason: 'Timestamp must fit on a single line without wrapping',
      );
    },
  );

  testWidgets(
    'backup_compare_dialog keeps comparison cards side-by-side on wide viewports (>= 520px)',
    (tester) async {
      tester.view.physicalSize = const Size(600, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const snapshotName = 'auto_20261216_110000.jmbak';
      await tester.runAsync(() async {
        final helperBackup = BackupRestoreService(
          layout: layout,
          platformIO: platformIO,
          clock: clock,
          getDatabase: () => db,
          openDatabase: openTrackedDb,
          onDatabaseReplaced: (_) async {},
        );
        await helperBackup.createBackupArchiveToPath(
          p.join(layout.autoBackupsDir, snapshotName),
        );
      });

      final lanSyncService = LanSyncService(
        db: db,
        deviceId: deviceId,
        deviceName: 'Windows-Test',
        peerStore: SyncPeerStore(
          filePath: layout.syncPeersJsonPath,
          platformIO: platformIO,
        ),
        clock: clock,
        localIpResolver: () async => null,
        discoveryTransport: NoopDiscoveryTransport(),
      );
      addTearDown(lanSyncService.dispose);

      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.windows,
          sessionFuture: Future.value(
            AppSession(
              database: db,
              storageMode: layout.mode,
              deviceId: deviceId,
              clock: clock,
              storageLayout: layout,
              syncPeersJsonPath: layout.syncPeersJsonPath,
              exportPrefsJsonPath: layout.exportPrefsJsonPath,
              exportCacheDir: layout.exportCacheDir,
              platformIO: platformIO,
              lanSyncService: lanSyncService,
              databaseOpener: openTrackedDb,
            ),
          ),
        ),
      );
      await _pumpUntil(
        tester,
        () => find
            .byKey(const Key('top_settings_button'))
            .evaluate()
            .isNotEmpty,
      );

      await tester.tap(find.byKey(const Key('top_settings_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('windows_settings_backup_tile')));
      await _pumpUntil(
        tester,
        () => find
            .byKey(const Key('backup_snapshot_restore_$snapshotName'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.pumpAndSettle();

      final restoreButton = find.byKey(
        const Key('backup_snapshot_restore_$snapshotName'),
      );
      await tester.ensureVisible(restoreButton);
      await tester.pumpAndSettle();
      await tester.tap(restoreButton);
      await _pumpUntil(
        tester,
        () => find
            .byKey(const Key('backup_compare_dialog'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      final dialogFinder = find.byKey(const Key('backup_compare_dialog'));
      final currentRect = tester.getRect(
        find.descendant(of: dialogFinder, matching: find.text('当前本机数据')),
      );
      final backupRect = tester.getRect(
        find.descendant(of: dialogFinder, matching: find.text('待恢复备份数据')),
      );

      expect(
        backupRect.left,
        greaterThan(currentRect.right),
        reason: 'Cards must stay side-by-side on viewports >= 520px',
      );
      expect(
        (backupRect.top - currentRect.top).abs(),
        lessThan(4.0),
        reason: 'Side-by-side cards must align horizontally at the top',
      );
    },
  );
}
