/// Deterministic UUID constants for the two Phase 1 seeded isolated Warehouses.
///
/// Using fixed lowercase 36-char UUID v7 format ensures independent cold starts
/// on Android and Windows align to the exact same Warehouses during LAN Sync.
abstract final class WarehouseIds {
  static const String warehouseA = '01900000-0000-7000-8000-000000000001';
  static const String warehouseB = '01900000-0000-7000-8000-000000000002';

  static const String defaultWarehouseAName = '仓库 A';
  static const String defaultWarehouseBName = '仓库 B';
}
