import 'package:drift/drift.dart';

class Warehouses extends Table {
  TextColumn get id => text()();

  TextColumn get name => text()();

  IntColumn get sortOrder => integer().named('sort_order')();

  IntColumn get isDefault => integer()
      .named('is_default')
      .withDefault(const Constant(0))
    // ignore: recursive_getters
      .check(isDefault.isIn(const [0, 1]))();

  IntColumn get createdAt => integer().named('created_at')();

  IntColumn get updatedAt => integer().named('updated_at')();

  TextColumn get updatedByDeviceId => text().named('updated_by_device_id')();

  IntColumn get deletedAt => integer().named('deleted_at').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class Styles extends Table {
  TextColumn get id => text()();

  TextColumn get warehouseId =>
      text().named('warehouse_id').references(Warehouses, #id)();

  TextColumn get itemCode => text().named('item_code')();

  TextColumn get itemCodeNorm => text().named('item_code_norm')();

  TextColumn get note => text().nullable()();

  IntColumn get sortOrder =>
      integer().named('sort_order').withDefault(const Constant(0))();

  IntColumn get createdAt => integer().named('created_at')();

  IntColumn get updatedAt => integer().named('updated_at')();

  TextColumn get updatedByDeviceId => text().named('updated_by_device_id')();

  IntColumn get deletedAt => integer().named('deleted_at').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
        {warehouseId, itemCodeNorm},
      ];
}

class Skus extends Table {
  TextColumn get id => text()();

  TextColumn get styleId => text().named('style_id').references(Styles, #id)();

  TextColumn get color => text()();

  TextColumn get colorNorm => text().named('color_norm')();

  TextColumn get size => text()();

  TextColumn get sizeNorm => text().named('size_norm')();

  IntColumn get createdAt => integer().named('created_at')();

  IntColumn get updatedAt => integer().named('updated_at')();

  TextColumn get updatedByDeviceId => text().named('updated_by_device_id')();

  IntColumn get deletedAt => integer().named('deleted_at').nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
        {styleId, colorNorm, sizeNorm},
      ];
}

class StockMovements extends Table {
  TextColumn get id => text()();

  TextColumn get skuId => text().named('sku_id').references(Skus, #id)();

  // ignore: recursive_getters
  IntColumn get delta => integer().check(delta.equals(0).not())();

  TextColumn get deviceId => text().named('device_id')();

  IntColumn get createdAt => integer().named('created_at')();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
