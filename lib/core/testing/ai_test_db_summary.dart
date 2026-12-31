import 'package:drift/drift.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';

/// Builds a strictly read-only JSON summary of the current SQLite inventory
/// state covering Warehouses, Styles, SKUs, derived On-Hand Quantities, and
/// recent append-only Stock Movements.
Future<Map<String, Object?>> buildReadOnlyDatabaseSummary(
  AppDatabase db, {
  int recentMovementsLimit = 50,
}) async {
  final warehouseRows = await db.customSelect('''
    SELECT
      id,
      name,
      sort_order,
      is_default,
      deleted_at
    FROM warehouses
    ORDER BY sort_order ASC, created_at ASC
  ''').get();

  final styleRows = await db.customSelect('''
    SELECT
      id,
      warehouse_id,
      item_code,
      note,
      sort_order,
      deleted_at
    FROM styles
    ORDER BY warehouse_id ASC, sort_order ASC, created_at DESC
  ''').get();

  final skuRows = await db.customSelect('''
    SELECT
      k.id,
      k.style_id,
      st.warehouse_id,
      st.item_code,
      k.color,
      k.size,
      k.deleted_at,
      COALESCE(SUM(m.delta), 0) AS on_hand_quantity
    FROM skus k
    INNER JOIN styles st ON st.id = k.style_id
    LEFT JOIN stock_movements m ON m.sku_id = k.id
    GROUP BY
      k.id,
      k.style_id,
      st.warehouse_id,
      st.item_code,
      k.color,
      k.size,
      k.deleted_at
    ORDER BY st.warehouse_id ASC, st.item_code ASC, k.color ASC, k.size ASC
  ''').get();

  final movementCountRow = await db.customSelect('''
    SELECT COUNT(*) AS total_count FROM stock_movements
  ''').getSingle();
  final totalMovementCount = movementCountRow.read<int>('total_count');

  final recentMovementRows = await db.customSelect(
    '''
    SELECT
      id,
      sku_id,
      delta,
      device_id,
      created_at
    FROM stock_movements
    ORDER BY created_at DESC, id DESC
    LIMIT ?
    ''',
    variables: [Variable<int>(recentMovementsLimit)],
  ).get();

  final activeStyleCountByWarehouse = <String, int>{};
  final activeSkuCountByWarehouse = <String, int>{};
  final totalQtyByWarehouse = <String, int>{};
  final activeSkuCountByStyle = <String, int>{};
  final totalQtyByStyle = <String, int>{};

  var activeStyleCount = 0;
  for (final row in styleRows) {
    final deleted = row.readNullable<int>('deleted_at') != null;
    if (!deleted) {
      activeStyleCount++;
      final warehouseId = row.read<String>('warehouse_id');
      activeStyleCountByWarehouse[warehouseId] =
          (activeStyleCountByWarehouse[warehouseId] ?? 0) + 1;
    }
  }

  var activeSkuCount = 0;
  var totalOnHandQuantity = 0;
  final skuSummaries = <Map<String, Object?>>[];
  for (final row in skuRows) {
    final id = row.read<String>('id');
    final styleId = row.read<String>('style_id');
    final warehouseId = row.read<String>('warehouse_id');
    final itemCode = row.read<String>('item_code');
    final color = row.read<String>('color');
    final size = row.read<String>('size');
    final deleted = row.readNullable<int>('deleted_at') != null;
    final onHandQuantity = row.read<int>('on_hand_quantity');

    if (!deleted) {
      activeSkuCount++;
      totalOnHandQuantity += onHandQuantity;
      activeSkuCountByStyle[styleId] =
          (activeSkuCountByStyle[styleId] ?? 0) + 1;
      totalQtyByStyle[styleId] = (totalQtyByStyle[styleId] ?? 0) + onHandQuantity;
      activeSkuCountByWarehouse[warehouseId] =
          (activeSkuCountByWarehouse[warehouseId] ?? 0) + 1;
      totalQtyByWarehouse[warehouseId] =
          (totalQtyByWarehouse[warehouseId] ?? 0) + onHandQuantity;
    }

    skuSummaries.add({
      'id': id,
      'styleId': styleId,
      'warehouseId': warehouseId,
      'itemCode': itemCode,
      'color': color,
      'size': size,
      'onHandQuantity': onHandQuantity,
      'deleted': deleted,
    });
  }

  var activeWarehouseCount = 0;
  final warehouseSummaries = <Map<String, Object?>>[];
  for (final row in warehouseRows) {
    final id = row.read<String>('id');
    final deleted = row.readNullable<int>('deleted_at') != null;
    if (!deleted) {
      activeWarehouseCount++;
    }
    warehouseSummaries.add({
      'id': id,
      'name': row.read<String>('name'),
      'sortOrder': row.read<int>('sort_order'),
      'isDefault': row.read<int>('is_default') == 1,
      'deleted': deleted,
      'activeStyleCount': activeStyleCountByWarehouse[id] ?? 0,
      'activeSkuCount': activeSkuCountByWarehouse[id] ?? 0,
      'totalOnHandQuantity': totalQtyByWarehouse[id] ?? 0,
    });
  }

  final styleSummaries = <Map<String, Object?>>[];
  for (final row in styleRows) {
    final id = row.read<String>('id');
    final deleted = row.readNullable<int>('deleted_at') != null;
    styleSummaries.add({
      'id': id,
      'warehouseId': row.read<String>('warehouse_id'),
      'itemCode': row.read<String>('item_code'),
      'note': row.readNullable<String>('note'),
      'sortOrder': row.read<int>('sort_order'),
      'deleted': deleted,
      'activeSkuCount': activeSkuCountByStyle[id] ?? 0,
      'totalOnHandQuantity': totalQtyByStyle[id] ?? 0,
    });
  }

  final recentMovements = <Map<String, Object?>>[
    for (final row in recentMovementRows)
      {
        'id': row.read<String>('id'),
        'skuId': row.read<String>('sku_id'),
        'delta': row.read<int>('delta'),
        'deviceId': row.read<String>('device_id'),
        'createdAt': row.read<int>('created_at'),
      },
  ];

  return {
    'schemaVersion': db.schemaVersion,
    'counts': {
      'warehouses': warehouseRows.length,
      'activeWarehouses': activeWarehouseCount,
      'styles': styleRows.length,
      'activeStyles': activeStyleCount,
      'skus': skuRows.length,
      'activeSkus': activeSkuCount,
      'stockMovements': totalMovementCount,
      'totalOnHandQuantity': totalOnHandQuantity,
    },
    'warehouses': warehouseSummaries,
    'styles': styleSummaries,
    'skus': skuSummaries,
    'recentStockMovements': recentMovements,
  };
}
