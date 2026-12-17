import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/data/database/tables.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Warehouses,
    Styles,
    Skus,
    StockMovements,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(
    super.executor, {
    required this._deviceId,
    Clock? clock,
  }) : _clock = clock ?? const SystemClock();

  /// Opens a file-backed SQLite database in a background isolate with WAL mode
  /// and foreign key enforcement enabled.
  factory AppDatabase.forFile(
    File file, {
    required String deviceId,
    Clock? clock,
  }) {
    final executor = NativeDatabase.createInBackground(
      file,
      setup: configureFileConnection,
    );
    return AppDatabase(executor, deviceId: deviceId, clock: clock);
  }

  /// Opens an in-memory SQLite database (primarily for tests).
  factory AppDatabase.inMemory({
    required String deviceId,
    Clock? clock,
  }) {
    final executor = NativeDatabase.memory(
      setup: (rawDb) => rawDb.execute('PRAGMA foreign_keys = ON;'),
    );
    return AppDatabase(executor, deviceId: deviceId, clock: clock);
  }

  /// Configures required SQLite PRAGMAs on a newly opened file-backed connection.
  static void configureFileConnection(dynamic rawDb) {
    rawDb.execute('PRAGMA foreign_keys = ON;');
    rawDb.execute('PRAGMA journal_mode = WAL;');
  }

  final String _deviceId;
  final Clock _clock;

  static const int currentSchemaVersion = 2;

  @override
  int get schemaVersion => currentSchemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await _createCustomIndexesAndTriggers();
          await _seedDefaultWarehouses();
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.addColumn(warehouses, warehouses.deletedAt);
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON;');
          await customStatement('PRAGMA journal_mode = WAL;');
        },
      );

  Future<void> _createCustomIndexesAndTriggers() async {
    await customStatement('''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_warehouses_single_default
      ON warehouses (is_default)
      WHERE is_default = 1;
    ''');

    await customStatement('''
      CREATE INDEX IF NOT EXISTS idx_stock_movements_sku_delta
      ON stock_movements (sku_id, delta);
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_stock_movements_no_update
      BEFORE UPDATE ON stock_movements
      BEGIN
        SELECT RAISE(ABORT, 'stock_movements is append-only: UPDATE is forbidden');
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_stock_movements_no_delete
      BEFORE DELETE ON stock_movements
      BEGIN
        SELECT RAISE(ABORT, 'stock_movements is append-only: DELETE is forbidden');
      END;
    ''');
  }

  Future<void> _seedDefaultWarehouses() async {
    final now = _clock.nowUtcEpochMs();
    await batch((b) {
      b.insertAll(
        warehouses,
        [
          WarehousesCompanion.insert(
            id: WarehouseIds.warehouseA,
            name: WarehouseIds.defaultWarehouseAName,
            sortOrder: 0,
            isDefault: const Value(1),
            createdAt: now,
            updatedAt: now,
            updatedByDeviceId: _deviceId,
          ),
          WarehousesCompanion.insert(
            id: WarehouseIds.warehouseB,
            name: WarehouseIds.defaultWarehouseBName,
            sortOrder: 1,
            isDefault: const Value(0),
            createdAt: now,
            updatedAt: now,
            updatedByDeviceId: _deviceId,
          ),
        ],
        mode: InsertMode.insertOrIgnore,
      );
    });
  }

  /// Returns all active (non-deleted) warehouses ordered by [Warehouses.sortOrder]
  /// then [Warehouses.id].
  Future<List<Warehouse>> listWarehouses() {
    return (select(warehouses)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.asc(t.sortOrder),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();
  }
}
