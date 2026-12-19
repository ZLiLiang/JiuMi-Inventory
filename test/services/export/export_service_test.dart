import 'dart:io';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/export/export_exceptions.dart';
import 'package:jiumi_inventory/domain/export/export_models.dart';
import 'package:jiumi_inventory/services/export/export_service.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_clock.dart';
import '../../support/fake_platform_io.dart';
import '../../support/test_database.dart';

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late FakePlatformIO platformIO;
  late InventoryService inventoryService;
  late ExportService exportService;
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('jiumi_export_test_');
    clock = FakeClock(
      DateTime.utc(2026, 12, 15, 6, 5, 0),
      localOffset: const Duration(hours: 8), // Local: 2026-12-15 14:05
    );
    platformIO = FakePlatformIO();
    db = createInMemoryTestDatabase(clock: clock);
    await db.listWarehouses();
    inventoryService = InventoryService(
      db: db,
      deviceId: kTestDeviceId,
      clock: clock,
    );
    exportService = ExportService(
      inventoryService: inventoryService,
      platformIO: platformIO,
      clock: clock,
      exportPrefsJsonPath: p.join(tempDir.path, 'export_prefs.json'),
      exportCacheDir: p.join(tempDir.path, 'export_cache'),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('ExportService workbook generation', () {
    test(
      'generates valid single-sheet xlsx for current warehouse with real decoding verification',
      () async {
        // Style 6112 total = 15 (10 + 5), Style 6102 total = 15 (15 + 0), Style 6200 total = 30
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'XL',
          quantity: 5,
          note: '十三行三楼档口',
        );
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 10,
        );
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6102',
          color: '白色',
          size: 'L',
          quantity: 15,
          note: '沙河档口',
        );
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6102',
          color: '白色',
          size: 'S',
          quantity: 0,
        );
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6200',
          color: '卡其色',
          size: '均码',
          quantity: 30,
        );
        // Add a soft-deleted SKU that must be excluded from export
        final deletedSku = await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6200',
          color: '红色',
          size: 'L',
          quantity: 99,
        );
        await inventoryService.softDeleteSku(deletedSku.skuId);

        // Add data to Warehouse B to ensure currentWarehouse scope stays isolated
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: 'B999',
          color: '蓝色',
          size: 'M',
          quantity: 50,
        );

        final result = await exportService.buildWorkbook(
          scope: ExportScope.currentWarehouse,
          currentWarehouseId: WarehouseIds.warehouseA,
        );

        expect(
          result.fileName,
          'JiuMi-Inventory_库存明细_20261215_1405.xlsx',
        );
        expect(result.sheetNames, ['仓库 A']);
        expect(result.totalRowCount, 5);
        expect(result.totalQuantity, 60);

        // Decode using real xlsx parser
        final decoded = Excel.decodeBytes(result.bytes);
        expect(decoded.tables.keys.toList(), ['仓库 A']);

        final sheet = decoded.tables['仓库 A']!;
        // 1 header + 5 data rows + 1 summary row = 7 rows
        expect(sheet.maxRows, 7);

        // Row 0: pure header
        final headerTexts = List.generate(
          5,
          (col) => sheet
              .cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 0))
              .value
              .toString(),
        );
        expect(headerTexts, ['货号', '颜色', '码数', '数量', '备注']);
        expect(
          sheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0))
              .cellStyle
              ?.isBold,
          isTrue,
        );

        // Explicit column widths set (> 0)
        for (var col = 0; col < 5; col++) {
          final width = sheet.getColumnWidth(col);
          expect(width, greaterThan(8.0));
        }

        // Verify sorting:
        // 1) 6200 (total 30) -> 卡其色 均码 30
        // 2) 6102 (total 15, natural < 6112) -> 白色 S 0, 白色 L 15
        // 3) 6112 (total 15) -> 黑色 M 10, 黑色 XL 5
        List<Object?> rowValues(int r) => List.generate(5, (c) {
              final val = sheet
                  .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r))
                  .value;
              if (val is IntCellValue) return val.value;
              if (val is TextCellValue) return val.value.toString();
              return val;
            });

        expect(rowValues(1), ['6200', '卡其色', '均码', 30, '']);
        expect(rowValues(2), ['6102', '白色', 'S', 0, '沙河档口']);
        expect(rowValues(3), ['6102', '白色', 'L', 15, '沙河档口']);
        expect(rowValues(4), ['6112', '黑色', 'M', 10, '十三行三楼档口']);
        expect(rowValues(5), ['6112', '黑色', 'XL', 5, '十三行三楼档口']);

        // Quantity column must be pure IntCellValue (not TextCellValue)
        for (var r = 1; r <= 5; r++) {
          final qtyVal = sheet
              .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: r))
              .value;
          expect(qtyVal, isA<IntCellValue>());
        }

        // Last row: bold 合计 row with integer sum
        final summaryLabelCell = sheet.cell(
          CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 6),
        );
        final summaryQtyCell = sheet.cell(
          CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: 6),
        );
        expect(summaryLabelCell.value.toString(), '合计');
        expect(summaryLabelCell.cellStyle?.isBold, isTrue);
        expect(summaryQtyCell.value, isA<IntCellValue>());
        expect((summaryQtyCell.value! as IntCellValue).value, 60);
        expect(summaryQtyCell.cellStyle?.isBold, isTrue);
      },
    );

    test(
      'exports styles in user custom sort_order rather than descending total quantity',
      () async {
        // Register low-qty, high-qty, mid-qty -> top-insertion order: MID(10), HIGH(100), LOW(2).
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'LOW-1',
          color: '黑色',
          size: 'S',
          quantity: 2,
        );
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'HIGH-1',
          color: '白色',
          size: 'M',
          quantity: 100,
        );
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'MID-1',
          color: '灰色',
          size: 'L',
          quantity: 10,
        );

        // Move LOW-1 (index 2) to top (index 0) -> custom order: LOW-1(2), MID-1(10), HIGH-1(100).
        await inventoryService.reorderStyles(
          warehouseId: WarehouseIds.warehouseA,
          oldIndex: 2,
          newIndex: 0,
        );

        final result = await exportService.buildWorkbook(
          scope: ExportScope.currentWarehouse,
          currentWarehouseId: WarehouseIds.warehouseA,
        );
        final decoded = Excel.decodeBytes(result.bytes);
        final sheet = decoded.tables['仓库 A']!;

        final exportedItemCodes = [
          for (var r = 1; r <= 3; r++)
            sheet
                .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: r))
                .value
                .toString(),
        ];
        expect(exportedItemCodes, ['LOW-1', 'MID-1', 'HIGH-1']);
      },
    );

    test(
      'allWarehouses exports two isolated sheets in sort_order and keeps empty warehouse sheet with 合计 0',
      () async {
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A001',
          color: '米白',
          size: 'S',
          quantity: 12,
        );
        // Warehouse B intentionally left empty

        final result = await exportService.buildWorkbook(
          scope: ExportScope.allWarehouses,
          currentWarehouseId: WarehouseIds.warehouseA,
        );

        expect(result.sheetNames, ['仓库 A', '仓库 B']);
        expect(result.totalRowCount, 1);
        expect(result.totalQuantity, 12);

        final decoded = Excel.decodeBytes(result.bytes);
        expect(decoded.tables.keys.toList(), ['仓库 A', '仓库 B']);

        final sheetA = decoded.tables['仓库 A']!;
        expect(sheetA.maxRows, 3); // header + 1 data + summary
        expect(
          (sheetA
                  .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: 2))
                  .value! as IntCellValue)
              .value,
          12,
        );

        final sheetB = decoded.tables['仓库 B']!;
        expect(sheetB.maxRows, 2); // header + summary(0)
        expect(
          sheetB
              .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0))
              .value
              .toString(),
          '货号',
        );
        expect(
          sheetB
              .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1))
              .value
              .toString(),
          '合计',
        );
        expect(
          (sheetB
                  .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: 1))
                  .value! as IntCellValue)
              .value,
          0,
        );
      },
    );

    test(
      'sanitizes forbidden characters, >31 chars, and colliding warehouse names into readable xlsx',
      () async {
        await inventoryService.renameWarehouse(
          warehouseId: WarehouseIds.warehouseA,
          name: r'合伙:A/仓库?[1]*超长名字测试超长名字测试超长名字测试超长名字测试超长名字测试A',
        );
        await inventoryService.renameWarehouse(
          warehouseId: WarehouseIds.warehouseB,
          name: r'合伙:A/仓库?[1]*超长名字测试超长名字测试超长名字测试超长名字测试超长名字测试B',
        );
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'X1',
          color: '黑',
          size: 'M',
          quantity: 3,
        );
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: 'Y1',
          color: '白',
          size: 'L',
          quantity: 7,
        );

        final result = await exportService.buildWorkbook(
          scope: ExportScope.allWarehouses,
          currentWarehouseId: WarehouseIds.warehouseA,
        );

        expect(result.sheetNames.length, 2);
        expect(result.sheetNames[0].length, lessThanOrEqualTo(31));
        expect(result.sheetNames[1].length, lessThanOrEqualTo(31));
        expect(result.sheetNames[1].endsWith('_2'), isTrue);
        expect(result.sheetNames[0], isNot(result.sheetNames[1]));

        final decoded = Excel.decodeBytes(result.bytes);
        expect(decoded.tables.keys.toList(), result.sheetNames);
      },
    );

    test('rejects export with noDataToExport when target scope has 0 SKUs',
        () async {
      await expectLater(
        exportService.buildWorkbook(
          scope: ExportScope.currentWarehouse,
          currentWarehouseId: WarehouseIds.warehouseA,
        ),
        throwsA(
          isA<ExportException>().having(
            (e) => e.code,
            'code',
            ExportErrorCode.noDataToExport,
          ),
        ),
      );

      await expectLater(
        exportService.buildWorkbook(
          scope: ExportScope.allWarehouses,
          currentWarehouseId: WarehouseIds.warehouseA,
        ),
        throwsA(
          isA<ExportException>().having(
            (e) => e.code,
            'code',
            ExportErrorCode.noDataToExport,
          ),
        ),
      );
    });
  });

  group('ExportService dual-platform delivery & cache cleanup', () {
    test(
      'Windows export remembers last export directory, handles cancel, and triggers openFile / openContainingFolder',
      () async {
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'W100',
          color: '黑色',
          size: 'L',
          quantity: 8,
        );

        final firstDir = p.join(tempDir.path, 'win_exports_1');
        final secondDir = p.join(tempDir.path, 'win_exports_2');
        await Directory(firstDir).create(recursive: true);
        await Directory(secondDir).create(recursive: true);

        // 1. First export: no remembered directory yet
        platformIO.onSaveFileWithDialog = (suggestedName, bytes, initialDir) async {
          expect(initialDir, isNull);
          return p.join(firstDir, suggestedName);
        };

        final firstResult = await exportService.exportToWindows(
          scope: ExportScope.currentWarehouse,
          currentWarehouseId: WarehouseIds.warehouseA,
          dialogTitle: '保存库存明细表',
        );
        expect(firstResult.cancelled, isFalse);
        expect(
          firstResult.savedPath,
          p.join(firstDir, 'JiuMi-Inventory_库存明细_20261215_1405.xlsx'),
        );
        expect(await File(firstResult.savedPath!).exists(), isTrue);

        // Verify saved file decodes cleanly
        final decoded = Excel.decodeBytes(
          await File(firstResult.savedPath!).readAsBytes(),
        );
        expect(decoded.tables.keys, contains('仓库 A'));

        // Open file & open folder actions
        expect(await exportService.openExportedFile(firstResult.savedPath!), isTrue);
        expect(
          await exportService.openExportedFolder(firstResult.savedPath!),
          isTrue,
        );
        expect(platformIO.openedFiles, [firstResult.savedPath]);
        expect(platformIO.openedFolders, [firstResult.savedPath]);

        // 2. Second export: remembers firstDir as initialDirectory; user cancels
        clock.advance(const Duration(minutes: 10));
        platformIO.onSaveFileWithDialog = (suggestedName, bytes, initialDir) async {
          expect(initialDir, firstDir);
          return null; // User cancelled
        };
        final cancelledResult = await exportService.exportToWindows(
          scope: ExportScope.currentWarehouse,
          currentWarehouseId: WarehouseIds.warehouseA,
        );
        expect(cancelledResult.cancelled, isTrue);
        expect(cancelledResult.savedPath, isNull);
        // Remembered directory remains firstDir after cancel
        expect(await exportService.loadLastExportDirectory(), firstDir);

        // 3. Third export: saves to secondDir and updates remembered directory
        platformIO.onSaveFileWithDialog = (suggestedName, bytes, initialDir) async {
          expect(initialDir, firstDir);
          return p.join(secondDir, suggestedName);
        };
        final thirdResult = await exportService.exportToWindows(
          scope: ExportScope.currentWarehouse,
          currentWarehouseId: WarehouseIds.warehouseA,
        );
        expect(thirdResult.cancelled, isFalse);
        expect(await exportService.loadLastExportDirectory(), secondDir);
      },
    );

    test(
      'Android export writes to cache dir, invokes system share, and supports opening locally',
      () async {
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A200',
          color: '米色',
          size: 'M',
          quantity: 14,
        );

        final result = await exportService.exportToAndroidCacheAndShare(
          scope: ExportScope.currentWarehouse,
          currentWarehouseId: WarehouseIds.warehouseA,
        );

        expect(result.cancelled, isFalse);
        expect(result.shared, isTrue);
        expect(result.savedPath, isNotNull);
        expect(
          result.savedPath,
          p.join(
            tempDir.path,
            'export_cache',
            'JiuMi-Inventory_库存明细_20261215_1405.xlsx',
          ),
        );
        expect(await File(result.savedPath!).exists(), isTrue);

        expect(platformIO.shareFileCalls.length, 1);
        expect(platformIO.shareFileCalls.single.path, result.savedPath);
        expect(
          platformIO.shareFileCalls.single.mimeType,
          ExportService.xlsxMimeType,
        );

        expect(await exportService.openExportedFile(result.savedPath!), isTrue);
        expect(platformIO.openedFiles, [result.savedPath]);

        // When shareFile fails, cachedPath is still returned with shared: false
        // so UI can offer the "open locally" fallback.
        platformIO.throwOnShare = Exception('No share targets');
        final fallbackResult = await exportService.exportToAndroidCacheAndShare(
          scope: ExportScope.currentWarehouse,
          currentWarehouseId: WarehouseIds.warehouseA,
        );
        expect(fallbackResult.cancelled, isFalse);
        expect(fallbackResult.shared, isFalse);
        expect(fallbackResult.savedPath, isNotNull);
        expect(await File(fallbackResult.savedPath!).exists(), isTrue);
      },
    );

    test(
      'cleanupExpiredCache deletes files strictly older than 24h and retains files within 24h',
      () async {
        final cacheDir = Directory(p.join(tempDir.path, 'export_cache'));
        await cacheDir.create(recursive: true);

        final expiredFile = File(p.join(cacheDir.path, 'expired_24h_1s.xlsx'));
        final boundaryFile = File(p.join(cacheDir.path, 'exact_24h.xlsx'));
        final freshFile = File(p.join(cacheDir.path, 'fresh_1h.xlsx'));

        await expiredFile.writeAsBytes([1, 2, 3]);
        await boundaryFile.writeAsBytes([4, 5, 6]);
        await freshFile.writeAsBytes([7, 8, 9]);

        final nowUtc = clock.nowUtc();
        platformIO.setFileModifiedAtUtc(
          expiredFile.path,
          nowUtc.subtract(const Duration(hours: 24, seconds: 1)),
        );
        platformIO.setFileModifiedAtUtc(
          boundaryFile.path,
          nowUtc.subtract(const Duration(hours: 24)),
        );
        platformIO.setFileModifiedAtUtc(
          freshFile.path,
          nowUtc.subtract(const Duration(hours: 1)),
        );

        final deletedCount = await exportService.cleanupExpiredCache();

        expect(deletedCount, 1);
        expect(await expiredFile.exists(), isFalse);
        expect(await boundaryFile.exists(), isTrue);
        expect(await freshFile.exists(), isTrue);
      },
    );

    test('getAvailabilitySummary counts active SKUs per scope accurately',
        () async {
      final emptySummary = await exportService.getAvailabilitySummary(
        currentWarehouseId: WarehouseIds.warehouseA,
      );
      expect(emptySummary.canExport(ExportScope.currentWarehouse), isFalse);
      expect(emptySummary.canExport(ExportScope.allWarehouses), isFalse);

      await inventoryService.registerStock(
        warehouseId: WarehouseIds.warehouseB,
        itemCode: 'B100',
        color: '蓝',
        size: 'S',
        quantity: 2,
      );

      final partialSummary = await exportService.getAvailabilitySummary(
        currentWarehouseId: WarehouseIds.warehouseA,
      );
      expect(partialSummary.currentWarehouseSkuCount, 0);
      expect(partialSummary.allWarehousesSkuCount, 1);
      expect(partialSummary.canExport(ExportScope.currentWarehouse), isFalse);
      expect(partialSummary.canExport(ExportScope.allWarehouses), isTrue);
    });
  });
}
