import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:jiumi_inventory/core/testing/test_mode_platform_io.dart';
import 'package:jiumi_inventory/core/testing/test_qr_payload_injector.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_discovery_transport.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'support/e2e_artifacts.dart';
import 'support/e2e_harness.dart';

const bool _kForceAllPlatforms = bool.fromEnvironment(
  'AI_E2E_ALL_PLATFORMS',
  defaultValue: false,
);

class _NoopDiscoveryTransport implements LanDiscoveryTransport {
  @override
  bool get isResponderRunning => false;

  @override
  Future<void> startResponder({required LanDiscoveryHostInfo hostInfo}) async {}

  @override
  Future<void> stopResponder() async {}

  @override
  Future<LanDiscoveryAnnouncement?> discoverPeer({
    required String targetDeviceId,
    required Duration timeout,
  }) async => null;
}

class _LoopbackPeer {
  _LoopbackPeer({
    required this.rootDir,
    required this.database,
    required this.inventoryService,
    required this.lanSyncService,
    required this.deviceId,
  });

  final Directory rootDir;
  final AppDatabase database;
  final InventoryService inventoryService;
  final LanSyncService lanSyncService;
  final String deviceId;

  static Future<_LoopbackPeer> create({
    required String deviceId,
    required String deviceName,
  }) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final rootDir = await Directory.systemTemp.createTemp('jiumi_e2e_peer_');
    final dbFile = File(p.join(rootDir.path, 'peer_inventory.sqlite'));
    final db = AppDatabase.forFile(dbFile, deviceId: deviceId);
    await db.listWarehouses();
    final inventory = InventoryService(db: db, deviceId: deviceId);
    final peerStore = SyncPeerStore(
      filePath: p.join(rootDir.path, 'sync_peers.json'),
    );
    final lanSync = LanSyncService(
      db: db,
      deviceId: deviceId,
      deviceName: deviceName,
      peerStore: peerStore,
      hostBindAddress: InternetAddress.loopbackIPv4,
      hostAdvertisedIp: '127.0.0.1',
      hostPreferredPort: 0,
      discoveryTransport: _NoopDiscoveryTransport(),
    );
    return _LoopbackPeer(
      rootDir: rootDir,
      database: db,
      inventoryService: inventory,
      lanSyncService: lanSync,
      deviceId: deviceId,
    );
  }

  Future<void> dispose() async {
    await lanSyncService.dispose();
    await database.close();
    if (await rootDir.exists()) {
      try {
        await rootDir.delete(recursive: true);
      } catch (_) {
        // Best-effort cleanup.
      }
    }
  }
}

void _verifyXlsxWorkbook(
  String xlsxPath, {
  required List<String> expectedItemCodes,
}) {
  final file = File(xlsxPath);
  expect(file.existsSync(), isTrue, reason: 'Expected .xlsx file at $xlsxPath');
  final bytes = file.readAsBytesSync();
  expect(bytes.length, greaterThan(100), reason: '.xlsx file must be non-empty');

  final workbook = Excel.decodeBytes(bytes);
  expect(workbook.tables.keys, containsAll(['仓库 A', '仓库 B']));

  final allCellStrings = <String>{};
  for (final sheet in workbook.tables.values) {
    for (final row in sheet.rows) {
      for (final cell in row) {
        final raw = cell?.value?.toString();
        if (raw != null && raw.isNotEmpty) {
          allCellStrings.add(raw);
        }
      }
    }
  }
  for (final code in expectedItemCodes) {
    expect(
      allCellStrings,
      contains(code),
      reason: 'Expected exported .xlsx to contain item code $code',
    );
  }
}

Future<void> _seedInitialInventory(InventoryService inventory) async {
  await inventory.registerStock(
    warehouseId: WarehouseIds.warehouseA,
    itemCode: 'JM-3001',
    color: '黑色',
    size: 'L',
    quantity: 12,
    note: '广州十三行 A档',
  );
  await inventory.registerStock(
    warehouseId: WarehouseIds.warehouseA,
    itemCode: 'JM-3001',
    color: '白色',
    size: 'M',
    quantity: 6,
  );
  await inventory.registerStock(
    warehouseId: WarehouseIds.warehouseB,
    itemCode: 'JM-3002',
    color: '米色',
    size: 'XL',
    quantity: 8,
    note: '杭州四季青 B档',
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Journey 3: Export, Backup/Restore & Loopback LAN Sync E2E', () {
    testWidgets(
      'Windows desktop: unattended .xlsx export, .jmbak backup/mutate/restore, and loopback 127.0.0.1 LAN Sync',
      (tester) async {
        final previousHttpOverrides = HttpOverrides.current;
        HttpOverrides.global = null;

        late TestModePlatformIO testIO;
        final harness = E2eAppHarness(
          runName: 'journey_3_export_backup_sync',
          targetPlatform: TargetPlatform.windows,
          platformIOBuilder: (rootDir) {
            testIO = TestModePlatformIO(
              defaultOutputDir: p.join(rootDir.path, 'preset_io'),
            );
            return testIO;
          },
        );

        _LoopbackPeer? peer;
        E2eArtifactReport? report;

        try {
          final session = await harness.launch(tester);
          final inventory = InventoryService(
            db: harness.activeDatabase,
            deviceId: session.deviceId,
          );
          await tester.runAsync(() => _seedInitialInventory(inventory));

          // Refresh UI by switching Warehouse B -> Warehouse A.
          await tester.tap(
            find.byKey(const Key('warehouse_tab_${WarehouseIds.warehouseB}')),
          );
          await harness.waitForFinder(tester, find.text('JM-3002'));
          await tester.tap(
            find.byKey(const Key('warehouse_tab_${WarehouseIds.warehouseA}')),
          );
          await harness.waitForFinder(tester, find.text('JM-3001'));

          // 1. Unattended .xlsx Export (All Warehouses) via real ExportService + TestModePlatformIO.
          await tester.tap(find.byKey(const Key('top_export_button')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('export_scope_all_warehouses')),
          );
          await tester.tap(find.byKey(const Key('export_scope_all_warehouses')));
          await tester.pump();
          await harness.captureScreenshot(tester, 'export_dialog');

          await tester.tap(find.byKey(const Key('export_confirm_button')));
          await harness.waitUntilGone(
            tester,
            find.byKey(const Key('export_excel_dialog')),
          );
          await harness.waitUntil(
            tester,
            () => testIO.savedFiles.any((path) => path.endsWith('.xlsx')),
            reason: 'Expected TestModePlatformIO to save a real .xlsx file.',
          );
          final xlsxPath = testIO.savedFiles.lastWhere(
            (path) => path.endsWith('.xlsx'),
          );
          await tester.runAsync(
            () async => _verifyXlsxWorkbook(
              xlsxPath,
              expectedItemCodes: const ['JM-3001', 'JM-3002'],
            ),
          );
          await harness.captureScreenshot(tester, 'export_completed');

          // 2. Unattended .jmbak Backup -> Mutate/Delete -> Restore -> Verify full restoration.
          await tester.tap(find.byKey(const Key('top_settings_button')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('windows_settings_backup_tile')),
          );
          await tester.tap(
            find.byKey(const Key('windows_settings_backup_tile')),
          );
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('backup_manual_export_button')),
          );
          await tester.tap(
            find.byKey(const Key('backup_manual_export_button')),
          );
          await harness.waitUntil(
            tester,
            () => testIO.savedFiles.any((path) => path.endsWith('.jmbak')),
            reason: 'Expected TestModePlatformIO to save a real .jmbak archive.',
          );
          final backupPath = testIO.savedFiles.lastWhere(
            (path) => path.endsWith('.jmbak'),
          );
          expect(
            await tester.runAsync(() => File(backupPath).length()),
            greaterThan(100),
          );
          await harness.captureScreenshot(tester, 'backup_created');

          // Mutate & Soft Delete persisted data while backup exists on disk.
          await tester.runAsync(() async {
            final stylesA = await inventory.listWarehouseInventory(
              warehouseId: WarehouseIds.warehouseA,
            );
            final style3001 = stylesA.firstWhere(
              (s) => s.style.itemCode == 'JM-3001',
            );
            final blackL = style3001.skus.firstWhere(
              (s) => s.sku.color == '黑色' && s.sku.size == 'L',
            );
            final whiteM = style3001.skus.firstWhere(
              (s) => s.sku.color == '白色' && s.sku.size == 'M',
            );
            await inventory.setSkuQuantity(skuId: blackL.sku.id, targetQuantity: 99);
            await inventory.softDeleteSku(whiteM.sku.id);

            final stylesB = await inventory.listWarehouseInventory(
              warehouseId: WarehouseIds.warehouseB,
            );
            for (final style in stylesB) {
              await inventory.softDeleteStyle(style.style.id);
            }
          });

          // Enqueue the .jmbak path and trigger real external backup restore flow.
          testIO.enqueuePickPath(backupPath);
          await tester.tap(
            find.byKey(const Key('backup_restore_external_button')),
          );
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('backup_compare_dialog')),
          );
          await harness.captureScreenshot(tester, 'backup_restore_dialog');

          await tester.tap(
            find.byKey(const Key('backup_restore_confirm_checkbox')),
          );
          await tester.pump();
          await tester.tap(
            find.byKey(const Key('backup_restore_confirm_button')),
          );

          // Wait for atomic restore to hot-reload the home screen.
          await harness.waitUntilGone(
            tester,
            find.byKey(const Key('backup_restore_external_button')),
            timeout: const Duration(seconds: 15),
          );
          await harness.waitForFinder(tester, find.text('JM-3001'));
          await harness.pumpFor(tester, const Duration(milliseconds: 150));

          // Verify Warehouse A & B Styles, SKUs, and On-Hand Quantities are 100% restored on disk.
          final restoredInventory = InventoryService(
            db: harness.activeDatabase,
            deviceId: session.deviceId,
          );
          final restoredA = (await tester.runAsync(
            () => restoredInventory.listWarehouseInventory(
              warehouseId: WarehouseIds.warehouseA,
            ),
          ))!;
          final restoredB = (await tester.runAsync(
            () => restoredInventory.listWarehouseInventory(
              warehouseId: WarehouseIds.warehouseB,
            ),
          ))!;
          expect(restoredA.map((s) => s.style.itemCode), ['JM-3001']);
          final restoredBlackL = restoredA.single.skus.firstWhere(
            (s) => s.sku.color == '黑色' && s.sku.size == 'L',
          );
          final restoredWhiteM = restoredA.single.skus.firstWhere(
            (s) => s.sku.color == '白色' && s.sku.size == 'M',
          );
          expect(restoredBlackL.onHandQuantity, 12);
          expect(restoredWhiteM.onHandQuantity, 6);
          expect(restoredB.map((s) => s.style.itemCode), ['JM-3002']);
          expect(restoredB.single.skus.single.onHandQuantity, 8);
          await harness.captureScreenshot(tester, 'after_backup_restore');

          // 3. Real Loopback 127.0.0.1 LAN Sync + Idempotent Stock Movement Merge.
          peer = (await tester.runAsync(
            () => _LoopbackPeer.create(
              deviceId: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
              deviceName: 'Loopback-Android-Peer',
            ),
          ))!;
          await tester.runAsync(
            () => peer!.inventoryService.registerStock(
              warehouseId: WarehouseIds.warehouseA,
              itemCode: 'JM-PEER-WIN',
              color: '藏青',
              size: 'XL',
              quantity: 7,
              note: '对端同步测试款',
            ),
          );
          final peerHost = (await tester.runAsync(
            () => peer!.lanSyncService.startHost(),
          ))!;

          await tester.tap(find.byKey(const Key('top_lan_sync_button')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('lan_sync_mode_segmented')),
          );
          // Switch to Connect tab on Windows.
          await tester.tap(find.byIcon(Icons.sync_alt_outlined));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('lan_sync_host_field')),
          );

          await tester.enterText(
            find.byKey(const Key('lan_sync_host_field')),
            '127.0.0.1',
          );
          await tester.enterText(
            find.byKey(const Key('lan_sync_port_field')),
            '${peerHost.port}',
          );
          await tester.enterText(
            find.byKey(const Key('lan_sync_pair_code_field')),
            peerHost.pairCode,
          );
          await tester.tap(
            find.byKey(const Key('lan_sync_start_manual_button')),
          );

          // Wait for real loopback HTTP sync to complete and pop back to home screen.
          await harness.waitUntilGone(
            tester,
            find.byKey(const Key('lan_sync_start_manual_button')),
            timeout: const Duration(seconds: 15),
          );
          await harness.waitForFinder(tester, find.text('JM-PEER-WIN'));
          await harness.pumpFor(tester, const Duration(milliseconds: 150));

          // Re-sync via remembered peer one-tap reconnect to verify idempotent Stock Movement merge.
          await tester.tap(find.byKey(const Key('top_lan_sync_button')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('lan_sync_mode_segmented')),
          );
          await tester.tap(find.byIcon(Icons.sync_alt_outlined));
          await harness.waitForFinder(
            tester,
            find.byKey(Key('lan_sync_one_tap_${peer.deviceId}')),
          );
          await tester.tap(
            find.byKey(Key('lan_sync_one_tap_${peer.deviceId}')),
          );
          await harness.waitUntilGone(
            tester,
            find.byKey(Key('lan_sync_one_tap_${peer.deviceId}')),
            timeout: const Duration(seconds: 15),
          );
          await harness.waitForFinder(tester, find.text('JM-PEER-WIN'));
          await harness.pumpFor(tester, const Duration(milliseconds: 150));

          // Verify idempotent quantities on both local DB and peer DB.
          final syncedLocalA = (await tester.runAsync(
            () => restoredInventory.listWarehouseInventory(
              warehouseId: WarehouseIds.warehouseA,
            ),
          ))!;
          final peerStyleOnLocal = syncedLocalA.firstWhere(
            (s) => s.style.itemCode == 'JM-PEER-WIN',
          );
          final localStyle3001 = syncedLocalA.firstWhere(
            (s) => s.style.itemCode == 'JM-3001',
          );
          expect(peerStyleOnLocal.skus.single.onHandQuantity, 7);
          expect(
            localStyle3001.skus
                .firstWhere((s) => s.sku.color == '黑色' && s.sku.size == 'L')
                .onHandQuantity,
            12,
          );

          final syncedPeerA = (await tester.runAsync(
            () => peer!.inventoryService.listWarehouseInventory(
              warehouseId: WarehouseIds.warehouseA,
            ),
          ))!;
          expect(
            syncedPeerA.map((s) => s.style.itemCode),
            containsAll(['JM-3001', 'JM-PEER-WIN']),
          );
          await harness.captureScreenshot(tester, 'after_lan_sync');
        } finally {
          HttpOverrides.global = previousHttpOverrides;
          if (peer != null) {
            await tester.runAsync(() => peer!.dispose());
          }
          report = await harness.finalize(tester);
        }

        expect(report, isNotNull);
        expect(report!.screenshots, hasLength(6));
        final summaryJson =
            jsonDecode(
                  (await tester.runAsync(
                    () => File(report!.errorSummaryJsonPath).readAsString(),
                  ))!,
                )
                as Map<String, Object?>;
        expect(summaryJson['p0Passed'], isTrue);
        expect(summaryJson['totalErrors'], 0);
        expect(summaryJson['overflowCount'], 0);
      },
      skip: !_kForceAllPlatforms && (Platform.isAndroid || Platform.isIOS),
    );

    testWidgets(
      'Mobile (Android/iOS): unattended .xlsx export, .jmbak backup/mutate/restore, and loopback 127.0.0.1 LAN Sync via QR payload injection',
      (tester) async {
        final previousHttpOverrides = HttpOverrides.current;
        HttpOverrides.global = null;

        late TestModePlatformIO testIO;
        final qrInjector = TestQrPayloadInjector();
        final harness = E2eAppHarness(
          runName: 'journey_3_export_backup_sync',
          targetPlatform: resolveMobileE2eTargetPlatform(),
          platformIOBuilder: (rootDir) {
            testIO = TestModePlatformIO(
              defaultOutputDir: p.join(rootDir.path, 'preset_io'),
            );
            return testIO;
          },
          lanSyncQrScannerOverride: qrInjector.scanQr,
        );

        _LoopbackPeer? peer;
        E2eArtifactReport? report;

        try {
          final session = await harness.launch(tester);
          final inventory = InventoryService(
            db: harness.activeDatabase,
            deviceId: session.deviceId,
          );
          await tester.runAsync(() => _seedInitialInventory(inventory));

          // Switch Warehouse B -> Warehouse A to refresh mobile UI.
          await tester.tap(find.byKey(const Key('mobile_warehouse_switcher')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('warehouse_sheet_item_${WarehouseIds.warehouseB}')),
          );
          await harness.pumpFor(tester, const Duration(milliseconds: 350));
          await tester.tap(
            find.byKey(const Key('warehouse_sheet_item_${WarehouseIds.warehouseB}')),
          );
          await harness.waitForFinder(tester, find.text('JM-3002'));
          await tester.tap(find.byKey(const Key('mobile_warehouse_switcher')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('warehouse_sheet_item_${WarehouseIds.warehouseA}')),
          );
          await harness.pumpFor(tester, const Duration(milliseconds: 350));
          await tester.tap(
            find.byKey(const Key('warehouse_sheet_item_${WarehouseIds.warehouseA}')),
          );
          await harness.waitForFinder(tester, find.text('JM-3001'));

          // 1. Unattended .xlsx Export (All Warehouses) via Android cache + TestModePlatformIO.shareFile.
          await tester.tap(find.byKey(const Key('mobile_more_menu_button')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('mobile_menu_export')),
          );
          await harness.pumpFor(tester, const Duration(milliseconds: 250));
          await tester.tap(find.byKey(const Key('mobile_menu_export')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('export_scope_all_warehouses')),
          );
          await tester.tap(find.byKey(const Key('export_scope_all_warehouses')));
          await tester.pump();
          await harness.captureScreenshot(tester, 'export_dialog');

          await tester.tap(find.byKey(const Key('export_confirm_button')));
          await harness.waitUntilGone(
            tester,
            find.byKey(const Key('export_excel_dialog')),
          );
          await harness.waitUntil(
            tester,
            () => testIO.sharedFiles.any((r) => r.path.endsWith('.xlsx')),
            reason: 'Expected Android export to write and share a real .xlsx file.',
          );
          final xlsxPath = testIO.sharedFiles
              .lastWhere((r) => r.path.endsWith('.xlsx'))
              .path;
          await tester.runAsync(
            () async => _verifyXlsxWorkbook(
              xlsxPath,
              expectedItemCodes: const ['JM-3001', 'JM-3002'],
            ),
          );
          await harness.captureScreenshot(tester, 'export_completed');

          // 2. Unattended .jmbak Backup -> Mutate/Delete -> Restore -> Verify full restoration.
          await tester.tap(find.byKey(const Key('mobile_more_menu_button')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('mobile_menu_settings')),
          );
          await harness.pumpFor(tester, const Duration(milliseconds: 250));
          await tester.tap(find.byKey(const Key('mobile_menu_settings')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('mobile_settings_backup_tile')),
          );
          await tester.ensureVisible(
            find.byKey(const Key('mobile_settings_backup_tile')),
          );
          await tester.pump();
          await tester.tap(find.byKey(const Key('mobile_settings_backup_tile')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('backup_manual_export_button')),
          );

          await tester.tap(
            find.byKey(const Key('backup_manual_export_button')),
          );
          await harness.waitUntil(
            tester,
            () => testIO.sharedFiles.any((r) => r.path.endsWith('.jmbak')),
            reason: 'Expected Android backup to create and share a real .jmbak archive.',
          );
          final backupPath = testIO.sharedFiles
              .lastWhere((r) => r.path.endsWith('.jmbak'))
              .path;
          expect(
            await tester.runAsync(() => File(backupPath).length()),
            greaterThan(100),
          );
          await harness.captureScreenshot(tester, 'backup_created');

          // Mutate & Soft Delete persisted data on disk.
          await tester.runAsync(() async {
            final stylesA = await inventory.listWarehouseInventory(
              warehouseId: WarehouseIds.warehouseA,
            );
            final style3001 = stylesA.firstWhere(
              (s) => s.style.itemCode == 'JM-3001',
            );
            final blackL = style3001.skus.firstWhere(
              (s) => s.sku.color == '黑色' && s.sku.size == 'L',
            );
            final whiteM = style3001.skus.firstWhere(
              (s) => s.sku.color == '白色' && s.sku.size == 'M',
            );
            await inventory.setSkuQuantity(skuId: blackL.sku.id, targetQuantity: 42);
            await inventory.softDeleteSku(whiteM.sku.id);

            final stylesB = await inventory.listWarehouseInventory(
              warehouseId: WarehouseIds.warehouseB,
            );
            for (final style in stylesB) {
              await inventory.softDeleteStyle(style.style.id);
            }
          });

          // Pick the .jmbak via TestModePlatformIO and confirm restore.
          testIO.enqueuePickPath(backupPath);
          await tester.ensureVisible(
            find.byKey(const Key('backup_restore_external_button')),
          );
          await tester.pump();
          await tester.tap(
            find.byKey(const Key('backup_restore_external_button')),
          );
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('backup_compare_dialog')),
          );
          await harness.captureScreenshot(tester, 'backup_restore_dialog');

          await tester.tap(
            find.byKey(const Key('backup_restore_confirm_checkbox')),
          );
          await tester.pump();
          await tester.tap(
            find.byKey(const Key('backup_restore_confirm_button')),
          );

          await harness.waitUntilGone(
            tester,
            find.byKey(const Key('backup_restore_external_button')),
            timeout: const Duration(seconds: 15),
          );
          await harness.waitForFinder(tester, find.text('JM-3001'));
          await harness.pumpFor(tester, const Duration(milliseconds: 150));

          final restoredInventory = InventoryService(
            db: harness.activeDatabase,
            deviceId: session.deviceId,
          );
          final restoredA = (await tester.runAsync(
            () => restoredInventory.listWarehouseInventory(
              warehouseId: WarehouseIds.warehouseA,
            ),
          ))!;
          final restoredB = (await tester.runAsync(
            () => restoredInventory.listWarehouseInventory(
              warehouseId: WarehouseIds.warehouseB,
            ),
          ))!;
          expect(restoredA.map((s) => s.style.itemCode), ['JM-3001']);
          expect(
            restoredA.single.skus
                .firstWhere((s) => s.sku.color == '黑色' && s.sku.size == 'L')
                .onHandQuantity,
            12,
          );
          expect(
            restoredA.single.skus
                .firstWhere((s) => s.sku.color == '白色' && s.sku.size == 'M')
                .onHandQuantity,
            6,
          );
          expect(restoredB.map((s) => s.style.itemCode), ['JM-3002']);
          expect(restoredB.single.skus.single.onHandQuantity, 8);
          await harness.captureScreenshot(tester, 'after_backup_restore');

          // 3. Real Loopback 127.0.0.1 LAN Sync via QR Payload Injection + Idempotent Merge.
          peer = (await tester.runAsync(
            () => _LoopbackPeer.create(
              deviceId: 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
              deviceName: 'Loopback-Windows-Host',
            ),
          ))!;
          await tester.runAsync(
            () => peer!.inventoryService.registerStock(
              warehouseId: WarehouseIds.warehouseA,
              itemCode: 'JM-PEER-QR',
              color: '军绿',
              size: 'M',
              quantity: 9,
              note: '扫码配对同步款',
            ),
          );
          final peerHost = (await tester.runAsync(
            () => peer!.lanSyncService.startHost(),
          ))!;
          final qrPayloadJson = peerHost.qrPayload.toJsonString();
          qrInjector.enqueue(qrPayloadJson);

          await tester.tap(find.byKey(const Key('mobile_lan_sync_button')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('lan_sync_scan_qr_button')),
          );
          await harness.captureScreenshot(tester, 'lan_sync_connect');

          await tester.tap(find.byKey(const Key('lan_sync_scan_qr_button')));
          await harness.waitUntilGone(
            tester,
            find.byKey(const Key('lan_sync_scan_qr_button')),
            timeout: const Duration(seconds: 15),
          );
          await harness.waitForFinder(tester, find.text('JM-PEER-QR'));
          await harness.pumpFor(tester, const Duration(milliseconds: 150));
          expect(qrInjector.consumedPayloads, [qrPayloadJson]);

          // Second sync via LAN Sync Management remembered peer one-tap reconnect -> verify idempotent Stock Movement merge.
          await tester.tap(find.byKey(const Key('mobile_more_menu_button')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('mobile_menu_lan_sync_management')),
          );
          await harness.pumpFor(tester, const Duration(milliseconds: 250));
          await tester.tap(
            find.byKey(const Key('mobile_menu_lan_sync_management')),
          );
          await harness.waitForFinder(
            tester,
            find.byKey(Key('lan_sync_one_tap_${peer.deviceId}')),
          );
          await tester.tap(
            find.byKey(Key('lan_sync_one_tap_${peer.deviceId}')),
          );
          await harness.waitUntilGone(
            tester,
            find.byKey(Key('lan_sync_one_tap_${peer.deviceId}')),
            timeout: const Duration(seconds: 15),
          );
          await harness.waitForFinder(tester, find.text('JM-PEER-QR'));
          await harness.pumpFor(tester, const Duration(milliseconds: 150));

          final syncedLocalA = (await tester.runAsync(
            () => restoredInventory.listWarehouseInventory(
              warehouseId: WarehouseIds.warehouseA,
            ),
          ))!;
          expect(
            syncedLocalA
                .firstWhere((s) => s.style.itemCode == 'JM-PEER-QR')
                .skus
                .single
                .onHandQuantity,
            9,
          );
          expect(
            syncedLocalA
                .firstWhere((s) => s.style.itemCode == 'JM-3001')
                .skus
                .firstWhere((s) => s.sku.color == '黑色' && s.sku.size == 'L')
                .onHandQuantity,
            12,
          );

          final syncedPeerA = (await tester.runAsync(
            () => peer!.inventoryService.listWarehouseInventory(
              warehouseId: WarehouseIds.warehouseA,
            ),
          ))!;
          expect(
            syncedPeerA.map((s) => s.style.itemCode),
            containsAll(['JM-3001', 'JM-PEER-QR']),
          );
          await harness.captureScreenshot(tester, 'after_lan_sync');
        } finally {
          HttpOverrides.global = previousHttpOverrides;
          if (peer != null) {
            await tester.runAsync(() => peer!.dispose());
          }
          report = await harness.finalize(tester);
        }

        expect(report, isNotNull);
        expect(report!.screenshots, hasLength(7));
        final summaryJson =
            jsonDecode(
                  (await tester.runAsync(
                    () => File(report!.errorSummaryJsonPath).readAsString(),
                  ))!,
                )
                as Map<String, Object?>;
        expect(summaryJson['p0Passed'], isTrue);
        expect(summaryJson['totalErrors'], 0);
        expect(summaryJson['overflowCount'], 0);
      },
      skip: !_kForceAllPlatforms && Platform.isWindows,
    );
  });
}
