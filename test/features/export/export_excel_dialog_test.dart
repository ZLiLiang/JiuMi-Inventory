import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/features/mobile_inventory/mobile_inventory_screen.dart';
import 'package:jiumi_inventory/features/windows_inventory/windows_inventory_screen.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/export/export_service.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_clock.dart';
import '../../support/fake_platform_io.dart';
import '../../support/test_database.dart';

Widget _wrapWithApp(Widget home) {
  return MaterialApp(
    locale: const Locale('zh'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: home,
  );
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxIterations = 40,
}) async {
  for (var i = 0; i < maxIterations && !condition(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
  }
}

void main() {
  late AppDatabase db;
  late FakeClock clock;
  late FakePlatformIO platformIO;
  late InventoryService inventoryService;
  late ExportService exportService;
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('jiumi_export_widget_');
    clock = FakeClock(
      DateTime.utc(2026, 12, 15, 6, 30, 0),
      localOffset: const Duration(hours: 8),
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

  group('Export Excel UI integration', () {
    testWidgets(
      'Windows entrypoint disables confirm when 0 SKUs, enables on populated scope, and provides open file / open folder actions',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // Only Warehouse B has data; Warehouse A (default) is empty.
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: 'B888',
          color: '黑色',
          size: 'L',
          quantity: 6,
        );

        final savedTargetPath = p.join(
          tempDir.path,
          'saved',
          'JiuMi-Inventory_库存明细_20261215_1430.xlsx',
        );
        platformIO.onSaveFileWithDialog = (_, _, _) async => savedTargetPath;

        await tester.pumpWidget(
          _wrapWithApp(
            WindowsInventoryScreen(
              inventoryService: inventoryService,
              storageMode: StorageMode.windowsInstalled,
              deviceId: kTestDeviceId,
              exportService: exportService,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap top-bar "导出 Excel" button
        await tester.tap(find.text('导出 Excel'));
        await tester.pumpAndSettle();

        expect(find.text('导出 Excel 库存明细表'), findsOneWidget);
        expect(find.textContaining('导出为标准 .xlsx'), findsNothing);
        expect(find.text('共 0 条规格'), findsOneWidget);
        expect(find.text('按仓库分表 · 共 1 条规格'), findsOneWidget);
        expect(find.text('当前条件下无可导出数据'), findsOneWidget);

        // Confirm button is disabled while current warehouse (0 SKUs) is selected
        final confirmBtnFinder = find.widgetWithText(FilledButton, '确认导出');
        expect(
          tester.widget<FilledButton>(confirmBtnFinder).onPressed,
          isNull,
        );

        // Switch scope to "全部 2 个仓库"
        await tester.tap(find.text('全部 2 个仓库'));
        await tester.pumpAndSettle();

        expect(find.text('当前条件下无可导出数据'), findsNothing);
        expect(
          tester.widget<FilledButton>(confirmBtnFinder).onPressed,
          isNotNull,
        );

        // Confirm export (Isolate.run runs on a real OS thread, so pump both zones)
        await tester.tap(confirmBtnFinder);
        await tester.pump();
        await _pumpUntil(
          tester,
          () => find.text('打开文件').evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();

        expect(platformIO.saveDialogCalls.length, 1);
        expect(find.text('打开文件'), findsOneWidget);
        expect(find.text('打开所在文件夹'), findsOneWidget);

        // Trigger both quick actions
        await tester.tap(find.text('打开文件'));
        await tester.pump();
        await tester.tap(find.text('打开所在文件夹'));
        await tester.pump();

        expect(platformIO.openedFiles, [savedTargetPath]);
        expect(platformIO.openedFolders, [savedTargetPath]);
      },
    );

    testWidgets(
      'Android entrypoint opens export dialog from overflow menu, shares cached file, and allows local open',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'M101',
          color: '白色',
          size: 'M',
          quantity: 9,
        );

        await tester.pumpWidget(
          _wrapWithApp(
            MobileInventoryScreen(
              inventoryService: inventoryService,
              storageMode: StorageMode.androidPrivate,
              deviceId: kTestDeviceId,
              exportService: exportService,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open top-right overflow menu and tap "导出 Excel"
        await tester.tap(find.byTooltip('更多操作'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('导出 Excel'));
        await tester.pumpAndSettle();

        expect(find.text('导出 Excel 库存明细表'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, '确认导出'));
        await tester.pump();
        await _pumpUntil(
          tester,
          () => find.text('用本机应用打开').evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();

        expect(platformIO.shareFileCalls.length, 1);
        final cachedPath = platformIO.shareFileCalls.single.path;
        final cachedExists = await tester.runAsync(
          () => File(cachedPath).exists(),
        );
        expect(cachedExists, isTrue);

        // SnackBar offers "用本机应用打开"
        expect(find.text('用本机应用打开'), findsOneWidget);
        await tester.tap(find.text('用本机应用打开'));
        await tester.pump();
        expect(platformIO.openedFiles, [cachedPath]);
      },
    );

    testWidgets(
      'disables confirm button and shows loading state while export is in progress to prevent duplicate triggers',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'L001',
          color: '灰',
          size: 'S',
          quantity: 4,
        );

        final completer = Completer<String?>();
        platformIO.onSaveFileWithDialog = (_, _, _) => completer.future;

        await tester.pumpWidget(
          _wrapWithApp(
            WindowsInventoryScreen(
              inventoryService: inventoryService,
              storageMode: StorageMode.windowsInstalled,
              deviceId: kTestDeviceId,
              exportService: exportService,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('导出 Excel'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, '确认导出'));
        await tester.pump();

        // Wait for background Isolate to finish and reach the suspended saveFileWithDialog
        await _pumpUntil(
          tester,
          () => platformIO.saveDialogCalls.isNotEmpty,
        );
        await tester.pump();

        // Exporting in progress: button shows loading label and is disabled
        final exportingBtnFinder = find.widgetWithText(FilledButton, '正在导出…');
        expect(exportingBtnFinder, findsOneWidget);
        expect(
          tester.widget<FilledButton>(exportingBtnFinder).onPressed,
          isNull,
        );

        // Complete the suspended save dialog
        completer.complete(null);
        await _pumpUntil(
          tester,
          () => find.text('导出 Excel 库存明细表').evaluate().isEmpty,
        );
        await tester.pumpAndSettle();

        expect(platformIO.saveDialogCalls.length, 1);
      },
    );

    testWidgets(
      'iOS overflow menu Export Excel writes to cache and invokes OS share sheet',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'I001',
          color: '白',
          size: 'L',
          quantity: 6,
        );

        await tester.pumpWidget(
          _wrapWithApp(
            MobileInventoryScreen(
              inventoryService: inventoryService,
              storageMode: StorageMode.iosPrivate,
              deviceId: kTestDeviceId,
              exportService: exportService,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('更多操作'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('导出 Excel'));
        await tester.pumpAndSettle();

        expect(find.text('导出 Excel 库存明细表'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, '确认导出'));
        await tester.pump();
        await _pumpUntil(
          tester,
          () => find.text('用本机应用打开').evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();

        expect(platformIO.shareFileCalls.length, 1);
        final cachedPath = platformIO.shareFileCalls.single.path;
        final cachedExists = await tester.runAsync(
          () => File(cachedPath).exists(),
        );
        expect(cachedExists, isTrue);
        expect(find.textContaining('已生成导出文件'), findsOneWidget);
      },
    );
  });
}
