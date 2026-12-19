import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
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

  test(
    'reordering styles on either device propagates custom sortOrder bidirectionally via LWW',
    () async {
      // Seed 3 styles on Device A (newest registered appears first): C, B, A.
      await serviceA.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: 'S-A',
        color: '黑色',
        size: 'M',
        quantity: 5,
      );
      clockA.advance(const Duration(seconds: 10));
      await serviceA.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: 'S-B',
        color: '黑色',
        size: 'M',
        quantity: 5,
      );
      clockA.advance(const Duration(seconds: 10));
      await serviceA.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: 'S-C',
        color: '黑色',
        size: 'M',
        quantity: 5,
      );

      // Sync initial order to Device B.
      await _syncPair(engineA, engineB);
      expect(
        (await serviceA.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        ))
            .map((d) => d.style.itemCode)
            .toList(),
        ['S-C', 'S-B', 'S-A'],
      );
      expect(
        (await serviceB.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        ))
            .map((d) => d.style.itemCode)
            .toList(),
        ['S-C', 'S-B', 'S-A'],
      );

      // Device A drags S-A (index 2) to the top (index 0) -> [S-A, S-C, S-B].
      clockA.advance(const Duration(minutes: 1));
      await serviceA.reorderStyles(
        warehouseId: WarehouseIds.warehouseA,
        oldIndex: 2,
        newIndex: 0,
      );
      await _syncPair(engineA, engineB);

      expect(
        (await serviceA.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        ))
            .map((d) => d.style.itemCode)
            .toList(),
        ['S-A', 'S-C', 'S-B'],
      );
      expect(
        (await serviceB.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        ))
            .map((d) => d.style.itemCode)
            .toList(),
        ['S-A', 'S-C', 'S-B'],
      );

      // Device B drags S-B (index 2) between S-A and S-C (index 1) -> [S-A, S-B, S-C].
      clockB.advance(const Duration(minutes: 2));
      await serviceB.reorderStyles(
        warehouseId: WarehouseIds.warehouseA,
        oldIndex: 2,
        newIndex: 1,
      );
      await _syncPair(engineB, engineA);

      expect(
        (await serviceA.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        ))
            .map((d) => d.style.itemCode)
            .toList(),
        ['S-A', 'S-B', 'S-C'],
      );
      expect(
        (await serviceB.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        ))
            .map((d) => d.style.itemCode)
            .toList(),
        ['S-A', 'S-B', 'S-C'],
      );

      // Repeating sync is idempotent.
      final repeat = await engineA.mergeIncoming(
        await engineB.exportSnapshot(),
      );
      expect(repeat.receivedCount, 0);
    },
  );

  test(
    'conflict isolation: moving one style on Device A while editing another style note on Device B preserves both changes',
    () async {
      // Seed 3 styles on Device A -> [S-C, S-B, S-A], sync to Device B.
      final styleA = await serviceA.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: 'S-A',
        color: '黑色',
        size: 'M',
        quantity: 5,
      );
      clockA.advance(const Duration(seconds: 10));
      final styleB = await serviceA.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: 'S-B',
        color: '黑色',
        size: 'M',
        quantity: 5,
        note: '旧备注',
      );
      clockA.advance(const Duration(seconds: 10));
      await serviceA.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: 'S-C',
        color: '黑色',
        size: 'M',
        quantity: 5,
      );
      await _syncPair(engineA, engineB);

      // Device B edits S-B's note at T+1m.
      clockB.advance(const Duration(minutes: 1));
      await serviceB.updateStyle(
        styleId: styleB.styleId,
        note: 'B端更新备注',
      );

      // Device A later drags S-A (index 2) to the top (index 0) at T+2m.
      // Because midpoint reorder only updates S-A's row, S-B's updatedAt on A
      // stays untouched and must NOT clobber B's note edit even though A's
      // reorder happened later!
      clockA.advance(const Duration(minutes: 2));
      await serviceA.reorderStyles(
        warehouseId: WarehouseIds.warehouseA,
        oldIndex: 2,
        newIndex: 0,
      );

      await _syncPair(engineA, engineB);

      final invA = await serviceA.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );
      final invB = await serviceB.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );

      expect(invA.map((d) => d.style.itemCode).toList(), ['S-A', 'S-C', 'S-B']);
      expect(invB.map((d) => d.style.itemCode).toList(), ['S-A', 'S-C', 'S-B']);

      expect(
        invA.firstWhere((d) => d.style.id == styleB.styleId).style.note,
        'B端更新备注',
      );
      expect(
        invB.firstWhere((d) => d.style.id == styleB.styleId).style.note,
        'B端更新备注',
      );
      expect(invA.first.style.id, styleA.styleId);
      expect(invB.first.style.id, styleA.styleId);
    },
  );

  test(
    'concurrent offline style creations sharing the same sortOrder converge to deterministic order (sortOrder ASC -> createdAt DESC -> natural itemCodeNorm)',
    () async {
      // Both devices start with an empty Warehouse A, so each device's first
      // registered style gets sortOrder = 0, and second gets sortOrder = -1000.
      // 1) Same sortOrder (0), different createdAt: B-NEW (T+10s) beats A-OLD (T+0).
      await serviceA.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: 'A-OLD',
        color: '黑色',
        size: 'M',
        quantity: 2,
      );
      clockB.advance(const Duration(seconds: 10));
      await serviceB.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: 'B-NEW',
        color: '黑色',
        size: 'M',
        quantity: 2,
      );

      // 2) Same sortOrder (-1000) AND identical createdAt (T+30s):
      // natural itemCodeNorm order puts 'ITEM-2' before 'ITEM-10'.
      clockA.advance(const Duration(seconds: 30));
      clockB.advance(const Duration(seconds: 20)); // B is now also at T+30s.
      await serviceA.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: 'ITEM-10',
        color: '白色',
        size: 'L',
        quantity: 1,
      );
      await serviceB.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: 'ITEM-2',
        color: '白色',
        size: 'L',
        quantity: 1,
      );

      await _syncPair(engineA, engineB);

      final invA = await serviceA.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );
      final invB = await serviceB.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );

      // Expected deterministic order:
      // sortOrder -1000 (same createdAt -> natural itemCodeNorm): ITEM-2, ITEM-10
      // sortOrder 0 (createdAt DESC): B-NEW, A-OLD
      const expected = ['ITEM-2', 'ITEM-10', 'B-NEW', 'A-OLD'];
      expect(invA.map((d) => d.style.itemCode).toList(), expected);
      expect(invB.map((d) => d.style.itemCode).toList(), expected);
    },
  );

  test(
    'offline duplicate canonical style key preserves metaWinner sortOrder on both devices',
    () async {
      // Device A creates 6112 (sortOrder = 0) at T+0.
      await serviceA.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: '6112',
        color: '黑色',
        size: 'M',
        quantity: 4,
      );

      // Device B independently creates 7000 (sortOrder = 0) then 6112 (sortOrder = -1000) at T+1m.
      // Because B's 6112 has newer updatedAt, metaWinner is B's 6112 (sortOrder = -1000),
      // so merged 6112 must appear before 7000 on both devices.
      clockB.advance(const Duration(seconds: 30));
      await serviceB.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: '7000',
        color: '黑色',
        size: 'M',
        quantity: 4,
      );
      clockB.advance(const Duration(seconds: 30));
      await serviceB.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: ' 6112 ',
        color: '黑色',
        size: 'M',
        quantity: 3,
      );

      await _syncPair(engineA, engineB);

      final invA = await serviceA.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );
      final invB = await serviceB.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );

      expect(invA.map((d) => d.style.itemCode).toList(), ['6112', '7000']);
      expect(invB.map((d) => d.style.itemCode).toList(), ['6112', '7000']);
      expect(invA.first.style.sortOrder, -1000);
      expect(invB.first.style.sortOrder, -1000);
    },
  );

  test(
    'SyncStyleDto serializes sortOrder and defaults defensively to 0 when absent in JSON',
    () {
      const dto = SyncStyleDto(
        id: 'style-1',
        warehouseId: WarehouseIds.warehouseA,
        itemCode: '6112',
        itemCodeNorm: '6112',
        note: '备注',
        sortOrder: -2500,
        createdAt: 1000,
        updatedAt: 2000,
        updatedByDeviceId: 'device-a',
        deletedAt: null,
      );

      final json = dto.toJson();
      expect(json['sortOrder'], -2500);

      final roundTripped = SyncStyleDto.fromJson(json);
      expect(roundTripped.sortOrder, -2500);

      final jsonWithoutSortOrder = Map<String, dynamic>.from(json)
        ..remove('sortOrder');
      final parsedDefault = SyncStyleDto.fromJson(jsonWithoutSortOrder);
      expect(parsedDefault.sortOrder, 0);
    },
  );
}
