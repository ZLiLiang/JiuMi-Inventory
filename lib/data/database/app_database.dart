import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/data/database/tables.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/inventory/natural_sorter.dart';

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

  static const int currentSchemaVersion = 3;
  static const int styleSortOrderStep = 1000;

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
          if (from < 3) {
            await m.addColumn(styles, styles.sortOrder);
            await _initializeStyleSortOrdersForV3();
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

  /// Initializes `styles.sort_order` during v2 -> v3 upgrade so every
  /// Warehouse's active Styles start in their pre-upgrade visual order
  /// (total On-Hand Quantity descending, then natural Item Code ascending),
  /// spaced by [styleSortOrderStep].
  Future<void> _initializeStyleSortOrdersForV3() async {
    final rows = await customSelect('''
      SELECT
        st.id,
        st.warehouse_id,
        st.item_code_norm,
        COALESCE(SUM(CASE WHEN s.deleted_at IS NULL THEN m.delta ELSE 0 END), 0) AS total_qty
      FROM styles st
      LEFT JOIN skus s ON s.style_id = st.id AND s.deleted_at IS NULL
      LEFT JOIN stock_movements m ON m.sku_id = s.id
      WHERE st.deleted_at IS NULL
      GROUP BY st.id
    ''').get();

    if (rows.isEmpty) return;

    final byWarehouse = <String, List<({String id, String itemCodeNorm, int totalQty})>>{};
    for (final row in rows) {
      final warehouseId = row.read<String>('warehouse_id');
      byWarehouse.putIfAbsent(warehouseId, () => []).add((
        id: row.read<String>('id'),
        itemCodeNorm: row.read<String>('item_code_norm'),
        totalQty: row.read<int>('total_qty'),
      ));
    }

    for (final warehouseStyles in byWarehouse.values) {
      warehouseStyles.sort((a, b) {
        final qtyCmp = b.totalQty.compareTo(a.totalQty);
        if (qtyCmp != 0) return qtyCmp;
        return NaturalSorter.compare(a.itemCodeNorm, b.itemCodeNorm);
      });

      for (var i = 0; i < warehouseStyles.length; i++) {
        await customStatement(
          'UPDATE styles SET sort_order = ? WHERE id = ?',
          [i * styleSortOrderStep, warehouseStyles[i].id],
        );
      }
    }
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
