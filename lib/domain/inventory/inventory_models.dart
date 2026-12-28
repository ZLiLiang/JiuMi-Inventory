import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/inventory/dimension_normalizer.dart';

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

/// Existing active Size and its On-Hand Quantity under a `(Style, Color)` pair.
class LinkedSizeEntry {
  const LinkedSizeEntry({
    required this.size,
    required this.sizeNorm,
    required this.onHandQuantity,
  });

  final String size;
  final String sizeNorm;
  final int onHandQuantity;
}

/// Summary of an existing active Color under a linked Style.
class LinkedColorSummary {
  const LinkedColorSummary({
    required this.color,
    required this.colorNorm,
    required this.sizes,
    required this.totalOnHandQuantity,
  });

  final String color;
  final String colorNorm;
  final List<String> sizes;
  final int totalOnHandQuantity;
}

/// Active Style stock snapshot scoped to `(warehouseId, itemCode)` for
/// auto-linked Color and Size pickers during stock registration.
class LinkedStyleStock {
  const LinkedStyleStock({
    required this.styleId,
    required this.itemCode,
    required this.note,
    required this.totalSkuCount,
    required this.totalOnHandQuantity,
    required this.colors,
    required this.sizesByColorNorm,
  });

  final String styleId;
  final String itemCode;
  final String? note;
  final int totalSkuCount;
  final int totalOnHandQuantity;
  final List<LinkedColorSummary> colors;
  final Map<String, List<LinkedSizeEntry>> sizesByColorNorm;

  /// Returns natural-sorted existing Sizes for [color] using the repository's
  /// standard Color normalization, or an empty list if none exist.
  List<LinkedSizeEntry> sizesForColor(String color) {
    final norm = DimensionNormalizer.normalizeColor(color).norm;
    if (norm.isEmpty) return const [];
    return sizesByColorNorm[norm] ?? const [];
  }
}
