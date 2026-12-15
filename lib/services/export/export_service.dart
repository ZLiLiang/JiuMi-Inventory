import 'dart:convert';
import 'dart:isolate';

import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/export/export_exceptions.dart';
import 'package:jiumi_inventory/domain/export/export_models.dart';
import 'package:jiumi_inventory/domain/export/sheet_name_sanitizer.dart';
import 'package:jiumi_inventory/services/export/export_workbook_builder.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:path/path.dart' as p;

/// Application service for generating `.xlsx` inventory workbooks in a
/// background `Isolate`, delivering them on Windows / Android via [PlatformIO],
/// remembering the last Windows export directory, and pruning stale Android
/// export cache files on startup.
class ExportService {
  ExportService({
    required this._inventoryService,
    required this._platformIO,
    Clock? clock,
    this.exportPrefsJsonPath,
    this.exportCacheDir,
  }) : _clock = clock ?? const SystemClock();

  static const String xlsxMimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  static const Duration defaultCacheMaxAge = Duration(hours: 24);

  final InventoryService _inventoryService;
  final PlatformIO _platformIO;
  final Clock _clock;
  final String? exportPrefsJsonPath;
  final String? exportCacheDir;

  /// Formats the canonical export filename using [localTime]:
  /// `JiuMi-Inventory_库存明细_YYYYMMDD_HHmm.xlsx`.
  static String formatFileName(DateTime localTime) {
    final yyyy = localTime.year.toString().padLeft(4, '0');
    final mm = localTime.month.toString().padLeft(2, '0');
    final dd = localTime.day.toString().padLeft(2, '0');
    final hh = localTime.hour.toString().padLeft(2, '0');
    final min = localTime.minute.toString().padLeft(2, '0');
    return 'JiuMi-Inventory_库存明细_$yyyy$mm${dd}_$hh$min.xlsx';
  }

  /// Returns current exportable SKU counts for both scopes so the export dialog
  /// can disable confirmation when 0 SKUs exist in the selected scope.
  Future<ExportAvailabilitySummary> getAvailabilitySummary({
    required String currentWarehouseId,
  }) async {
    final warehouses = await _inventoryService.listWarehouses();
    final currentWarehouse = _findWarehouse(warehouses, currentWarehouseId);
    if (currentWarehouse == null) {
      throw const ExportException(ExportErrorCode.warehouseNotFound);
    }

    var currentCount = 0;
    var allCount = 0;

    for (final warehouse in warehouses) {
      final styles = await _inventoryService.listWarehouseInventory(
        warehouseId: warehouse.id,
      );
      final count = styles.fold<int>(0, (sum, style) => sum + style.skus.length);
      allCount += count;
      if (warehouse.id == currentWarehouse.id) {
        currentCount = count;
      }
    }

    return ExportAvailabilitySummary(
      currentWarehouseId: currentWarehouse.id,
      currentWarehouseName: currentWarehouse.name,
      currentWarehouseSkuCount: currentCount,
      allWarehousesCount: warehouses.length,
      allWarehousesSkuCount: allCount,
    );
  }

  /// Queries active inventory, prepares immutable worksheet payloads, and
  /// encodes `.xlsx` bytes in a background `Isolate`.
  ///
  /// Throws [ExportException] with [ExportErrorCode.noDataToExport] if the
  /// selected scope contains 0 active SKUs.
  Future<ExportWorkbookResult> buildWorkbook({
    required ExportScope scope,
    required String currentWarehouseId,
  }) async {
    final warehouses = await _inventoryService.listWarehouses();
    final List<Warehouse> targetWarehouses;

    switch (scope) {
      case ExportScope.currentWarehouse:
        final current = _findWarehouse(warehouses, currentWarehouseId);
        if (current == null) {
          throw const ExportException(ExportErrorCode.warehouseNotFound);
        }
        targetWarehouses = [current];
      case ExportScope.allWarehouses:
        targetWarehouses = warehouses;
    }

    final sanitizedNames = SheetNameSanitizer.sanitizeAll(
      targetWarehouses.map((w) => w.name).toList(),
    );

    final sheets = <ExportSheetData>[];
    var totalRowCount = 0;
    var grandTotalQuantity = 0;

    for (var i = 0; i < targetWarehouses.length; i++) {
      final warehouse = targetWarehouses[i];
      final styles = await _inventoryService.listWarehouseInventory(
        warehouseId: warehouse.id,
      );
      final rows = <ExportRowData>[];
      var sheetTotalQty = 0;

      for (final styleDetail in styles) {
        final note = styleDetail.style.note ?? '';
        for (final skuEntry in styleDetail.skus) {
          rows.add(
            ExportRowData(
              itemCode: styleDetail.style.itemCode,
              color: skuEntry.sku.color,
              size: skuEntry.sku.size,
              quantity: skuEntry.onHandQuantity,
              note: note,
            ),
          );
          sheetTotalQty += skuEntry.onHandQuantity;
        }
      }

      totalRowCount += rows.length;
      grandTotalQuantity += sheetTotalQty;
      sheets.add(
        ExportSheetData(
          sheetName: sanitizedNames[i],
          rows: rows,
          totalQuantity: sheetTotalQty,
        ),
      );
    }

    if (totalRowCount == 0) {
      throw const ExportException(ExportErrorCode.noDataToExport);
    }

    final bytes = await Isolate.run(() => buildInventoryWorkbookBytes(sheets));
    final fileName = formatFileName(_clock.nowLocal());

    return ExportWorkbookResult(
      fileName: fileName,
      bytes: bytes,
      sheetNames: sanitizedNames,
      totalRowCount: totalRowCount,
      totalQuantity: grandTotalQuantity,
    );
  }

  /// Windows delivery flow: builds workbook, opens the OS "Save As" dialog
  /// initialized with the remembered last export directory, and persists the
  /// chosen directory for subsequent exports.
  Future<ExportDeliveryResult> exportToWindows({
    required ExportScope scope,
    required String currentWarehouseId,
    String? dialogTitle,
  }) async {
    final workbook = await buildWorkbook(
      scope: scope,
      currentWarehouseId: currentWarehouseId,
    );
    final initialDirectory = await loadLastExportDirectory();
    final savedPath = await _platformIO.saveFileWithDialog(
      suggestedFileName: workbook.fileName,
      bytes: workbook.bytes,
      initialDirectory: initialDirectory,
      dialogTitle: dialogTitle,
      allowedExtensions: const ['xlsx'],
      mimeType: xlsxMimeType,
    );

    if (savedPath == null || savedPath.isEmpty) {
      return ExportDeliveryResult(
        cancelled: true,
        fileName: workbook.fileName,
        sheetCount: workbook.sheetNames.length,
        rowCount: workbook.totalRowCount,
        totalQuantity: workbook.totalQuantity,
      );
    }

    await saveLastExportDirectory(p.dirname(savedPath));
    return ExportDeliveryResult(
      cancelled: false,
      fileName: p.basename(savedPath),
      sheetCount: workbook.sheetNames.length,
      rowCount: workbook.totalRowCount,
      totalQuantity: workbook.totalQuantity,
      savedPath: savedPath,
    );
  }

  /// Android delivery flow: builds workbook, writes it into the app's temporary
  /// export cache directory (no storage permissions required), and triggers the
  /// system share sheet while returning the cached path so the user can also
  /// open it locally.
  Future<ExportDeliveryResult> exportToAndroidCacheAndShare({
    required ExportScope scope,
    required String currentWarehouseId,
    String? shareSubject,
  }) async {
    final cacheDir = exportCacheDir;
    if (cacheDir == null || cacheDir.isEmpty) {
      throw const ExportException(ExportErrorCode.exportCacheDirUnavailable);
    }

    final workbook = await buildWorkbook(
      scope: scope,
      currentWarehouseId: currentWarehouseId,
    );

    await _platformIO.ensureDirectory(cacheDir);
    final cachedPath = p.join(cacheDir, workbook.fileName);
    await _platformIO.writeBytesFileAtomic(cachedPath, workbook.bytes);

    var shared = false;
    try {
      await _platformIO.shareFile(
        path: cachedPath,
        mimeType: xlsxMimeType,
        subject: shareSubject ?? workbook.fileName,
      );
      shared = true;
    } catch (_) {
      // Retain cachedPath so the caller can still offer "open locally" fallback.
      shared = false;
    }

    return ExportDeliveryResult(
      cancelled: false,
      fileName: workbook.fileName,
      sheetCount: workbook.sheetNames.length,
      rowCount: workbook.totalRowCount,
      totalQuantity: workbook.totalQuantity,
      savedPath: cachedPath,
      shared: shared,
    );
  }

  /// Opens an exported `.xlsx` file with the OS default application.
  Future<bool> openExportedFile(String path) => _platformIO.openFile(path);

  /// Opens the folder containing [filePath] (Windows Explorer `/select`).
  Future<bool> openExportedFolder(String filePath) =>
      _platformIO.openContainingFolder(filePath);

  /// Deletes cached export files in [exportCacheDir] whose modification time is
  /// strictly older than [maxAge] (default 24 hours) relative to [_clock].
  /// Returns the number of deleted files.
  Future<int> cleanupExpiredCache({
    Duration maxAge = defaultCacheMaxAge,
  }) async {
    final cacheDir = exportCacheDir;
    if (cacheDir == null || cacheDir.isEmpty) return 0;

    final entries = await _platformIO.listFiles(cacheDir);
    final nowUtc = _clock.nowUtc();
    var deletedCount = 0;

    for (final entry in entries) {
      final age = nowUtc.difference(entry.modifiedAtUtc);
      if (age > maxAge) {
        await _platformIO.deleteFile(entry.path);
        deletedCount++;
      }
    }
    return deletedCount;
  }

  /// Reads the remembered Windows export directory from [exportPrefsJsonPath].
  Future<String?> loadLastExportDirectory() async {
    final prefsPath = exportPrefsJsonPath;
    if (prefsPath == null || prefsPath.isEmpty) return null;

    final raw = await _platformIO.readTextFile(prefsPath);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final dir = decoded['last_export_dir'];
        if (dir is String && dir.trim().isNotEmpty) {
          return dir.trim();
        }
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  /// Persists the remembered Windows export directory to [exportPrefsJsonPath].
  Future<void> saveLastExportDirectory(String directoryPath) async {
    final prefsPath = exportPrefsJsonPath;
    if (prefsPath == null || prefsPath.isEmpty) return;
    final trimmed = directoryPath.trim();
    if (trimmed.isEmpty) return;

    final payload = const JsonEncoder.withIndent('  ').convert({
      'last_export_dir': trimmed,
      'updated_at': _clock.nowUtcEpochMs(),
    });
    await _platformIO.writeTextFileAtomic(prefsPath, '$payload\n');
  }

  Warehouse? _findWarehouse(List<Warehouse> warehouses, String id) {
    for (final w in warehouses) {
      if (w.id == id) return w;
    }
    return null;
  }
}
