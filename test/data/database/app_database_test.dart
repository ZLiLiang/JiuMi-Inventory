import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../../support/fake_clock.dart';
import '../../support/test_database.dart';

void main() {
  group('AppDatabase schema, seeding, PRAGMAs, constraints, and triggers', () {
    late FakeClock clock;
    late AppDatabase db;

    setUp(() {
      clock = FakeClock(DateTime.utc(2026, 12, 15, 12, 0, 0));
      db = createInMemoryTestDatabase(clock: clock);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'first launch seeds Warehouse A (default) and Warehouse B with deterministic UUIDs',
      () async {
        final warehouses = await db.listWarehouses();

        expect(warehouses, hasLength(2));
        expect(warehouses[0].id, WarehouseIds.warehouseA);
        expect(warehouses[0].name, '仓库 A');
        expect(warehouses[0].sortOrder, 0);
        expect(warehouses[0].isDefault, 1);
        expect(warehouses[0].createdAt, clock.nowUtcEpochMs());
        expect(warehouses[0].updatedByDeviceId, kTestDeviceId);

        expect(warehouses[1].id, WarehouseIds.warehouseB);
        expect(warehouses[1].name, '仓库 B');
        expect(warehouses[1].sortOrder, 1);
        expect(warehouses[1].isDefault, 0);
      },
    );

    test(
      'enables PRAGMA foreign_keys = ON and WAL journal_mode on file-backed database',
      () async {
        final temp = await createTempFileTestDatabase(clock: clock);
        addTearDown(temp.dispose);

        // Trigger lazy database open.
        await temp.db.listWarehouses();

        final fkRow =
            await temp.db.customSelect('PRAGMA foreign_keys;').getSingle();
        expect(fkRow.data.values.first, 1);

        final walRow =
            await temp.db.customSelect('PRAGMA journal_mode;').getSingle();
        expect(walRow.data.values.first.toString().toLowerCase(), 'wal');
      },
    );

    test(
      'warehouses partial unique index prevents having two default warehouses simultaneously',
      () async {
        await db.listWarehouses();

        await expectLater(
          db.customStatement(
            'UPDATE warehouses SET is_default = 1 WHERE id = ?',
            [WarehouseIds.warehouseB],
          ),
          throwsA(isA<SqliteException>()),
        );
      },
    );

    test(
      'styles enforces warehouse_id foreign key and UNIQUE(warehouse_id, item_code_norm) while allowing same item_code in separate warehouses',
      () async {
        final now = clock.nowUtcEpochMs();

        // Unknown warehouse_id must fail foreign key check.
        await expectLater(
          db.into(db.styles).insert(
                StylesCompanion.insert(
                  id: '01900000-0000-7000-8000-000000000101',
                  warehouseId: '01900000-0000-7000-8000-999999999999',
                  itemCode: '6112',
                  itemCodeNorm: '6112',
                  createdAt: now,
                  updatedAt: now,
                  updatedByDeviceId: kTestDeviceId,
                ),
              ),
          throwsA(isA<SqliteException>()),
        );

        // Insert same item_code in Warehouse A and Warehouse B — both must succeed.
        await db.into(db.styles).insert(
              StylesCompanion.insert(
                id: '01900000-0000-7000-8000-000000000102',
                warehouseId: WarehouseIds.warehouseA,
                itemCode: '6112',
                itemCodeNorm: '6112',
                note: const Value('十三行档口'),
                createdAt: now,
                updatedAt: now,
                updatedByDeviceId: kTestDeviceId,
              ),
            );
        await db.into(db.styles).insert(
              StylesCompanion.insert(
                id: '01900000-0000-7000-8000-000000000103',
                warehouseId: WarehouseIds.warehouseB,
                itemCode: '6112',
                itemCodeNorm: '6112',
                createdAt: now,
                updatedAt: now,
                updatedByDeviceId: kTestDeviceId,
              ),
            );

        // Duplicate item_code_norm in the same warehouse must fail.
        await expectLater(
          db.into(db.styles).insert(
                StylesCompanion.insert(
                  id: '01900000-0000-7000-8000-000000000104',
                  warehouseId: WarehouseIds.warehouseA,
                  itemCode: '6112',
                  itemCodeNorm: '6112',
                  createdAt: now,
                  updatedAt: now,
                  updatedByDeviceId: kTestDeviceId,
                ),
              ),
          throwsA(isA<SqliteException>()),
        );
      },
    );

    test(
      'skus enforces style_id foreign key and UNIQUE(style_id, color_norm, size_norm)',
      () async {
        final now = clock.nowUtcEpochMs();
        const styleId = '01900000-0000-7000-8000-000000000201';

        await db.into(db.styles).insert(
              StylesCompanion.insert(
                id: styleId,
                warehouseId: WarehouseIds.warehouseA,
                itemCode: '6112',
                itemCodeNorm: '6112',
                createdAt: now,
                updatedAt: now,
                updatedByDeviceId: kTestDeviceId,
              ),
            );

        // Unknown style_id must fail foreign key check.
        await expectLater(
          db.into(db.skus).insert(
                SkusCompanion.insert(
                  id: '01900000-0000-7000-8000-000000000301',
                  styleId: '01900000-0000-7000-8000-999999999999',
                  color: '黑色',
                  colorNorm: '黑色',
                  size: 'M',
                  sizeNorm: 'M',
                  createdAt: now,
                  updatedAt: now,
                  updatedByDeviceId: kTestDeviceId,
                ),
              ),
          throwsA(isA<SqliteException>()),
        );

        await db.into(db.skus).insert(
              SkusCompanion.insert(
                id: '01900000-0000-7000-8000-000000000302',
                styleId: styleId,
                color: '黑色',
                colorNorm: '黑色',
                size: 'M',
                sizeNorm: 'M',
                createdAt: now,
                updatedAt: now,
                updatedByDeviceId: kTestDeviceId,
              ),
            );

        // Duplicate (style_id, color_norm, size_norm) must fail.
        await expectLater(
          db.into(db.skus).insert(
                SkusCompanion.insert(
                  id: '01900000-0000-7000-8000-000000000303',
                  styleId: styleId,
                  color: '黑色',
                  colorNorm: '黑色',
                  size: 'm',
                  sizeNorm: 'M',
                  createdAt: now,
                  updatedAt: now,
                  updatedByDeviceId: kTestDeviceId,
                ),
              ),
          throwsA(isA<SqliteException>()),
        );
      },
    );

    test(
      'stock_movements enforces CHECK(delta != 0), append-only UPDATE/DELETE triggers, and covering index (sku_id, delta)',
      () async {
        final now = clock.nowUtcEpochMs();
        const styleId = '01900000-0000-7000-8000-000000000401';
        const skuId = '01900000-0000-7000-8000-000000000501';
        const movementId = '01900000-0000-7000-8000-000000000601';

        await db.into(db.styles).insert(
              StylesCompanion.insert(
                id: styleId,
                warehouseId: WarehouseIds.warehouseA,
                itemCode: '6112',
                itemCodeNorm: '6112',
                createdAt: now,
                updatedAt: now,
                updatedByDeviceId: kTestDeviceId,
              ),
            );
        await db.into(db.skus).insert(
              SkusCompanion.insert(
                id: skuId,
                styleId: styleId,
                color: '白色',
                colorNorm: '白色',
                size: 'L',
                sizeNorm: 'L',
                createdAt: now,
                updatedAt: now,
                updatedByDeviceId: kTestDeviceId,
              ),
            );

        // Unknown sku_id must fail foreign key check.
        await expectLater(
          db.into(db.stockMovements).insert(
                StockMovementsCompanion.insert(
                  id: '01900000-0000-7000-8000-000000000599',
                  skuId: '01900000-0000-7000-8000-999999999999',
                  delta: 5,
                  deviceId: kTestDeviceId,
                  createdAt: now,
                ),
              ),
          throwsA(isA<SqliteException>()),
        );

        // delta == 0 must fail CHECK constraint.
        await expectLater(
          db.into(db.stockMovements).insert(
                StockMovementsCompanion.insert(
                  id: '01900000-0000-7000-8000-000000000600',
                  skuId: skuId,
                  delta: 0,
                  deviceId: kTestDeviceId,
                  createdAt: now,
                ),
              ),
          throwsA(isA<SqliteException>()),
        );

        // Non-zero delta inserts succeed.
        await db.into(db.stockMovements).insert(
              StockMovementsCompanion.insert(
                id: movementId,
                skuId: skuId,
                delta: 10,
                deviceId: kTestDeviceId,
                createdAt: now,
              ),
            );
        await db.into(db.stockMovements).insert(
              StockMovementsCompanion.insert(
                id: '01900000-0000-7000-8000-000000000602',
                skuId: skuId,
                delta: -3,
                deviceId: kTestDeviceId,
                createdAt: now + 1000,
              ),
            );

        // BEFORE UPDATE trigger must abort any mutation.
        await expectLater(
          db.customStatement(
            'UPDATE stock_movements SET delta = 99 WHERE id = ?',
            [movementId],
          ),
          throwsA(
            isA<SqliteException>().having(
              (e) => e.message,
              'message',
              contains('UPDATE is forbidden'),
            ),
          ),
        );

        // BEFORE DELETE trigger must abort any deletion.
        await expectLater(
          db.customStatement(
            'DELETE FROM stock_movements WHERE id = ?',
            [movementId],
          ),
          throwsA(
            isA<SqliteException>().having(
              (e) => e.message,
              'message',
              contains('DELETE is forbidden'),
            ),
          ),
        );

        // Verify stock_movements columns are strictly minimal per ADR 0001.
        final columns = await db
            .customSelect('PRAGMA table_info(stock_movements);')
            .get();
        final columnNames =
            columns.map((row) => row.read<String>('name')).toList();
        expect(
          columnNames,
          equals(['id', 'sku_id', 'delta', 'device_id', 'created_at']),
        );

        // Verify covering index (sku_id, delta) exists and is used by aggregation.
        final planRows = await db.customSelect(
          'EXPLAIN QUERY PLAN SELECT COALESCE(SUM(delta), 0) FROM stock_movements WHERE sku_id = ?;',
          variables: [Variable.withString(skuId)],
        ).get();
        final planText = planRows.map((r) => r.data.values.join(' ')).join('\n');
        expect(planText, contains('idx_stock_movements_sku_delta'));
        expect(planText, contains('COVERING INDEX'));
      },
    );
  });
}
