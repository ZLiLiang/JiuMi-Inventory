import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/features/lan_sync/lan_sync_page.dart';
import 'package:jiumi_inventory/features/mobile_inventory/mobile_inventory_screen.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_discovery_transport.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_clock.dart';
import '../../support/fake_platform_io.dart';
import '../../support/test_database.dart';

void _setPhoneSurface(WidgetTester tester, Size surfaceSize) {
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _pumpMobileScreen(
  WidgetTester tester, {
  required InventoryService service,
  Size surfaceSize = const Size(390, 844),
  Brightness brightness = Brightness.light,
  Clock clock = const SystemClock(),
  LanSyncService? lanSyncService,
  VoidCallback? onLanSync,
  VoidCallback? onExportExcel,
  VoidCallback? onBackupRestore,
  VoidCallback? onAbout,
}) async {
  _setPhoneSurface(tester, surfaceSize);

  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1F6F5F),
          brightness: brightness,
        ),
        useMaterial3: true,
      ),
      home: MobileInventoryScreen(
        inventoryService: service,
        storageMode: StorageMode.androidPrivate,
        deviceId: kTestDeviceId,
        clock: clock,
        lanSyncService: lanSyncService,
        onLanSync: onLanSync,
        onExportExcel: onExportExcel,
        onBackupRestore: onBackupRestore,
        onAbout: onAbout,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _simulateAppResume(WidgetTester tester) {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
}

Future<void> _drainRealAsync(
  WidgetTester tester, {
  Duration duration = const Duration(milliseconds: 300),
}) async {
  final deadline = DateTime.now().add(duration);
  while (DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  group('MobileInventoryScreen', () {
    testWidgets(
      'renders lightweight top bar, empty warehouse state, fixed bottom CTA, and no FAB',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 15)),
        );

        var lanSyncTapped = false;
        var exportTapped = false;

        await _pumpMobileScreen(
          tester,
          service: service,
          onLanSync: () => lanSyncTapped = true,
          onExportExcel: () => exportTapped = true,
        );

        expect(find.byKey(const Key('mobile_warehouse_switcher')), findsOneWidget);
        expect(find.text('仓库 A'), findsOneWidget);
        expect(find.text('当前仓库暂无库存记录'), findsOneWidget);
        expect(find.text('登记第一件库存'), findsNothing);
        expect(find.byKey(const Key('mobile_register_button')), findsOneWidget);
        expect(find.byType(FloatingActionButton), findsNothing);

        // LAN sync hook
        await tester.tap(find.byKey(const Key('mobile_lan_sync_button')));
        await tester.pumpAndSettle();
        expect(lanSyncTapped, isTrue);

        // More menu -> Export Excel hook
        await tester.tap(find.byKey(const Key('mobile_more_menu_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('导出 Excel'));
        await tester.pumpAndSettle();
        expect(exportTapped, isTrue);
      },
    );

    testWidgets(
      'switches between Warehouse A and Warehouse B via bottom sheet with full data isolation',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 15)),
        );

        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A100',
          color: '黑色',
          size: 'M',
          quantity: 12,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: 'B200',
          color: '白色',
          size: 'L',
          quantity: 5,
        );

        await _pumpMobileScreen(tester, service: service);

        // Initially Warehouse A
        expect(find.text('A100'), findsOneWidget);
        expect(find.text('B200'), findsNothing);
        expect(find.text('共 12 件'), findsOneWidget);

        // Open bottom sheet and switch to Warehouse B
        await tester.tap(find.byKey(const Key('mobile_warehouse_switcher')));
        await tester.pumpAndSettle();

        expect(find.text('切换仓库'), findsOneWidget);
        expect(
          find.byKey(const Key('warehouse_sheet_selected_${WarehouseIds.warehouseA}')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const Key('warehouse_sheet_item_${WarehouseIds.warehouseB}')),
        );
        await tester.pumpAndSettle();

        expect(find.text('仓库 B'), findsOneWidget);
        expect(find.text('B200'), findsOneWidget);
        expect(find.text('A100'), findsNothing);
        expect(find.text('共 5 件'), findsOneWidget);
      },
    );

    testWidgets(
      'orders cards by total quantity desc (ties by natural itemCode), orders SKUs by color & SizeSorter, and keeps 0-qty SKU muted',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 15)),
        );

        final low10 = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'S10',
          color: '黑色',
          size: 'M',
          quantity: 5,
        );
        final low2 = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'S2',
          color: '黑色',
          size: 'M',
          quantity: 5,
        );
        final high = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'HIGH',
          color: '黑色',
          size: 'XL',
          quantity: 10,
          note: '十三行三楼',
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'HIGH',
          color: '黑色',
          size: 'M',
          quantity: 0,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'HIGH',
          color: '黑色',
          size: 'S',
          quantity: 3,
        );

        await _pumpMobileScreen(tester, service: service);

        // Card vertical order: HIGH (13) > S2 (5) > S10 (5)
        final highY =
            tester.getTopLeft(find.byKey(Key('mobile_style_card_${high.styleId}'))).dy;
        final s2Y =
            tester.getTopLeft(find.byKey(Key('mobile_style_card_${low2.styleId}'))).dy;
        final s10Y =
            tester.getTopLeft(find.byKey(Key('mobile_style_card_${low10.styleId}'))).dy;
        expect(highY, lessThan(s2Y));
        expect(s2Y, lessThan(s10Y));

        // Note displayed
        expect(find.text('十三行三楼'), findsOneWidget);

        // SKU order inside HIGH: S -> M (0 qty retained) -> XL
        final highCard = find.byKey(Key('mobile_style_card_${high.styleId}'));
        final sY = tester
            .getTopLeft(find.descendant(of: highCard, matching: find.text('黑色 · S')))
            .dy;
        final mY = tester
            .getTopLeft(find.descendant(of: highCard, matching: find.text('黑色 · M')))
            .dy;
        final xlY = tester
            .getTopLeft(find.descendant(of: highCard, matching: find.text('黑色 · XL')))
            .dy;
        expect(sY, lessThan(mY));
        expect(mY, lessThan(xlY));

        // Zero stock badge retained
        expect(find.text('0 库存'), findsOneWidget);
      },
    );

    testWidgets(
      'inline stepper has >= 48x48dp touch targets, auto-saves + / - / direct input, floors at 0, and reverts invalid input on blur',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 15)),
        );

        final reg = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 1,
        );

        await _pumpMobileScreen(tester, service: service);

        final decFinder = find.byKey(Key('mobile_sku_dec_${reg.skuId}'));
        final inputFinder = find.byKey(Key('mobile_sku_qty_input_${reg.skuId}'));
        final incFinder = find.byKey(Key('mobile_sku_inc_${reg.skuId}'));

        // Verify >= 48x48dp touch targets
        for (final finder in [decFinder, inputFinder, incFinder]) {
          final size = tester.getSize(finder);
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));
        }

        // Tap + => 2
        await tester.tap(incFinder);
        await tester.pumpAndSettle();
        expect(find.text('共 2 件'), findsOneWidget);
        var styles = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(styles.single.skus.single.onHandQuantity, 2);

        // Tap - twice => 1 -> 0
        await tester.tap(decFinder);
        await tester.pumpAndSettle();
        await tester.tap(decFinder);
        await tester.pumpAndSettle();
        expect(find.text('共 0 件'), findsOneWidget);
        expect(find.text('0 库存'), findsOneWidget);

        // Tap - at 0 => stays 0, no negative, no extra movement
        final movementsBefore = await db.select(db.stockMovements).get();
        await tester.tap(decFinder, warnIfMissed: false);
        await tester.pumpAndSettle();
        final movementsAfter = await db.select(db.stockMovements).get();
        expect(movementsAfter.length, movementsBefore.length);
        styles = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(styles.single.skus.single.onHandQuantity, 0);

        // Direct input submit => 15
        await tester.tap(inputFinder);
        await tester.enterText(inputFinder, '15');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(find.text('共 15 件'), findsOneWidget);
        styles = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(styles.single.skus.single.onHandQuantity, 15);

        // Empty input on blur reverts to 15 without crashing
        await tester.tap(inputFinder);
        await tester.enterText(inputFinder, '');
        // Blur by tapping search field
        await tester.tap(find.byKey(const Key('mobile_search_field')));
        await tester.pumpAndSettle();

        final textField = tester.widget<TextField>(inputFinder);
        expect(textField.controller?.text, '15');
        styles = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(styles.single.skus.single.onHandQuantity, 15);
      },
    );

    testWidgets(
      'supports space-tokenized cross-field search, clear button, and empty search state',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 15)),
        );

        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 8,
          note: '十三行三楼',
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '7200',
          color: '米白',
          size: 'L',
          quantity: 4,
          note: '沙河档口',
        );

        await _pumpMobileScreen(tester, service: service);

        final searchFinder = find.byKey(const Key('mobile_search_field'));
        await tester.enterText(searchFinder, '6112 十三行');
        await tester.pumpAndSettle();

        expect(find.text('6112'), findsOneWidget);
        expect(find.text('7200'), findsNothing);

        // No match -> empty search state
        await tester.enterText(searchFinder, '不存在的关键词');
        await tester.pumpAndSettle();
        expect(find.text('未找到匹配的库存记录'), findsOneWidget);

        // Clear search
        await tester.tap(find.byKey(const Key('mobile_search_clear_button')));
        await tester.pumpAndSettle();
        expect(find.text('6112'), findsOneWidget);
        expect(find.text('7200'), findsOneWidget);
      },
    );

    testWidgets(
      'register stock page validates input, supports save-and-continue preserving style/color/note, and shows merge toast on duplicate SKU',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 15)),
        );

        await _pumpMobileScreen(tester, service: service);

        await tester.tap(find.byKey(const Key('mobile_register_button')));
        await tester.pumpAndSettle();

        // Validation: empty itemCode
        await tester.tap(find.byKey(const Key('mobile_register_save_return')));
        await tester.pumpAndSettle();
        expect(find.text('货号不能为空'), findsOneWidget);

        // Fill all 5 fields and save & continue
        await tester.enterText(
          find.byKey(const Key('mobile_register_item_code_field')),
          '6112',
        );
        await tester.enterText(
          find.byKey(const Key('mobile_register_color_field')),
          '黑色',
        );
        await tester.enterText(
          find.byKey(const Key('mobile_register_size_field')),
          'M',
        );
        await tester.enterText(
          find.byKey(const Key('mobile_register_qty_field')),
          '4',
        );
        await tester.enterText(
          find.byKey(const Key('mobile_register_note_field')),
          '十三行档口',
        );

        await tester.tap(find.byKey(const Key('mobile_register_save_continue')));
        await tester.pumpAndSettle();

        // Preserves itemCode, color, note; clears size and qty; moves focus to size
        final itemCodeField = tester.widget<TextField>(
          find.byKey(const Key('mobile_register_item_code_field')),
        );
        final colorField = tester.widget<TextField>(
          find.byKey(const Key('mobile_register_color_field')),
        );
        final sizeField = tester.widget<TextField>(
          find.byKey(const Key('mobile_register_size_field')),
        );
        final qtyField = tester.widget<TextField>(
          find.byKey(const Key('mobile_register_qty_field')),
        );
        final noteField = tester.widget<TextField>(
          find.byKey(const Key('mobile_register_note_field')),
        );

        expect(itemCodeField.controller?.text, '6112');
        expect(colorField.controller?.text, '黑色');
        expect(noteField.controller?.text, '十三行档口');
        expect(sizeField.controller?.text, isEmpty);
        expect(qtyField.controller?.text, isEmpty);
        expect(sizeField.focusNode?.hasFocus, isTrue);

        // Register duplicate SKU (6112 / 黑色 / M) + 3 => merged to 7
        await tester.enterText(
          find.byKey(const Key('mobile_register_size_field')),
          'M',
        );
        await tester.enterText(
          find.byKey(const Key('mobile_register_qty_field')),
          '3',
        );
        await tester.tap(find.byKey(const Key('mobile_register_save_return')));
        await tester.pumpAndSettle();

        // Returned to main screen with merged toast and updated card
        expect(find.text('已合并累加至 7 件'), findsOneWidget);
        expect(find.text('6112'), findsOneWidget);
        expect(find.text('共 7 件'), findsOneWidget);
      },
    );

    testWidgets(
      'register stock page fills history suggestions and auto-loads existing style note',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 15)),
        );

        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '8801',
          color: '卡其',
          size: 'L',
          quantity: 6,
          note: '万佳三楼',
        );

        await _pumpMobileScreen(tester, service: service);

        await tester.tap(find.byKey(const Key('mobile_register_button')));
        await tester.pumpAndSettle();

        // Tap itemCode suggestion chip -> fills itemCode and auto-loads note
        await tester.tap(find.byKey(const Key('suggest_item_code_8801')));
        await tester.pumpAndSettle();

        final noteField = tester.widget<TextField>(
          find.byKey(const Key('mobile_register_note_field')),
        );
        expect(noteField.controller?.text, '万佳三楼');

        // Tap color suggestion chip & enter new size XL
        await tester.tap(find.byKey(const Key('suggest_color_卡其')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('mobile_register_size_field')),
          'XL',
        );
        await tester.enterText(
          find.byKey(const Key('mobile_register_qty_field')),
          '2',
        );
        await tester.tap(find.byKey(const Key('mobile_register_save_return')));
        await tester.pumpAndSettle();

        expect(find.text('共 8 件'), findsOneWidget);
        expect(find.text('卡其 · XL'), findsOneWidget);
      },
    );

    testWidgets(
      'supports editing style and SKU with normalized conflict interception, plus confirmed soft delete',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 15)),
        );

        final s1 = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A100',
          color: '黑色',
          size: 'M',
          quantity: 5,
        );
        final s1L = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A100',
          color: '黑色',
          size: 'L',
          quantity: 3,
        );
        final s2 = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'B200',
          color: '白色',
          size: 'S',
          quantity: 2,
        );

        await _pumpMobileScreen(tester, service: service);

        // 1. Normal mode Style overflow menu has only add & edit (no delete).
        await tester.tap(find.byKey(Key('mobile_style_menu_${s1.styleId}')));
        await tester.pumpAndSettle();
        expect(find.byKey(Key('mobile_style_add_${s1.styleId}')), findsOneWidget);
        expect(find.byKey(Key('mobile_style_edit_${s1.styleId}')), findsOneWidget);
        expect(
          find.byKey(Key('mobile_style_delete_${s1.styleId}')),
          findsNothing,
        );
        expect(find.text('删除整款'), findsNothing);

        // Edit style A100 -> conflict with B200 (case/whitespace normalized)
        await tester.tap(find.byKey(Key('mobile_style_edit_${s1.styleId}')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('edit_style_item_code_field')),
          ' b200 ',
        );
        await tester.tap(find.byKey(const Key('edit_style_save_button')));
        await tester.pumpAndSettle();

        expect(find.textContaining('当前仓库已存在货号'), findsOneWidget);

        // Now rename to A101 + note
        await tester.enterText(
          find.byKey(const Key('edit_style_item_code_field')),
          'A101',
        );
        await tester.enterText(
          find.byKey(const Key('edit_style_note_field')),
          '新备注',
        );
        await tester.tap(find.byKey(const Key('edit_style_save_button')));
        await tester.pumpAndSettle();

        expect(find.text('A101'), findsOneWidget);
        expect(find.text('新备注'), findsOneWidget);

        // 2. Tapping SKU label in normal mode opens Edit SKU dialog directly (no bottom sheet / delete option)
        await tester.tap(find.byKey(Key('mobile_sku_label_${s1L.skuId}')));
        await tester.pumpAndSettle();
        expect(find.text('删除规格'), findsNothing);
        expect(find.byKey(const Key('edit_sku_size_field')), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('edit_sku_size_field')),
          'm',
        );
        await tester.tap(find.byKey(const Key('edit_sku_save_button')));
        await tester.pumpAndSettle();

        expect(find.textContaining('已存在'), findsOneWidget);

        // Rename to XL
        await tester.enterText(
          find.byKey(const Key('edit_sku_size_field')),
          'XL',
        );
        await tester.tap(find.byKey(const Key('edit_sku_save_button')));
        await tester.pumpAndSettle();
        expect(find.text('黑色 · XL'), findsOneWidget);

        // 3. Enter delete mode: tapping SKU label does not open Edit SKU dialog
        await tester.tap(find.byKey(const Key('mobile_manage_mode_button')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(Key('mobile_sku_label_${s1L.skuId}')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('edit_sku_size_field')), findsNothing);

        // Soft delete single SKU with confirmation dialog in delete mode
        await tester.tap(
          find.byKey(Key('mobile_sku_delete_mode_btn_${s1L.skuId}')),
        );
        await tester.pumpAndSettle();
        expect(find.text('确认删除规格？'), findsOneWidget);

        await tester.tap(find.byKey(const Key('confirm_delete_button')));
        await tester.pumpAndSettle();
        expect(find.text('黑色 · XL'), findsNothing);
        expect(find.text('共 5 件'), findsOneWidget);

        // 4. Soft delete entire style B200 with confirmation dialog in delete mode
        await tester.tap(
          find.byKey(Key('mobile_style_delete_mode_btn_${s2.styleId}')),
        );
        await tester.pumpAndSettle();
        expect(find.text('确认删除整款？'), findsOneWidget);

        await tester.tap(find.byKey(const Key('confirm_delete_button')));
        await tester.pumpAndSettle();
        expect(find.text('B200'), findsNothing);
      },
    );

    testWidgets(
      'mobile settings page renames warehouses (blocking empty/duplicate), switches default warehouse, and exposes reserved sections',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 15)),
        );

        var backupTapped = false;

        await _pumpMobileScreen(
          tester,
          service: service,
          brightness: Brightness.dark,
          onBackupRestore: () => backupTapped = true,
        );

        // Open Settings via More menu
        await tester.tap(find.byKey(const Key('mobile_more_menu_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('mobile_menu_settings')));
        await tester.pumpAndSettle();

        expect(find.text('仓库管理'), findsOneWidget);
        expect(find.text('备份与恢复'), findsOneWidget);
        expect(find.text('关于'), findsOneWidget);

        // Reserved backup & restore hook
        await tester.tap(find.byKey(const Key('mobile_settings_backup_tile')));
        await tester.pumpAndSettle();
        expect(backupTapped, isTrue);

        // Rename Warehouse A -> empty blocked, duplicate blocked, valid succeeds
        await tester.tap(
          find.byKey(const Key('mobile_settings_rename_${WarehouseIds.warehouseA}')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('rename_warehouse_field')),
          '   ',
        );
        await tester.tap(find.byKey(const Key('rename_warehouse_save_button')));
        await tester.pumpAndSettle();
        expect(find.text('仓库名称不能为空'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('rename_warehouse_field')),
          '仓库 B',
        );
        await tester.tap(find.byKey(const Key('rename_warehouse_save_button')));
        await tester.pumpAndSettle();
        expect(find.textContaining('已存在同名仓库'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('rename_warehouse_field')),
          '合伙一仓',
        );
        await tester.tap(find.byKey(const Key('rename_warehouse_save_button')));
        await tester.pumpAndSettle();
        expect(find.text('合伙一仓'), findsOneWidget);

        // Set Warehouse B as default
        await tester.tap(
          find.byKey(const Key('mobile_settings_set_default_${WarehouseIds.warehouseB}')),
        );
        await tester.pumpAndSettle();

        // Pop back to main screen -> renamed warehouse reflects immediately
        await tester.tap(find.byKey(const Key('mobile_settings_back_button')));
        await tester.pumpAndSettle();

        expect(find.text('合伙一仓'), findsOneWidget);

        final warehouses = await service.listWarehouses();
        final wB = warehouses.firstWhere((w) => w.id == WarehouseIds.warehouseB);
        expect(wB.isDefault, 1);
      },
    );

    testWidgets(
      'register stock page switches target warehouse, modifies auto-loaded note, and restores soft-deleted SKU',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 15)),
        );

        final seeded = await service.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: '9001',
          color: '米白',
          size: 'S',
          quantity: 4,
          note: '旧档口备注',
        );
        await service.softDeleteSku(seeded.skuId);

        await _pumpMobileScreen(tester, service: service);

        // Open RegisterStockPage (defaults to Warehouse A) and switch to Warehouse B
        await tester.tap(find.byKey(const Key('mobile_register_button')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('mobile_register_warehouse_${WarehouseIds.warehouseB}')),
        );
        await tester.pumpAndSettle();

        // Enter existing itemCode 9001 -> auto-loads old note, then edit note
        await tester.enterText(
          find.byKey(const Key('mobile_register_item_code_field')),
          '9001',
        );
        await tester.pumpAndSettle();
        final noteFinder = find.byKey(const Key('mobile_register_note_field'));
        expect(tester.widget<TextField>(noteFinder).controller?.text, '旧档口备注');

        await tester.enterText(noteFinder, '新档口备注');
        await tester.enterText(
          find.byKey(const Key('mobile_register_color_field')),
          '米白',
        );
        await tester.enterText(
          find.byKey(const Key('mobile_register_size_field')),
          'S',
        );
        await tester.enterText(
          find.byKey(const Key('mobile_register_qty_field')),
          '9',
        );

        await tester.tap(find.byKey(const Key('mobile_register_save_return')));
        await tester.pumpAndSettle();

        // Main screen switched to Warehouse B, SKU restored with qty 9 and updated note
        expect(find.text('仓库 B'), findsOneWidget);
        expect(find.text('9001'), findsOneWidget);
        expect(find.text('新档口备注'), findsOneWidget);
        expect(find.text('米白 · S'), findsOneWidget);
        expect(find.text('共 9 件'), findsOneWidget);
      },
    );

    group('multi-warehouse creation & overflow-safe switcher', () {
      testWidgets(
        'adds a warehouse from Settings -> Warehouse Management with duplicate validation',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: FakeClock(DateTime.utc(2026, 12, 15)),
          );

          await _pumpMobileScreen(tester, service: service);

          // Open Settings from more menu
          await tester.tap(find.byKey(const Key('mobile_more_menu_button')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('设置'));
          await tester.pumpAndSettle();

          // Tap "+ 新增仓库" in Warehouse Management
          await tester.tap(
            find.byKey(const Key('mobile_settings_add_warehouse_button')),
          );
          await tester.pumpAndSettle();

          // Blank name shows localized validation error
          await tester.tap(
            find.byKey(const Key('create_warehouse_save_button')),
          );
          await tester.pumpAndSettle();
          expect(find.text('仓库名称不能为空'), findsOneWidget);

          // Duplicate name shows localized conflict error
          await tester.enterText(
            find.byKey(const Key('create_warehouse_field')),
            '仓库 a',
          );
          await tester.tap(
            find.byKey(const Key('create_warehouse_save_button')),
          );
          await tester.pumpAndSettle();
          expect(find.text('已存在同名仓库「仓库 a」'), findsOneWidget);

          // Valid name succeeds and appears in Settings list
          await tester.enterText(
            find.byKey(const Key('create_warehouse_field')),
            '广州十三行仓',
          );
          await tester.tap(
            find.byKey(const Key('create_warehouse_save_button')),
          );
          await tester.pumpAndSettle();

          expect(find.text('广州十三行仓'), findsOneWidget);

          // Return to main screen and verify new warehouse is in switcher
          await tester.tap(find.byKey(const Key('mobile_settings_back_button')));
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('mobile_warehouse_switcher')));
          await tester.pumpAndSettle();
          expect(find.text('广州十三行仓'), findsOneWidget);
        },
      );

      testWidgets(
        'adds a warehouse from main-screen switcher sheet and scrolls cleanly with 8+ warehouses',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: FakeClock(DateTime.utc(2026, 12, 15)),
          );

          for (var i = 1; i <= 7; i++) {
            await service.createWarehouse(name: '分仓 $i');
          }

          await _pumpMobileScreen(
            tester,
            service: service,
            surfaceSize: const Size(360, 640),
          );

          // Open switcher sheet with 9 warehouses on a small phone screen
          await tester.tap(find.byKey(const Key('mobile_warehouse_switcher')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Scroll to reach the last warehouse and verify add button is reachable
          await tester.scrollUntilVisible(
            find.text('分仓 7'),
            200,
            scrollable: find.descendant(
              of: find.byKey(const Key('warehouse_sheet_list')),
              matching: find.byType(Scrollable),
            ),
          );
          expect(find.text('分仓 7'), findsOneWidget);
          expect(
            find.byKey(const Key('warehouse_sheet_add_button')),
            findsOneWidget,
          );

          // Tap "+ 新增仓库" shortcut from the switcher sheet
          await tester.tap(find.byKey(const Key('warehouse_sheet_add_button')));
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const Key('create_warehouse_field')),
            '退货专仓',
          );
          await tester.tap(
            find.byKey(const Key('create_warehouse_save_button')),
          );
          await tester.pumpAndSettle();

          // Main screen switches to newly created warehouse
          expect(find.text('退货专仓'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    });
  });

  group('MobileInventoryScreen delete mode', () {
    testWidgets(
      'toggles top-bar manage/done button and shows a red text-only banner without any exit button',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 15)),
        );

        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 5,
        );

        await _pumpMobileScreen(tester, service: service);

        final toggleButton = find.byKey(const Key('mobile_manage_mode_button'));
        final bannerFinder = find.byKey(const Key('mobile_delete_mode_banner'));

        // Normal mode: top bar shows "管理", no delete-mode banner
        expect(toggleButton, findsOneWidget);
        expect(
          find.descendant(of: toggleButton, matching: find.text('管理')),
          findsOneWidget,
        );
        expect(bannerFinder, findsNothing);

        // Enter delete mode
        await tester.tap(toggleButton);
        await tester.pumpAndSettle();

        expect(
          find.descendant(of: toggleButton, matching: find.text('完成')),
          findsOneWidget,
        );
        expect(bannerFinder, findsOneWidget);

        // Banner is text-only: no "退出" text and no buttons inside the banner
        expect(
          find.descendant(of: bannerFinder, matching: find.textContaining('退出')),
          findsNothing,
        );
        expect(
          find.descendant(of: bannerFinder, matching: find.byType(TextButton)),
          findsNothing,
        );
        expect(
          find.descendant(of: bannerFinder, matching: find.byType(IconButton)),
          findsNothing,
        );
        expect(
          find.descendant(of: bannerFinder, matching: find.byType(FilledButton)),
          findsNothing,
        );
        expect(
          find.descendant(of: bannerFinder, matching: find.byType(OutlinedButton)),
          findsNothing,
        );

        // Exit delete mode via "完成"
        await tester.tap(toggleButton);
        await tester.pumpAndSettle();

        expect(
          find.descendant(of: toggleButton, matching: find.text('管理')),
          findsOneWidget,
        );
        expect(bannerFinder, findsNothing);
      },
    );

    testWidgets(
      'shows style and SKU delete buttons in delete mode with secondary confirmation (cancel preserves data, confirm soft deletes) and restores steppers on exit',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 15)),
        );

        final s1M = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 5,
        );
        final s1L = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'L',
          quantity: 3,
        );
        final s2 = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '7200',
          color: '米白',
          size: 'S',
          quantity: 4,
        );

        await _pumpMobileScreen(tester, service: service);

        // Normal mode: steppers visible, delete-mode buttons hidden
        expect(find.byKey(Key('mobile_sku_dec_${s1M.skuId}')), findsOneWidget);
        expect(
          find.byKey(Key('mobile_sku_qty_input_${s1M.skuId}')),
          findsOneWidget,
        );
        expect(find.byKey(Key('mobile_sku_inc_${s1M.skuId}')), findsOneWidget);
        expect(
          find.byKey(Key('mobile_style_delete_mode_btn_${s1M.styleId}')),
          findsNothing,
        );
        expect(
          find.byKey(Key('mobile_sku_delete_mode_btn_${s1M.skuId}')),
          findsNothing,
        );

        // Enter delete mode
        await tester.tap(find.byKey(const Key('mobile_manage_mode_button')));
        await tester.pumpAndSettle();

        // Steppers replaced by "删除", Style headers show "删款"
        expect(find.byKey(Key('mobile_sku_dec_${s1M.skuId}')), findsNothing);
        expect(
          find.byKey(Key('mobile_sku_qty_input_${s1M.skuId}')),
          findsNothing,
        );
        expect(find.byKey(Key('mobile_sku_inc_${s1M.skuId}')), findsNothing);

        final style1DeleteBtn =
            find.byKey(Key('mobile_style_delete_mode_btn_${s1M.styleId}'));
        final style2DeleteBtn =
            find.byKey(Key('mobile_style_delete_mode_btn_${s2.styleId}'));
        final sku1MDeleteBtn =
            find.byKey(Key('mobile_sku_delete_mode_btn_${s1M.skuId}'));
        final sku1LDeleteBtn =
            find.byKey(Key('mobile_sku_delete_mode_btn_${s1L.skuId}'));

        expect(style1DeleteBtn, findsOneWidget);
        expect(style2DeleteBtn, findsOneWidget);
        expect(
          find.descendant(of: style1DeleteBtn, matching: find.text('删款')),
          findsOneWidget,
        );
        expect(sku1MDeleteBtn, findsOneWidget);
        expect(sku1LDeleteBtn, findsOneWidget);
        expect(
          find.descendant(of: sku1MDeleteBtn, matching: find.text('删除')),
          findsOneWidget,
        );

        // 1. Tap SKU "删除" -> cancel keeps data unchanged
        await tester.tap(sku1MDeleteBtn);
        await tester.pumpAndSettle();
        expect(find.text('确认删除规格？'), findsOneWidget);
        expect(find.textContaining('黑色 · M'), findsAtLeastNWidgets(1));

        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(find.text('黑色 · M'), findsOneWidget);
        var styles = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(
          styles.firstWhere((d) => d.style.id == s1M.styleId).skus.length,
          2,
        );

        // 2. Tap SKU "删除" -> confirm soft deletes SKU
        await tester.tap(sku1MDeleteBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm_delete_button')));
        await tester.pumpAndSettle();

        expect(find.text('黑色 · M'), findsNothing);
        expect(find.text('黑色 · L'), findsOneWidget);
        styles = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(
          styles.firstWhere((d) => d.style.id == s1M.styleId).skus.single.sku.id,
          s1L.skuId,
        );

        // 3. Tap Style "删款" -> cancel keeps Style intact
        await tester.tap(style1DeleteBtn);
        await tester.pumpAndSettle();
        expect(find.text('确认删除整款？'), findsOneWidget);
        expect(find.textContaining('6112'), findsAtLeastNWidgets(1));

        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(find.text('6112'), findsOneWidget);

        // 4. Tap Style "删款" -> confirm soft deletes Style
        await tester.tap(style1DeleteBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm_delete_button')));
        await tester.pumpAndSettle();

        expect(find.text('6112'), findsNothing);
        expect(find.text('7200'), findsOneWidget);
        styles = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(styles.map((d) => d.style.itemCode), ['7200']);

        // 5. Tap "完成" -> restores normal quantity steppers on remaining SKU
        await tester.tap(find.byKey(const Key('mobile_manage_mode_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(Key('mobile_sku_dec_${s2.skuId}')), findsOneWidget);
        expect(
          find.byKey(Key('mobile_sku_qty_input_${s2.skuId}')),
          findsOneWidget,
        );
        expect(find.byKey(Key('mobile_sku_inc_${s2.skuId}')), findsOneWidget);
        expect(
          find.byKey(Key('mobile_sku_delete_mode_btn_${s2.skuId}')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'automatically exits delete mode and restores normal steppers when switching warehouses',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 15)),
        );

        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A100',
          color: '黑色',
          size: 'M',
          quantity: 5,
        );
        final wBSku = await service.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: 'B200',
          color: '白色',
          size: 'L',
          quantity: 6,
        );

        await _pumpMobileScreen(tester, service: service);

        // Enter delete mode in Warehouse A
        final toggleButton = find.byKey(const Key('mobile_manage_mode_button'));
        await tester.tap(toggleButton);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('mobile_delete_mode_banner')), findsOneWidget);

        // Switch to Warehouse B
        await tester.tap(find.byKey(const Key('mobile_warehouse_switcher')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('warehouse_sheet_item_${WarehouseIds.warehouseB}')),
        );
        await tester.pumpAndSettle();

        // Delete mode exited automatically, normal steppers restored in Warehouse B
        expect(
          find.descendant(of: toggleButton, matching: find.text('管理')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('mobile_delete_mode_banner')), findsNothing);
        expect(find.byKey(Key('mobile_sku_dec_${wBSku.skuId}')), findsOneWidget);
        expect(
          find.byKey(Key('mobile_sku_qty_input_${wBSku.skuId}')),
          findsOneWidget,
        );
        expect(find.byKey(Key('mobile_sku_inc_${wBSku.skuId}')), findsOneWidget);
        expect(
          find.byKey(Key('mobile_sku_delete_mode_btn_${wBSku.skuId}')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'automatically exits delete mode when creating a new warehouse or switching away from a deleted warehouse',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 15)),
        );

        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A100',
          color: '黑色',
          size: 'M',
          quantity: 5,
        );

        await _pumpMobileScreen(tester, service: service);

        final toggleButton = find.byKey(const Key('mobile_manage_mode_button'));
        final bannerFinder = find.byKey(const Key('mobile_delete_mode_banner'));

        // 1. Enter delete mode, then create & switch to a new warehouse via switcher sheet.
        await tester.tap(toggleButton);
        await tester.pumpAndSettle();
        expect(bannerFinder, findsOneWidget);

        await tester.tap(find.byKey(const Key('mobile_warehouse_switcher')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('warehouse_sheet_add_button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('create_warehouse_field')),
          '临时分仓',
        );
        await tester.tap(find.byKey(const Key('create_warehouse_save_button')));
        await tester.pumpAndSettle();

        expect(find.text('临时分仓'), findsOneWidget);
        expect(bannerFinder, findsNothing);
        expect(
          find.descendant(of: toggleButton, matching: find.text('管理')),
          findsOneWidget,
        );

        // 2. Re-enter delete mode in '临时分仓', then delete it in Settings and return.
        await tester.tap(toggleButton);
        await tester.pumpAndSettle();
        expect(bannerFinder, findsOneWidget);

        final createdWarehouse = (await service.listWarehouses())
            .firstWhere((w) => w.name == '临时分仓');

        await tester.tap(find.byKey(const Key('mobile_more_menu_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('设置'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(Key('mobile_settings_delete_${createdWarehouse.id}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm_delete_button')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('mobile_settings_back_button')));
        await tester.pumpAndSettle();

        // Switched back to default Warehouse A and exited delete mode.
        expect(find.text('仓库 A'), findsOneWidget);
        expect(bannerFinder, findsNothing);
        expect(
          find.descendant(of: toggleButton, matching: find.text('管理')),
          findsOneWidget,
        );
      },
    );
  });

  group('MobileInventoryScreen — warehouse soft delete', () {
    testWidgets(
      'deletes non-empty Default Warehouse with impact summary confirmation, disables delete on last remaining Warehouse, and auto-switches main view',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 15)),
        );

        // Seed 2 Styles totaling 15 pieces in Default Warehouse A, and 1 Style in Warehouse B.
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A100',
          color: '黑色',
          size: 'M',
          quantity: 10,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A200',
          color: '白色',
          size: 'L',
          quantity: 5,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: 'B900',
          color: '红色',
          size: 'S',
          quantity: 7,
        );

        await _pumpMobileScreen(tester, service: service);
        expect(find.text('仓库 A'), findsOneWidget);
        expect(find.text('A100'), findsOneWidget);

        // Open Settings via more menu.
        await tester.tap(find.byKey(const Key('mobile_more_menu_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('设置'));
        await tester.pumpAndSettle();

        // Tap delete button on Default Warehouse A.
        final deleteABtn = find.byKey(
          const Key('mobile_settings_delete_${WarehouseIds.warehouseA}'),
        );
        expect(deleteABtn, findsOneWidget);
        await tester.tap(deleteABtn);
        await tester.pumpAndSettle();

        // Secondary confirmation dialog explicitly shows Style count (2) and On-Hand Quantity (15).
        expect(find.text('确认删除仓库？'), findsOneWidget);
        expect(find.textContaining('2 个货号'), findsOneWidget);
        expect(find.textContaining('15 件'), findsOneWidget);

        // Confirm delete.
        await tester.tap(find.byKey(const Key('confirm_delete_button')));
        await tester.pumpAndSettle();

        // Warehouse A is gone; Warehouse B is now Default and its delete button is disabled.
        expect(find.text('仓库 A'), findsNothing);
        expect(find.text('仓库 B'), findsOneWidget);
        final deleteBBtn = find.byKey(
          const Key('mobile_settings_delete_${WarehouseIds.warehouseB}'),
        );
        expect(deleteBBtn, findsOneWidget);
        expect(tester.widget<IconButton>(deleteBBtn).onPressed, isNull);

        // Pop back to main screen -> automatically switches to Warehouse B and shows B900.
        await tester.tap(find.byKey(const Key('mobile_settings_back_button')));
        await tester.pumpAndSettle();

        expect(find.text('仓库 B'), findsOneWidget);
        expect(find.text('B900'), findsOneWidget);
        expect(find.text('A100'), findsNothing);
      },
    );
  });

  group('MobileInventoryScreen top-bar one-tap LAN sync and overflow entry',
      () {
    HttpOverrides? previousHttpOverrides;

    setUp(() {
      previousHttpOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
    });

    tearDown(() {
      HttpOverrides.global = previousHttpOverrides;
    });

    testWidgets(
      'unpaired Android tapping top-bar sync icon opens LanSyncPage directly',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final clock = FakeClock(DateTime.utc(2026, 12, 15));
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: clock,
        );
        final lanSyncService = LanSyncService(
          db: db,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/unpaired_peers.json',
            platformIO: _InMemoryPeerIO(),
          ),
          clock: clock,
          discoveryTransport: _NoopDiscoveryTransport(),
        );
        addTearDown(lanSyncService.dispose);

        await _pumpMobileScreen(
          tester,
          service: service,
          lanSyncService: lanSyncService,
        );

        await tester.tap(find.byKey(const Key('mobile_lan_sync_button')));
        await tester.pumpAndSettle();

        expect(find.byType(LanSyncPage), findsOneWidget);
      },
    );

    testWidgets(
      'paired Android tapping top-bar sync icon directly triggers one-tap sync, refreshes inventory, and shows completion toast',
      (tester) async {
        final clockHost = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final clockClient = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final dbHost = createInMemoryTestDatabase(
          deviceId: 'host-pc-1',
          clock: clockHost,
        );
        final dbClient = createInMemoryTestDatabase(
          deviceId: kTestDeviceId,
          clock: clockClient,
        );
        addTearDown(dbHost.close);
        addTearDown(dbClient.close);
        await dbHost.listWarehouses();
        await dbClient.listWarehouses();

        final inventoryHost = InventoryService(
          db: dbHost,
          deviceId: 'host-pc-1',
          clock: clockHost,
        );
        final inventoryClient = InventoryService(
          db: dbClient,
          deviceId: kTestDeviceId,
          clock: clockClient,
        );

        final hostSync = LanSyncService(
          db: dbHost,
          deviceId: 'host-pc-1',
          deviceName: 'Windows-PC',
          peerStore: SyncPeerStore(
            filePath: '/mem/host_peers.json',
            platformIO: _InMemoryPeerIO(),
          ),
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: _NoopDiscoveryTransport(),
        );
        final clientSync = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/client_peers.json',
            platformIO: _InMemoryPeerIO(),
          ),
          clock: clockClient,
          discoveryTransport: _NoopDiscoveryTransport(),
        );
        addTearDown(hostSync.dispose);
        addTearDown(clientSync.dispose);

        // Pair once beforehand so Android has a remembered peer.
        final session = await tester.runAsync(() => hostSync.startHost());
        await tester.runAsync(
          () => clientSync.syncWithPairCode(
            host: session!.host,
            port: session.port,
            pairCode: session.pairCode,
          ),
        );

        // Pump screen first so any initial launch auto-sync finishes with 0 changes.
        await _pumpMobileScreen(
          tester,
          service: inventoryClient,
          clock: clockClient,
          lanSyncService: clientSync,
        );
        await _drainRealAsync(tester);

        // Add new stock on host after launch.
        clockHost.advance(const Duration(minutes: 1));
        await inventoryHost.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'SYNC-888',
          color: '黑色',
          size: 'L',
          quantity: 14,
        );
        expect(find.text('SYNC-888'), findsNothing);

        // Tap top-bar sync icon -> directly syncs without opening LanSyncPage.
        await tester.runAsync(() async {
          await tester.tap(find.byKey(const Key('mobile_lan_sync_button')));
          final deadline = DateTime.now().add(const Duration(seconds: 4));
          while (find.text('SYNC-888').evaluate().isEmpty &&
              DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
        });
        await tester.pumpAndSettle();

        expect(find.byType(LanSyncPage), findsNothing);
        expect(find.text('SYNC-888'), findsOneWidget);
        expect(find.textContaining('同步完成：发送'), findsOneWidget);
      },
    );

    testWidgets(
      'paired Android one-tap sync failure shows localized error with quick action to open LanSyncPage',
      (tester) async {
        final clockHost = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final clockClient = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final dbHost = createInMemoryTestDatabase(
          deviceId: 'host-pc-err',
          clock: clockHost,
        );
        final dbClient = createInMemoryTestDatabase(
          deviceId: kTestDeviceId,
          clock: clockClient,
        );
        addTearDown(dbHost.close);
        addTearDown(dbClient.close);
        await dbHost.listWarehouses();
        await dbClient.listWarehouses();

        final inventoryClient = InventoryService(
          db: dbClient,
          deviceId: kTestDeviceId,
          clock: clockClient,
        );

        final hostSync = LanSyncService(
          db: dbHost,
          deviceId: 'host-pc-err',
          deviceName: 'Windows-PC',
          peerStore: SyncPeerStore(
            filePath: '/mem/host_err_peers.json',
            platformIO: _InMemoryPeerIO(),
          ),
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: _NoopDiscoveryTransport(),
        );
        final clientSync = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/client_err_peers.json',
            platformIO: _InMemoryPeerIO(),
          ),
          clock: clockClient,
          discoveryTransport: _NoopDiscoveryTransport(),
          discoveryTimeout: const Duration(milliseconds: 100),
        );
        addTearDown(hostSync.dispose);
        addTearDown(clientSync.dispose);

        // Pair once, then stop host so reconnect fails cleanly.
        final session = await tester.runAsync(() => hostSync.startHost());
        await tester.runAsync(
          () => clientSync.syncWithPairCode(
            host: session!.host,
            port: session.port,
            pairCode: session.pairCode,
          ),
        );
        await tester.runAsync(() => hostSync.stopHost());

        await _pumpMobileScreen(
          tester,
          service: inventoryClient,
          clock: clockClient,
          lanSyncService: clientSync,
        );
        // Let the silent launch auto-sync finish its unreachable-host attempt first.
        await _drainRealAsync(
          tester,
          duration: const Duration(milliseconds: 2600),
        );

        await tester.runAsync(() async {
          await tester.tap(find.byKey(const Key('mobile_lan_sync_button')));
          final deadline = DateTime.now().add(const Duration(seconds: 4));
          while (find.text('打开同步页').evaluate().isEmpty &&
              DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
        });
        await tester.pumpAndSettle();

        expect(find.textContaining('无法连接到对方同步服务'), findsOneWidget);
        expect(find.text('打开同步页'), findsOneWidget);

        // Tapping the quick action opens the full LanSyncPage.
        await tester.tap(find.text('打开同步页'));
        await tester.pumpAndSettle();
        expect(find.byType(LanSyncPage), findsOneWidget);
      },
    );

    testWidgets(
      'overflow menu includes "局域网同步管理" to open LanSyncPage at any time',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final clock = FakeClock(DateTime.utc(2026, 12, 15));
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: clock,
        );
        final lanSyncService = LanSyncService(
          db: db,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/menu_peers.json',
            platformIO: _InMemoryPeerIO(),
          ),
          clock: clock,
          discoveryTransport: _NoopDiscoveryTransport(),
        );
        addTearDown(lanSyncService.dispose);

        await _pumpMobileScreen(
          tester,
          service: service,
          lanSyncService: lanSyncService,
        );

        await tester.tap(find.byKey(const Key('mobile_more_menu_button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('mobile_menu_lan_sync_management')),
          findsOneWidget,
        );
        expect(find.text('局域网同步管理'), findsOneWidget);

        await tester.tap(find.text('局域网同步管理'));
        await tester.pumpAndSettle();

        expect(find.byType(LanSyncPage), findsOneWidget);
      },
    );
  });

  group('MobileInventoryScreen silent launch and resume auto-sync', () {
    HttpOverrides? previousHttpOverrides;

    setUp(() {
      previousHttpOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
    });

    tearDown(() {
      HttpOverrides.global = previousHttpOverrides;
    });

    testWidgets(
      'auto-syncs silently on launch and on resume when paired, refreshes warehouses & inventory with subtle toast when receivedCount > 0, and stays quiet when receivedCount == 0',
      (tester) async {
        final clockHost = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final clockClient = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final dbHost = createInMemoryTestDatabase(
          deviceId: 'host-auto-1',
          clock: clockHost,
        );
        final dbClient = createInMemoryTestDatabase(
          deviceId: kTestDeviceId,
          clock: clockClient,
        );
        addTearDown(dbHost.close);
        addTearDown(dbClient.close);
        await dbHost.listWarehouses();
        await dbClient.listWarehouses();

        final inventoryHost = InventoryService(
          db: dbHost,
          deviceId: 'host-auto-1',
          clock: clockHost,
        );
        final inventoryClient = InventoryService(
          db: dbClient,
          deviceId: kTestDeviceId,
          clock: clockClient,
        );

        final hostSync = LanSyncService(
          db: dbHost,
          deviceId: 'host-auto-1',
          deviceName: 'Windows-PC',
          peerStore: SyncPeerStore(
            filePath: '/mem/auto_host_peers.json',
            platformIO: _InMemoryPeerIO(),
          ),
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: _NoopDiscoveryTransport(),
        );
        final clientSync = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/auto_client_peers.json',
            platformIO: _InMemoryPeerIO(),
          ),
          clock: clockClient,
          discoveryTransport: _NoopDiscoveryTransport(),
        );
        addTearDown(hostSync.dispose);
        addTearDown(clientSync.dispose);

        // Pair once beforehand.
        final session = await tester.runAsync(() => hostSync.startHost());
        await tester.runAsync(
          () => clientSync.syncWithPairCode(
            host: session!.host,
            port: session.port,
            pairCode: session.pairCode,
          ),
        );

        // Add stock and a new Warehouse on Windows before Android launches.
        clockHost.advance(const Duration(minutes: 1));
        await inventoryHost.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'LAUNCH-101',
          color: '黑色',
          size: 'M',
          quantity: 6,
        );
        await inventoryHost.createWarehouse(name: '桌面新建仓');

        await _pumpMobileScreen(
          tester,
          service: inventoryClient,
          clock: clockClient,
          lanSyncService: clientSync,
        );

        // Wait for silent launch auto-sync to complete.
        final launchDeadline = DateTime.now().add(const Duration(seconds: 4));
        while (find.text('LAUNCH-101').evaluate().isEmpty &&
            DateTime.now().isBefore(launchDeadline)) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(find.byType(LanSyncPage), findsNothing);
        expect(find.text('LAUNCH-101'), findsOneWidget);
        expect(find.text('已自动同步来自 Windows-PC 的更新'), findsOneWidget);

        // Verify newly synced Warehouse appears in switcher sheet.
        await tester.tap(find.byKey(const Key('mobile_warehouse_switcher')));
        await tester.pumpAndSettle();
        expect(find.text('桌面新建仓'), findsOneWidget);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        // Let the top toast auto-dismiss (1.5s) before testing resume with zero changes.
        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(find.textContaining('已自动同步来自'), findsNothing);

        // Resume after cooldown with no new host changes -> receivedCount == 0 -> no toast.
        clockClient.advance(const Duration(seconds: 10));
        _simulateAppResume(tester);
        await _drainRealAsync(tester);
        expect(find.textContaining('已自动同步来自'), findsNothing);

        // Add another Style on Windows, advance past cooldown, and resume -> pulls live with toast.
        clockHost.advance(const Duration(minutes: 2));
        await inventoryHost.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'RESUME-202',
          color: '米白',
          size: 'L',
          quantity: 11,
        );
        clockClient.advance(const Duration(seconds: 10));
        _simulateAppResume(tester);

        final resumeDeadline = DateTime.now().add(const Duration(seconds: 4));
        while (find.text('RESUME-202').evaluate().isEmpty &&
            DateTime.now().isBefore(resumeDeadline)) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(find.text('RESUME-202'), findsOneWidget);
        expect(find.text('已自动同步来自 Windows-PC 的更新'), findsOneWidget);
      },
    );

    testWidgets(
      'throttles repeated resumes within cooldown window while manual one-tap sync still runs immediately',
      (tester) async {
        final clockHost = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final clockClient = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final dbHost = createInMemoryTestDatabase(
          deviceId: 'host-cooldown-1',
          clock: clockHost,
        );
        final dbClient = createInMemoryTestDatabase(
          deviceId: kTestDeviceId,
          clock: clockClient,
        );
        addTearDown(dbHost.close);
        addTearDown(dbClient.close);
        await dbHost.listWarehouses();
        await dbClient.listWarehouses();

        final inventoryHost = InventoryService(
          db: dbHost,
          deviceId: 'host-cooldown-1',
          clock: clockHost,
        );
        final inventoryClient = InventoryService(
          db: dbClient,
          deviceId: kTestDeviceId,
          clock: clockClient,
        );

        final hostSync = LanSyncService(
          db: dbHost,
          deviceId: 'host-cooldown-1',
          deviceName: 'Windows-PC',
          peerStore: SyncPeerStore(
            filePath: '/mem/cooldown_host_peers.json',
            platformIO: _InMemoryPeerIO(),
          ),
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: _NoopDiscoveryTransport(),
        );
        final clientSync = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/cooldown_client_peers.json',
            platformIO: _InMemoryPeerIO(),
          ),
          clock: clockClient,
          discoveryTransport: _NoopDiscoveryTransport(),
        );
        addTearDown(hostSync.dispose);
        addTearDown(clientSync.dispose);

        final session = await tester.runAsync(() => hostSync.startHost());
        await tester.runAsync(
          () => clientSync.syncWithPairCode(
            host: session!.host,
            port: session.port,
            pairCode: session.pairCode,
          ),
        );

        await _pumpMobileScreen(
          tester,
          service: inventoryClient,
          clock: clockClient,
          lanSyncService: clientSync,
        );
        await _drainRealAsync(tester);

        // Add new stock on host and resume within 2 seconds (< 5s cooldown).
        clockHost.advance(const Duration(minutes: 1));
        await inventoryHost.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'COOLDOWN-303',
          color: '卡其',
          size: 'XL',
          quantity: 7,
        );
        clockClient.advance(const Duration(seconds: 2));
        _simulateAppResume(tester);
        await _drainRealAsync(tester);

        // Throttled by cooldown: not synced automatically yet.
        expect(find.text('COOLDOWN-303'), findsNothing);

        // Manual one-tap sync bypasses cooldown immediately.
        await tester.runAsync(() async {
          await tester.tap(find.byKey(const Key('mobile_lan_sync_button')));
          final deadline = DateTime.now().add(const Duration(seconds: 4));
          while (find.text('COOLDOWN-303').evaluate().isEmpty &&
              DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
        });
        await tester.pumpAndSettle();

        expect(find.text('COOLDOWN-303'), findsOneWidget);
        expect(find.textContaining('同步完成：发送'), findsOneWidget);
      },
    );

    testWidgets(
      'fails completely silently on launch and resume when remembered host is unreachable, and skips when unpaired',
      (tester) async {
        final clockHost = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final clockClient = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final dbHost = createInMemoryTestDatabase(
          deviceId: 'host-offline-1',
          clock: clockHost,
        );
        final dbClient = createInMemoryTestDatabase(
          deviceId: kTestDeviceId,
          clock: clockClient,
        );
        addTearDown(dbHost.close);
        addTearDown(dbClient.close);
        await dbHost.listWarehouses();
        await dbClient.listWarehouses();

        final inventoryClient = InventoryService(
          db: dbClient,
          deviceId: kTestDeviceId,
          clock: clockClient,
        );

        final hostSync = LanSyncService(
          db: dbHost,
          deviceId: 'host-offline-1',
          deviceName: 'Windows-PC',
          peerStore: SyncPeerStore(
            filePath: '/mem/offline_host_peers.json',
            platformIO: _InMemoryPeerIO(),
          ),
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: _NoopDiscoveryTransport(),
        );
        final clientSync = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/offline_client_peers.json',
            platformIO: _InMemoryPeerIO(),
          ),
          clock: clockClient,
          discoveryTransport: _NoopDiscoveryTransport(),
          discoveryTimeout: const Duration(milliseconds: 100),
        );
        addTearDown(hostSync.dispose);
        addTearDown(clientSync.dispose);

        // Pair once, then stop host so it is unreachable.
        final session = await tester.runAsync(() => hostSync.startHost());
        await tester.runAsync(
          () => clientSync.syncWithPairCode(
            host: session!.host,
            port: session.port,
            pairCode: session.pairCode,
          ),
        );
        await tester.runAsync(() => hostSync.stopHost());

        await _pumpMobileScreen(
          tester,
          service: inventoryClient,
          clock: clockClient,
          lanSyncService: clientSync,
        );
        await _drainRealAsync(
          tester,
          duration: const Duration(milliseconds: 2600),
        );

        expect(find.byType(LanSyncPage), findsNothing);
        expect(find.textContaining('无法连接到对方同步服务'), findsNothing);
        expect(find.text('打开同步页'), findsNothing);

        // Resume after cooldown -> still completely silent.
        clockClient.advance(const Duration(seconds: 10));
        _simulateAppResume(tester);
        await _drainRealAsync(
          tester,
          duration: const Duration(milliseconds: 2600),
        );

        expect(find.byType(LanSyncPage), findsNothing);
        expect(find.textContaining('无法连接到对方同步服务'), findsNothing);
        expect(find.text('打开同步页'), findsNothing);
      },
    );

    testWidgets(
      'skips auto-sync on launch and resume when unpaired without opening LanSyncPage',
      (tester) async {
        final clock = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final db = createInMemoryTestDatabase(clock: clock);
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: clock,
        );
        final lanSyncService = LanSyncService(
          db: db,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/unpaired_auto_peers.json',
            platformIO: _InMemoryPeerIO(),
          ),
          clock: clock,
          discoveryTransport: _NoopDiscoveryTransport(),
        );
        addTearDown(lanSyncService.dispose);

        await _pumpMobileScreen(
          tester,
          service: service,
          clock: clock,
          lanSyncService: lanSyncService,
        );

        clock.advance(const Duration(seconds: 10));
        _simulateAppResume(tester);
        await tester.pumpAndSettle();

        expect(find.byType(LanSyncPage), findsNothing);
        expect(find.textContaining('已自动同步来自'), findsNothing);
        expect(find.textContaining('无法连接到对方同步服务'), findsNothing);
      },
    );
  });
}

class _InMemoryPeerIO extends FakePlatformIO {
  final Map<String, String> _files = {};

  @override
  Future<bool> fileExists(String path) async => _files.containsKey(path);

  @override
  Future<void> ensureDirectory(String path) async {}

  @override
  Future<bool> isDirectoryWritable(String path) async => true;

  @override
  Future<String?> readTextFile(String path) async => _files[path];

  @override
  Future<void> writeTextFileAtomic(String path, String content) async {
    _files[path] = content;
  }
}

class _NoopDiscoveryTransport implements LanDiscoveryTransport {
  @override
  Future<void> startResponder({required LanDiscoveryHostInfo hostInfo}) async {}

  @override
  Future<void> stopResponder() async {}

  @override
  Future<LanDiscoveryAnnouncement?> discoverPeer({
    required String targetDeviceId,
    required Duration timeout,
  }) async {
    return null;
  }
}
