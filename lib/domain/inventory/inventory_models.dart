import 'package:jiumi_inventory/data/database/app_database.dart';

/// Outcome of a minimalist stock registration via `InventoryService.registerStock`.
class RegisterStockResult {
  const RegisterStockResult({
    required this.warehouseId,
    required this.styleId,
    required this.skuId,
    required this.itemCode,
    required this.color,
    required this.size,
    required this.note,
    required this.onHandQuantity,
    required this.delta,
    required this.wasStyleCreated,
    required this.wasStyleRestored,
    required this.wasSkuCreated,
    required this.wasSkuMerged,
    required this.wasSkuRestored,
  });

  final String warehouseId;
  final String styleId;
  final String skuId;
  final String itemCode;
  final String color;
  final String size;
  final String? note;
  final int onHandQuantity;
  final int delta;
  final bool wasStyleCreated;
  final bool wasStyleRestored;
  final bool wasSkuCreated;
  final bool wasSkuMerged;
  final bool wasSkuRestored;
}

/// Lightweight Item Code suggestion for the registration form.
class StyleSuggestion {
  const StyleSuggestion({
    required this.styleId,
    required this.itemCode,
    required this.note,
  });

  final String styleId;
  final String itemCode;
  final String? note;
}

/// Active SKU paired with its aggregated On-Hand Quantity.
class SkuWithQuantity {
  const SkuWithQuantity({
    required this.sku,
    required this.onHandQuantity,
  });

  final SkusData sku;
  final int onHandQuantity;
}

/// Active Style paired with its sorted active SKUs and total On-Hand Quantity.
class StyleDetail {
  const StyleDetail({
    required this.style,
    required this.skus,
    required this.totalQuantity,
  });

  final Style style;
  final List<SkuWithQuantity> skus;
  final int totalQuantity;
}

/// Outcome of an inline quantity auto-save (`setSkuQuantity` / `stepSkuQuantity`).
class SkuQuantityChangeResult {
  const SkuQuantityChangeResult({
    required this.skuId,
    required this.previousQuantity,
    required this.onHandQuantity,
    required this.delta,
    required this.movementRecorded,
  });

  final String skuId;
  final int previousQuantity;
  final int onHandQuantity;
  final int delta;
  final bool movementRecorded;
}

/// Impact summary shown in the secondary confirmation dialog before Soft Deleting
/// a Warehouse.
class WarehouseDeleteSummary {
  const WarehouseDeleteSummary({
    required this.warehouseId,
    required this.warehouseName,
    required this.activeStyleCount,
    required this.totalOnHandQuantity,
  });

  final String warehouseId;
  final String warehouseName;
  final int activeStyleCount;
  final int totalOnHandQuantity;
}
