import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_merge_engine.dart';

import '../../support/fake_clock.dart';
import '../../support/test_database.dart';

Future<void> _syncPair(
  LanSyncMergeEngine engineA,
  LanSyncMergeEngine engineB,
) async {
  final snapA = await engineA.exportSnapshot();
  await engineB.mergeIncoming(snapA);
  final snapB = await engineB.exportSnapshot();
  await engineA.mergeIncoming(snapB);
}

void main() {
  late AppDatabase dbA;
  late AppDatabase dbB;
  late FakeClock clockA;
  late FakeClock clockB;
  late InventoryService serviceA;
  late InventoryService serviceB;
  late LanSyncMergeEngine engineA;
  late LanSyncMergeEngine engineB;

  setUp(() async {
    clockA = FakeClock(DateTime.utc(2026, 6, 1, 10, 0, 0));
    clockB = FakeClock(DateTime.utc(2026, 6, 1, 10, 0, 0));
    dbA = createInMemoryTestDatabase(deviceId: 'device-a', clock: clockA);
    dbB = createInMemoryTestDatabase(deviceId: 'device-b', clock: clockB);
    await dbA.listWarehouses();
    await dbB.listWarehouses();
    serviceA = InventoryService(db: dbA, deviceId: 'device-a', clock: clockA);
    serviceB = InventoryService(db: dbB, deviceId: 'device-b', clock: clockB);
    engineA = LanSyncMergeEngine(db: dbA, deviceId: 'device-a', clock: clockA);
    engineB = LanSyncMergeEngine(db: dbB, deviceId: 'device-b', clock: clockB);
  });

  tearDown(() async {
    await dbA.close();
    await dbB.close();
  });

  test('concurrent offline edits to the same SKU sum net deltas accurately',
      () async {
    final created = await serviceA.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: '6112',
      color: '黑色',
      size: 'M',
      quantity: 10,
    );

    // Sync initial state so both devices know the same SKU UUID.
    await _syncPair(engineA, engineB);

    // Offline edits on both devices.
    clockA.advance(const Duration(minutes: 1));
    await serviceA.stepSkuQuantity(skuId: created.skuId, step: 4); // +4 -> 14

    clockB.advance(const Duration(minutes: 2));
    await serviceB.stepSkuQuantity(skuId: created.skuId, step: -3); // -3 -> 7

    await _syncPair(engineA, engineB);

    final stylesA = await serviceA.listWarehouseInventory(
      warehouseId: WarehouseIds.warehouseA,
    );
    final stylesB = await serviceB.listWarehouseInventory(
      warehouseId: WarehouseIds.warehouseA,
    );

    expect(stylesA.single.skus.single.onHandQuantity, 11); // 10 + 4 - 3
    expect(stylesB.single.skus.single.onHandQuantity, 11);

    // Repeating sync is completely idempotent.
    final repeatResult = await engineA.mergeIncoming(
      await engineB.exportSnapshot(),
    );
    expect(repeatResult.receivedCount, 0);
  });

  test(
      'offline duplicate normalized style and SKU keys resolve deterministically without losing quantity and stay idempotent',
      () async {
    // Device A creates 6112 / 黑色 / M (+5) and 6112 / 白色 / S (+2) at T+0.
    await serviceA.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: '6112',
      color: '黑色',
      size: 'M',
      quantity: 5,
    );
    await serviceA.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: '6112',
      color: '白色',
      size: 'S',
      quantity: 2,
    );

    // Device B independently creates 6112 (different spacing/case) / 黑色 / m (+3)
    // and a distinct SKU 6112 / 灰色 / L (+7) at T+1m.
    clockB.advance(const Duration(minutes: 1));
    await serviceB.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: ' 6112 ',
      color: ' 黑色 ',
      size: 'm',
      quantity: 3,
    );
    await serviceB.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: '6112',
      color: '灰色',
      size: 'L',
      quantity: 7,
    );

    // Sync 3 times in alternating directions.
    await _syncPair(engineA, engineB);
    await _syncPair(engineB, engineA);
    await _syncPair(engineA, engineB);

    final stylesA = await serviceA.listWarehouseInventory(
      warehouseId: WarehouseIds.warehouseA,
    );
    final stylesB = await serviceB.listWarehouseInventory(
      warehouseId: WarehouseIds.warehouseA,
    );

    expect(stylesA, hasLength(1));
    expect(stylesB, hasLength(1));
    expect(stylesA.single.style.id, stylesB.single.style.id);

    final qtyMapA = {
      for (final s in stylesA.single.skus)
        '${s.sku.colorNorm}/${s.sku.sizeNorm}': s.onHandQuantity,
    };
    final qtyMapB = {
      for (final s in stylesB.single.skus)
        '${s.sku.colorNorm}/${s.sku.sizeNorm}': s.onHandQuantity,
    };

    expect(qtyMapA, {'黑色/M': 8, '白色/S': 2, '灰色/L': 7});
    expect(qtyMapB, {'黑色/M': 8, '白色/S': 2, '灰色/L': 7});
  });

  test('soft delete and re-registration restore propagate cleanly across peers',
      () async {
    final created = await serviceA.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: '8001',
      color: '米白',
      size: 'L',
      quantity: 6,
    );
    await _syncPair(engineA, engineB);

    // Soft-delete on Device B at T+1m.
    clockB.advance(const Duration(minutes: 1));
    await serviceB.softDeleteSku(created.skuId);

    await _syncPair(engineA, engineB);

    final afterDeleteA = await serviceA.listWarehouseInventory(
      warehouseId: WarehouseIds.warehouseA,
    );
    expect(afterDeleteA.single.skus, isEmpty);

    // Re-register on Device A at T+2m to restore with +4.
    clockA.advance(const Duration(minutes: 2));
    await serviceA.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: '8001',
      color: '米白',
      size: 'L',
      quantity: 4,
    );

    await _syncPair(engineA, engineB);

    final afterRestoreB = await serviceB.listWarehouseInventory(
      warehouseId: WarehouseIds.warehouseA,
    );
    expect(afterRestoreB.single.skus, hasLength(1));
    expect(afterRestoreB.single.skus.single.onHandQuantity, 4);
  });

  test(
      'warehouse rename and default switch merge by LWW while keeping single default constraint',
      () async {
    clockA.advance(const Duration(minutes: 1));
    await serviceA.renameWarehouse(
      warehouseId: WarehouseIds.warehouseA,
      name: '自营主仓',
    );

    clockB.advance(const Duration(minutes: 2));
    await serviceB.renameWarehouse(
      warehouseId: WarehouseIds.warehouseA,
      name: '档口总仓',
    );
    await serviceB.setDefaultWarehouse(WarehouseIds.warehouseB);

    await _syncPair(engineA, engineB);

    final whA = await serviceA.listWarehouses();
    final whB = await serviceB.listWarehouses();

    expect(whA.firstWhere((w) => w.id == WarehouseIds.warehouseA).name, '档口总仓');
    expect(whB.firstWhere((w) => w.id == WarehouseIds.warehouseA).name, '档口总仓');

    expect(whA.where((w) => w.isDefault == 1).single.id, WarehouseIds.warehouseB);
    expect(whB.where((w) => w.isDefault == 1).single.id, WarehouseIds.warehouseB);
  });

  test(
      're-merging a stale snapshot containing a parked local loser SKU does not corrupt stock quantity',
      () async {
    await serviceA.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: '6112',
      color: '黑色',
      size: 'M',
      quantity: 5,
    );
    clockB.advance(const Duration(minutes: 1));
    await serviceB.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: '6112',
      color: '黑色',
      size: 'M',
      quantity: 3,
    );

    // Capture B's pre-merge snapshot (containing the loser SKU and its +3 movement).
    final staleSnapshotFromB = await engineB.exportSnapshot();

    // Sync A and B so B parks its local loser SKU and migrates +3 onto A's winner SKU.
    await _syncPair(engineA, engineB);

    // Now simulate a stale peer re-sending B's old loser SKU snapshot to B.
    await engineB.mergeIncoming(staleSnapshotFromB);

    final stylesB = await serviceB.listWarehouseInventory(
      warehouseId: WarehouseIds.warehouseA,
    );
    expect(stylesB.single.skus.single.onHandQuantity, 8);
  });

  test(
    'warehouse soft delete propagates via LWW and resolves single-default strictly among active warehouses',
    () async {
      // Seed stock in Warehouse A on A and sync to B so both share Style/SKU/Movement.
      await serviceA.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: 'WH-DEL-1',
        color: '黑色',
        size: 'M',
        quantity: 6,
      );
      await _syncPair(engineA, engineB);

      final movementsBeforeB = await dbB.select(dbB.stockMovements).get();
      expect(movementsBeforeB, hasLength(1));

      // Device A soft-deletes Default Warehouse A (promotes Warehouse B to default).
      clockA.advance(const Duration(minutes: 2));
      await serviceA.softDeleteWarehouse(WarehouseIds.warehouseA);

      // Sync A <-> B.
      await _syncPair(engineA, engineB);

      // Both A and B have only Warehouse B active and as Default Warehouse.
      final activeA = await serviceA.listWarehouses();
      final activeB = await serviceB.listWarehouses();
      expect(activeA.map((w) => w.id).toList(), [WarehouseIds.warehouseB]);
      expect(activeB.map((w) => w.id).toList(), [WarehouseIds.warehouseB]);

      final defaultA = await serviceA.getDefaultWarehouse();
      final defaultB = await serviceB.getDefaultWarehouse();
      expect(defaultA.id, WarehouseIds.warehouseB);
      expect(defaultB.id, WarehouseIds.warehouseB);

      // Deleted Warehouse A on B has deletedAt set and isDefault == 0.
      final rawWhAB = await (dbB.select(dbB.warehouses)
            ..where((t) => t.id.equals(WarehouseIds.warehouseA)))
          .getSingle();
      expect(rawWhAB.deletedAt, isNotNull);
      expect(rawWhAB.isDefault, 0);

      // Cascaded Styles/SKUs are hidden on B while Stock Movements remain intact.
      final stylesAB = await serviceB.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );
      expect(stylesAB, isEmpty);
      final movementsAfterB = await dbB.select(dbB.stockMovements).get();
      expect(movementsAfterB.length, movementsBeforeB.length);
    },
  );

  test(
    'concurrent cross-device soft delete of all warehouses deterministically revives one active default warehouse',
    () async {
      // Device B deletes default Warehouse A (promoting B at t+2m);
      // Device A concurrently deletes Warehouse B at t+3m (leaving A untouched at t0).
      // LWW marks both A (t+2m > t0) and B (t+3m > t+2m) deleted unless merge revives one.
      clockB.advance(const Duration(minutes: 2));
      await serviceB.softDeleteWarehouse(WarehouseIds.warehouseA);

      clockA.advance(const Duration(minutes: 3));
      await serviceA.softDeleteWarehouse(WarehouseIds.warehouseB);

      // Bidirectional sync must preserve >= 1 active warehouse and single default.
      await _syncPair(engineA, engineB);

      final activeA = await serviceA.listWarehouses();
      final activeB = await serviceB.listWarehouses();
      expect(activeA.map((w) => w.id).toList(), [WarehouseIds.warehouseA]);
      expect(activeB.map((w) => w.id).toList(), [WarehouseIds.warehouseA]);

      final defaultA = await serviceA.getDefaultWarehouse();
      final defaultB = await serviceB.getDefaultWarehouse();
      expect(defaultA.id, WarehouseIds.warehouseA);
      expect(defaultB.id, WarehouseIds.warehouseA);
      expect(defaultA.deletedAt, isNull);
      expect(defaultB.deletedAt, isNull);

      // A follow-up sync remains converged and does not re-delete the revived warehouse.
      await _syncPair(engineA, engineB);
      expect(
        (await serviceA.listWarehouses()).map((w) => w.id).toList(),
        [WarehouseIds.warehouseA],
      );
      expect(
        (await serviceB.listWarehouses()).map((w) => w.id).toList(),
        [WarehouseIds.warehouseA],
      );
    },
  );
}
