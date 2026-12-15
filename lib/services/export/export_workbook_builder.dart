import 'dart:math' as math;
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:jiumi_inventory/domain/export/export_exceptions.dart';
import 'package:jiumi_inventory/domain/export/export_models.dart';

const List<String> exportHeaderColumns = ['货号', '颜色', '码数', '数量', '备注'];
const String exportSummaryLabel = '合计';

/// Builds a binary `.xlsx` workbook from immutable [sheets].
///
/// Designed to run inside `Isolate.run` so Excel serialization never blocks the
/// Flutter UI isolate.
Uint8List buildInventoryWorkbookBytes(List<ExportSheetData> sheets) {
  final excel = Excel.createExcel();
  final defaultSheetName = excel.getDefaultSheet();
  final targetNames = sheets.map((s) => s.sheetName).toSet();

  final headerStyle = CellStyle(
    bold: true,
    backgroundColorHex: ExcelColor.fromHexString('#EAECEF'),
    horizontalAlign: HorizontalAlign.Left,
    verticalAlign: VerticalAlign.Center,
  );
  final headerNumericStyle = CellStyle(
    bold: true,
    backgroundColorHex: ExcelColor.fromHexString('#EAECEF'),
    horizontalAlign: HorizontalAlign.Right,
    verticalAlign: VerticalAlign.Center,
  );
  final summaryStyle = CellStyle(
    bold: true,
    horizontalAlign: HorizontalAlign.Left,
    verticalAlign: VerticalAlign.Center,
  );
  final summaryNumericStyle = CellStyle(
    bold: true,
    horizontalAlign: HorizontalAlign.Right,
    verticalAlign: VerticalAlign.Center,
  );
  final numericDataStyle = CellStyle(
    horizontalAlign: HorizontalAlign.Right,
    verticalAlign: VerticalAlign.Center,
  );

  for (final sheetData in sheets) {
    final sheet = excel[sheetData.sheetName];
    final maxColWidths = List<double>.generate(
      exportHeaderColumns.length,
      (col) => _estimateDisplayWidth(exportHeaderColumns[col]),
    );

    // Row 0: pure header row
    for (var col = 0; col < exportHeaderColumns.length; col++) {
      final cell = sheet.cell(
        CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 0),
      );
      cell.value = TextCellValue(exportHeaderColumns[col]);
      cell.cellStyle = col == 3 ? headerNumericStyle : headerStyle;
    }

    // Data rows (Row 1..N)
    for (var i = 0; i < sheetData.rows.length; i++) {
      final row = sheetData.rows[i];
      final rowIndex = i + 1;

      final textValues = [
        row.itemCode,
        row.color,
        row.size,
        row.quantity.toString(),
        row.note,
      ];

      for (var col = 0; col < 5; col++) {
        maxColWidths[col] = math.max(
          maxColWidths[col],
          _estimateDisplayWidth(textValues[col]),
        );
      }

      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex))
          .value = TextCellValue(row.itemCode);
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: rowIndex))
          .value = TextCellValue(row.color);
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: rowIndex))
          .value = TextCellValue(row.size);

      final qtyCell = sheet.cell(
        CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: rowIndex),
      );
      qtyCell.value = IntCellValue(row.quantity);
      qtyCell.cellStyle = numericDataStyle;

      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: rowIndex))
          .value = TextCellValue(row.note);
    }

    // Final row: bold 合计 summary row
    final summaryRowIndex = sheetData.rows.length + 1;
    maxColWidths[0] = math.max(
      maxColWidths[0],
      _estimateDisplayWidth(exportSummaryLabel),
    );
    maxColWidths[3] = math.max(
      maxColWidths[3],
      _estimateDisplayWidth(sheetData.totalQuantity.toString()),
    );

    final summaryLabelCell = sheet.cell(
      CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: summaryRowIndex),
    );
    summaryLabelCell.value = TextCellValue(exportSummaryLabel);
    summaryLabelCell.cellStyle = summaryStyle;

    for (final emptyCol in [1, 2, 4]) {
      final cell = sheet.cell(
        CellIndex.indexByColumnRow(
          columnIndex: emptyCol,
          rowIndex: summaryRowIndex,
        ),
      );
      cell.value = TextCellValue('');
      cell.cellStyle = summaryStyle;
    }

    final summaryQtyCell = sheet.cell(
      CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: summaryRowIndex),
    );
    summaryQtyCell.value = IntCellValue(sheetData.totalQuantity);
    summaryQtyCell.cellStyle = summaryNumericStyle;

    // Explicit column widths with CJK=2 estimation + padding
    for (var col = 0; col < maxColWidths.length; col++) {
      final padded = (maxColWidths[col] + 4.0).clamp(10.0, 50.0);
      sheet.setColumnWidth(col, padded);
    }
  }

  if (sheets.isNotEmpty) {
    excel.setDefaultSheet(sheets.first.sheetName);
  }
  if (defaultSheetName != null && !targetNames.contains(defaultSheetName)) {
    excel.delete(defaultSheetName);
  }

  final encoded = excel.encode();
  if (encoded == null) {
    throw const ExportException(ExportErrorCode.workbookEncodeFailed);
  }
  return Uint8List.fromList(encoded);
}

/// Estimates Excel column width by counting CJK / full-width code points as 2
/// units and ASCII characters as 1 unit.
double _estimateDisplayWidth(String text) {
  var width = 0.0;
  for (final rune in text.runes) {
    if (_isWideRune(rune)) {
      width += 2.0;
    } else {
      width += 1.0;
    }
  }
  return width;
}

bool _isWideRune(int rune) {
  return (rune >= 0x1100 && rune <= 0x115F) ||
      (rune >= 0x2E80 && rune <= 0xA4CF) ||
      (rune >= 0xAC00 && rune <= 0xD7A3) ||
      (rune >= 0xF900 && rune <= 0xFAFF) ||
      (rune >= 0xFE10 && rune <= 0xFE6F) ||
      (rune >= 0xFF00 && rune <= 0xFF60) ||
      (rune >= 0xFFE0 && rune <= 0xFFE6);
}
