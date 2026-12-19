import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;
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

    test(
      'migrates pre-existing v1 database to v3 by adding warehouses.deleted_at and styles.sort_order with zero data loss',
      () async {
        expect(AppDatabase.currentSchemaVersion, 3);

        final tempDir = await Directory.systemTemp.createTemp('jiumi_v1_mig_');
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final dbFile = File(p.join(tempDir.path, 'legacy_v1.sqlite'));
        final now = clock.nowUtcEpochMs();

        // Build an authentic v1 database without warehouses.deleted_at.
        final rawDb = sqlite.sqlite3.open(dbFile.path);
        try {
          rawDb.execute('PRAGMA foreign_keys = ON;');
          rawDb.execute('''
            CREATE TABLE warehouses (
              id TEXT NOT NULL PRIMARY KEY,
              name TEXT NOT NULL,
              sort_order INTEGER NOT NULL,
              is_default INTEGER NOT NULL DEFAULT 0 CHECK (is_default IN (0, 1)),
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              updated_by_device_id TEXT NOT NULL
            );
          ''');
          rawDb.execute('''
            CREATE TABLE styles (
              id TEXT NOT NULL PRIMARY KEY,
              warehouse_id TEXT NOT NULL REFERENCES warehouses(id),
              item_code TEXT NOT NULL,
              item_code_norm TEXT NOT NULL,
              note TEXT,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              updated_by_device_id TEXT NOT NULL,
              deleted_at INTEGER,
              UNIQUE (warehouse_id, item_code_norm)
            );
          ''');
          rawDb.execute('''
            CREATE TABLE skus (
              id TEXT NOT NULL PRIMARY KEY,
              style_id TEXT NOT NULL REFERENCES styles(id),
              color TEXT NOT NULL,
              color_norm TEXT NOT NULL,
              size TEXT NOT NULL,
              size_norm TEXT NOT NULL,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              updated_by_device_id TEXT NOT NULL,
              deleted_at INTEGER,
              UNIQUE (style_id, color_norm, size_norm)
            );
          ''');
          rawDb.execute('''
            CREATE TABLE stock_movements (
              id TEXT NOT NULL PRIMARY KEY,
              sku_id TEXT NOT NULL REFERENCES skus(id),
              delta INTEGER NOT NULL CHECK (delta != 0),
              device_id TEXT NOT NULL,
              created_at INTEGER NOT NULL
            );
          ''');
          rawDb.execute('''
            CREATE UNIQUE INDEX idx_warehouses_single_default
            ON warehouses (is_default)
            WHERE is_default = 1;
          ''');
          rawDb.execute('''
            CREATE INDEX idx_stock_movements_sku_delta
            ON stock_movements (sku_id, delta);
          ''');
          rawDb.execute('''
            CREATE TRIGGER trg_stock_movements_no_update
            BEFORE UPDATE ON stock_movements
            BEGIN
              SELECT RAISE(ABORT, 'stock_movements is append-only: UPDATE is forbidden');
            END;
          ''');
          rawDb.execute('''
            CREATE TRIGGER trg_stock_movements_no_delete
            BEFORE DELETE ON stock_movements
            BEGIN
              SELECT RAISE(ABORT, 'stock_movements is append-only: DELETE is forbidden');
            END;
          ''');

          rawDb.execute(
            'INSERT INTO warehouses (id, name, sort_order, is_default, created_at, updated_at, updated_by_device_id) VALUES (?, ?, ?, ?, ?, ?, ?)',
            [WarehouseIds.warehouseA, '仓库 A', 0, 1, now, now, kTestDeviceId],
          );
          rawDb.execute(
            'INSERT INTO warehouses (id, name, sort_order, is_default, created_at, updated_at, updated_by_device_id) VALUES (?, ?, ?, ?, ?, ?, ?)',
            [WarehouseIds.warehouseB, '仓库 B', 1, 0, now, now, kTestDeviceId],
          );
          rawDb.execute(
            'INSERT INTO styles (id, warehouse_id, item_code, item_code_norm, note, created_at, updated_at, updated_by_device_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
            [
              '01900000-0000-7000-8000-000000000901',
              WarehouseIds.warehouseA,
              'V1-6112',
              'v1-6112',
              '保留备注',
              now,
              now,
              kTestDeviceId,
            ],
          );
          rawDb.execute(
            'INSERT INTO skus (id, style_id, color, color_norm, size, size_norm, created_at, updated_at, updated_by_device_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [
              '01900000-0000-7000-8000-000000000902',
              '01900000-0000-7000-8000-000000000901',
              '黑色',
              '黑色',
              'M',
              'm',
              now,
              now,
              kTestDeviceId,
            ],
          );
          rawDb.execute(
            'INSERT INTO stock_movements (id, sku_id, delta, device_id, created_at) VALUES (?, ?, ?, ?, ?)',
            [
              '01900000-0000-7000-8000-000000000903',
              '01900000-0000-7000-8000-000000000902',
              12,
              kTestDeviceId,
              now,
            ],
          );
          rawDb.execute('PRAGMA user_version = 1;');
        } finally {
          rawDb.close();
        }

        // Open with AppDatabase to trigger v1 -> v2 migration.
        final migratedDb = AppDatabase.forFile(
          dbFile,
          deviceId: kTestDeviceId,
          clock: clock,
        );
        addTearDown(migratedDb.close);

        final warehouses = await migratedDb.listWarehouses();
        expect(warehouses, hasLength(2));
        expect(warehouses[0].id, WarehouseIds.warehouseA);
        expect(warehouses[1].id, WarehouseIds.warehouseB);

        final cols = await migratedDb
            .customSelect('PRAGMA table_info(warehouses);')
            .get();
        final colNames = cols.map((r) => r.read<String>('name')).toList();
        expect(colNames, contains('deleted_at'));

        final versionRow =
            await migratedDb.customSelect('PRAGMA user_version;').getSingle();
        expect(versionRow.data.values.first, 3);

        final styles = await migratedDb.select(migratedDb.styles).get();
        expect(styles, hasLength(1));
        expect(styles.single.itemCode, 'V1-6112');
        expect(styles.single.note, '保留备注');

        final skus = await migratedDb.select(migratedDb.skus).get();
        expect(skus, hasLength(1));
        expect(skus.single.color, '黑色');

        final movements =
            await migratedDb.select(migratedDb.stockMovements).get();
        expect(movements, hasLength(1));
        expect(movements.single.delta, 12);

        // Soft-deleted warehouses are excluded from listWarehouses().
        await migratedDb.customStatement(
          'UPDATE warehouses SET deleted_at = ? WHERE id = ?',
          [now, WarehouseIds.warehouseB],
        );
        final activeWarehouses = await migratedDb.listWarehouses();
        expect(activeWarehouses.map((w) => w.id), [WarehouseIds.warehouseA]);
      },
    );

    test(
      'migrates pre-existing v2 database to v3 initializing styles.sort_order per warehouse by pre-upgrade order spaced by 1000',
      () async {
        expect(AppDatabase.currentSchemaVersion, 3);

        final tempDir = await Directory.systemTemp.createTemp('jiumi_v2_mig_');
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final dbFile = File(p.join(tempDir.path, 'legacy_v2.sqlite'));
        final now = clock.nowUtcEpochMs();

        // Build an authentic v2 database (with warehouses.deleted_at, without styles.sort_order).
        final rawDb = sqlite.sqlite3.open(dbFile.path);
        try {
          rawDb.execute('PRAGMA foreign_keys = ON;');
          rawDb.execute('''
            CREATE TABLE warehouses (
              id TEXT NOT NULL PRIMARY KEY,
              name TEXT NOT NULL,
              sort_order INTEGER NOT NULL,
              is_default INTEGER NOT NULL DEFAULT 0 CHECK (is_default IN (0, 1)),
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              updated_by_device_id TEXT NOT NULL,
              deleted_at INTEGER
            );
          ''');
          rawDb.execute('''
            CREATE TABLE styles (
              id TEXT NOT NULL PRIMARY KEY,
              warehouse_id TEXT NOT NULL REFERENCES warehouses(id),
              item_code TEXT NOT NULL,
              item_code_norm TEXT NOT NULL,
              note TEXT,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              updated_by_device_id TEXT NOT NULL,
              deleted_at INTEGER,
              UNIQUE (warehouse_id, item_code_norm)
            );
          ''');
          rawDb.execute('''
            CREATE TABLE skus (
              id TEXT NOT NULL PRIMARY KEY,
              style_id TEXT NOT NULL REFERENCES styles(id),
              color TEXT NOT NULL,
              color_norm TEXT NOT NULL,
              size TEXT NOT NULL,
              size_norm TEXT NOT NULL,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              updated_by_device_id TEXT NOT NULL,
              deleted_at INTEGER,
              UNIQUE (style_id, color_norm, size_norm)
            );
          ''');
          rawDb.execute('''
            CREATE TABLE stock_movements (
              id TEXT NOT NULL PRIMARY KEY,
              sku_id TEXT NOT NULL REFERENCES skus(id),
              delta INTEGER NOT NULL CHECK (delta != 0),
              device_id TEXT NOT NULL,
              created_at INTEGER NOT NULL
            );
          ''');
          rawDb.execute('''
            CREATE UNIQUE INDEX idx_warehouses_single_default
            ON warehouses (is_default)
            WHERE is_default = 1;
          ''');
          rawDb.execute('''
            CREATE INDEX idx_stock_movements_sku_delta
            ON stock_movements (sku_id, delta);
          ''');
          rawDb.execute('''
            CREATE TRIGGER trg_stock_movements_no_update
            BEFORE UPDATE ON stock_movements
            BEGIN
              SELECT RAISE(ABORT, 'stock_movements is append-only: UPDATE is forbidden');
            END;
          ''');
          rawDb.execute('''
            CREATE TRIGGER trg_stock_movements_no_delete
            BEFORE DELETE ON stock_movements
            BEGIN
              SELECT RAISE(ABORT, 'stock_movements is append-only: DELETE is forbidden');
            END;
          ''');

          // Seed warehouses A and B.
          rawDb.execute(
            'INSERT INTO warehouses (id, name, sort_order, is_default, created_at, updated_at, updated_by_device_id) VALUES (?, ?, ?, ?, ?, ?, ?)',
            [WarehouseIds.warehouseA, '仓库 A', 0, 1, now, now, kTestDeviceId],
          );
          rawDb.execute(
            'INSERT INTO warehouses (id, name, sort_order, is_default, created_at, updated_at, updated_by_device_id) VALUES (?, ?, ?, ?, ?, ?, ?)',
            [WarehouseIds.warehouseB, '仓库 B', 1, 0, now, now, kTestDeviceId],
          );

          // Warehouse A styles:
          // - A-10: active qty 5 (+ soft-deleted SKU qty 100 which must be ignored)
          // - A-2:  active qty 5 (natural tie-break puts A-2 before A-10)
          // - A-99: active qty 20 (highest qty -> first)
          // - A-DEL: soft-deleted style -> excluded from active spacing
          rawDb.execute(
            'INSERT INTO styles (id, warehouse_id, item_code, item_code_norm, note, created_at, updated_at, updated_by_device_id, deleted_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
            ['st-a10', WarehouseIds.warehouseA, 'A-10', 'a-10', '备注10', now, now, kTestDeviceId, null],
          );
          rawDb.execute(
            'INSERT INTO styles (id, warehouse_id, item_code, item_code_norm, note, created_at, updated_at, updated_by_device_id, deleted_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
            ['st-a2', WarehouseIds.warehouseA, 'A-2', 'a-2', null, now, now, kTestDeviceId, null],
          );
          rawDb.execute(
            'INSERT INTO styles (id, warehouse_id, item_code, item_code_norm, note, created_at, updated_at, updated_by_device_id, deleted_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
            ['st-a99', WarehouseIds.warehouseA, 'A-99', 'a-99', '爆款', now, now, kTestDeviceId, null],
          );
          rawDb.execute(
            'INSERT INTO styles (id, warehouse_id, item_code, item_code_norm, note, created_at, updated_at, updated_by_device_id, deleted_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
            ['st-adel', WarehouseIds.warehouseA, 'A-DEL', 'a-del', null, now, now, kTestDeviceId, now],
          );

          // Warehouse B styles:
          // - B-1: qty 0
          // - B-2: qty 10
          rawDb.execute(
            'INSERT INTO styles (id, warehouse_id, item_code, item_code_norm, note, created_at, updated_at, updated_by_device_id, deleted_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
            ['st-b1', WarehouseIds.warehouseB, 'B-1', 'b-1', null, now, now, kTestDeviceId, null],
          );
          rawDb.execute(
            'INSERT INTO styles (id, warehouse_id, item_code, item_code_norm, note, created_at, updated_at, updated_by_device_id, deleted_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
            ['st-b2', WarehouseIds.warehouseB, 'B-2', 'b-2', null, now, now, kTestDeviceId, null],
          );

          // SKUs and stock movements.
          rawDb.execute(
            'INSERT INTO skus (id, style_id, color, color_norm, size, size_norm, created_at, updated_at, updated_by_device_id, deleted_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            ['sku-a10-active', 'st-a10', '黑', '黑', 'M', 'm', now, now, kTestDeviceId, null],
          );
          rawDb.execute(
            'INSERT INTO skus (id, style_id, color, color_norm, size, size_norm, created_at, updated_at, updated_by_device_id, deleted_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            ['sku-a10-del', 'st-a10', '白', '白', 'L', 'l', now, now, kTestDeviceId, now],
          );
          rawDb.execute(
            'INSERT INTO skus (id, style_id, color, color_norm, size, size_norm, created_at, updated_at, updated_by_device_id, deleted_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            ['sku-a2', 'st-a2', '黑', '黑', 'M', 'm', now, now, kTestDeviceId, null],
          );
          rawDb.execute(
            'INSERT INTO skus (id, style_id, color, color_norm, size, size_norm, created_at, updated_at, updated_by_device_id, deleted_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            ['sku-a99', 'st-a99', '黑', '黑', 'M', 'm', now, now, kTestDeviceId, null],
          );
          rawDb.execute(
            'INSERT INTO skus (id, style_id, color, color_norm, size, size_norm, created_at, updated_at, updated_by_device_id, deleted_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            ['sku-b1', 'st-b1', '黑', '黑', 'M', 'm', now, now, kTestDeviceId, null],
          );
          rawDb.execute(
            'INSERT INTO skus (id, style_id, color, color_norm, size, size_norm, created_at, updated_at, updated_by_device_id, deleted_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            ['sku-b2', 'st-b2', '黑', '黑', 'M', 'm', now, now, kTestDeviceId, null],
          );

          rawDb.execute(
            'INSERT INTO stock_movements (id, sku_id, delta, device_id, created_at) VALUES (?, ?, ?, ?, ?)',
            ['mv-1', 'sku-a10-active', 5, kTestDeviceId, now],
          );
          rawDb.execute(
            'INSERT INTO stock_movements (id, sku_id, delta, device_id, created_at) VALUES (?, ?, ?, ?, ?)',
            ['mv-2', 'sku-a10-del', 100, kTestDeviceId, now],
          );
          rawDb.execute(
            'INSERT INTO stock_movements (id, sku_id, delta, device_id, created_at) VALUES (?, ?, ?, ?, ?)',
            ['mv-3', 'sku-a2', 5, kTestDeviceId, now],
          );
          rawDb.execute(
            'INSERT INTO stock_movements (id, sku_id, delta, device_id, created_at) VALUES (?, ?, ?, ?, ?)',
            ['mv-4', 'sku-a99', 20, kTestDeviceId, now],
          );
          rawDb.execute(
            'INSERT INTO stock_movements (id, sku_id, delta, device_id, created_at) VALUES (?, ?, ?, ?, ?)',
            ['mv-5', 'sku-b2', 10, kTestDeviceId, now],
          );

          rawDb.execute('PRAGMA user_version = 2;');
        } finally {
          rawDb.close();
        }

        final migratedDb = AppDatabase.forFile(
          dbFile,
          deviceId: kTestDeviceId,
          clock: clock,
        );
        addTearDown(migratedDb.close);

        // Trigger migration.
        await migratedDb.listWarehouses();

        final versionRow =
            await migratedDb.customSelect('PRAGMA user_version;').getSingle();
        expect(versionRow.data.values.first, 3);

        final cols =
            await migratedDb.customSelect('PRAGMA table_info(styles);').get();
        final colNames = cols.map((r) => r.read<String>('name')).toList();
        expect(colNames, contains('sort_order'));

        final rows = await migratedDb.customSelect(
          'SELECT id, warehouse_id, item_code, note, sort_order, deleted_at FROM styles;',
        ).get();
        final byId = {for (final r in rows) r.read<String>('id'): r};

        expect(byId, hasLength(6));
        // Warehouse A: A-99 (20) -> 0, A-2 (5) -> 1000, A-10 (5) -> 2000
        expect(byId['st-a99']!.read<int>('sort_order'), 0);
        expect(byId['st-a99']!.readNullable<String>('note'), '爆款');
        expect(byId['st-a2']!.read<int>('sort_order'), 1000);
        expect(byId['st-a10']!.read<int>('sort_order'), 2000);
        expect(byId['st-a10']!.readNullable<String>('note'), '备注10');
        expect(byId['st-adel']!.readNullable<int>('deleted_at'), now);

        // Warehouse B: B-2 (10) -> 0, B-1 (0) -> 1000
        expect(byId['st-b2']!.read<int>('sort_order'), 0);
        expect(byId['st-b1']!.read<int>('sort_order'), 1000);

        // Zero data loss on movements.
        final movements =
            await migratedDb.select(migratedDb.stockMovements).get();
        expect(movements, hasLength(5));
      },
    );
  });
}
