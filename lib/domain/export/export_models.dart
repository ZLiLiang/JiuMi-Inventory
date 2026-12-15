import 'dart:typed_data';

/// Scope of inventory exported into an `.xlsx` workbook.
enum ExportScope {
  currentWarehouse,
  allWarehouses,
}

/// Immutable row payload transferred to the background `Isolate` for `.xlsx` rendering.
class ExportRowData {
  const ExportRowData({
    required this.itemCode,
    required this.color,
    required this.size,
    required this.quantity,
    required this.note,
  });

  final String itemCode;
  final String color;
  final String size;
  final int quantity;
  final String note;
}

/// Immutable worksheet payload transferred to the background `Isolate`.
class ExportSheetData {
  const ExportSheetData({
    required this.sheetName,
    required this.rows,
    required this.totalQuantity,
  });

  final String sheetName;
  final List<ExportRowData> rows;
  final int totalQuantity;
}

/// Result of generating an `.xlsx` workbook in memory.
class ExportWorkbookResult {
  const ExportWorkbookResult({
    required this.fileName,
    required this.bytes,
    required this.sheetNames,
    required this.totalRowCount,
    required this.totalQuantity,
  });

  final String fileName;
  final Uint8List bytes;
  final List<String> sheetNames;
  final int totalRowCount;
  final int totalQuantity;
}

/// Lightweight availability summary shown in the export confirmation dialog.
class ExportAvailabilitySummary {
  const ExportAvailabilitySummary({
    required this.currentWarehouseId,
    required this.currentWarehouseName,
    required this.currentWarehouseSkuCount,
    required this.allWarehousesCount,
    required this.allWarehousesSkuCount,
  });

  final String currentWarehouseId;
  final String currentWarehouseName;
  final int currentWarehouseSkuCount;
  final int allWarehousesCount;
  final int allWarehousesSkuCount;

  int skuCountForScope(ExportScope scope) {
    switch (scope) {
      case ExportScope.currentWarehouse:
        return currentWarehouseSkuCount;
      case ExportScope.allWarehouses:
        return allWarehousesSkuCount;
    }
  }

  bool canExport(ExportScope scope) => skuCountForScope(scope) > 0;
}

/// Outcome of a platform export delivery operation (Windows Save As or Android cache + share).
class ExportDeliveryResult {
  const ExportDeliveryResult({
    required this.cancelled,
    required this.fileName,
    required this.sheetCount,
    required this.rowCount,
    required this.totalQuantity,
    this.savedPath,
    this.shared = false,
  });

  final bool cancelled;
  final String fileName;
  final int sheetCount;
  final int rowCount;
  final int totalQuantity;
  final String? savedPath;
  final bool shared;
}
