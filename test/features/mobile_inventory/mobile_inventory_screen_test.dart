import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/core/theme/app_theme.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/features/lan_sync/lan_sync_page.dart';
import 'package:jiumi_inventory/features/mobile_inventory/mobile_inventory_screen.dart';
import 'package:jiumi_inventory/features/mobile_inventory/widgets/mobile_style_card.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_event_client.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_clock.dart';
import '../../support/fake_lan_sync_support.dart';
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
  bool disableAnimations = false,
  TextScaler? textScaler,
  Clock clock = const SystemClock(),
  LanSyncService? lanSyncService,
  VoidCallback? onLanSync,
  VoidCallback? onExportExcel,
  VoidCallback? onBackupRestore,
  VoidCallback? onAbout,
}) async {
  _setPhoneSurface(tester, surfaceSize);

  Widget app = MaterialApp(
    locale: const Locale('zh'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    theme: brightness == Brightness.dark ? AppTheme.dark() : AppTheme.light(),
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
  );

  if (disableAnimations || textScaler != null) {
    app = MediaQuery(
      data: MediaQueryData(
        size: surfaceSize,
        disableAnimations: disableAnimations,
        textScaler: textScaler ?? TextScaler.noScaling,
      ),
      child: app,
    );
  }

  await tester.pumpWidget(app);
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

Future<void> _pumpManageFrames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _drainRealAsync(
  WidgetTester tester, {
  Duration duration = const Duration(milliseconds: 300),
  bool settle = true,
}) async {
  final deadline = DateTime.now().add(duration);
  while (DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
  }
  if (settle) {
    await tester.pumpAndSettle();
  }
}

Future<void> _waitForFinder(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 4),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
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

        // Pick linked color via Bottom Sheet & enter new size XL
        await tester.tap(
          find.byKey(const Key('mobile_register_color_picker_trigger')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('mobile_linked_color_option_卡其')),
        );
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
        await _pumpManageFrames(tester);

        await tester.tap(find.byKey(Key('mobile_sku_label_${s1L.skuId}')));
        await _pumpManageFrames(tester);
        expect(find.byKey(const Key('edit_sku_size_field')), findsNothing);

        // Soft delete single SKU with confirmation dialog in delete mode
        await tester.tap(
          find.byKey(Key('mobile_sku_delete_mode_btn_${s1L.skuId}')),
        );
        await _pumpManageFrames(tester);
        expect(find.text('确认删除规格？'), findsOneWidget);

        await tester.tap(find.byKey(const Key('confirm_delete_button')));
        await _pumpManageFrames(tester);
        expect(find.text('黑色 · XL'), findsNothing);
        expect(find.text('共 5 件'), findsOneWidget);

        // 4. Soft delete entire style B200 with confirmation dialog in delete mode
        await tester.tap(
          find.byKey(Key('mobile_style_delete_mode_btn_${s2.styleId}')),
        );
        await _pumpManageFrames(tester);
        expect(find.text('确认删除整款？'), findsOneWidget);

        await tester.tap(find.byKey(const Key('confirm_delete_button')));
        await _pumpManageFrames(tester);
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
        await _pumpManageFrames(tester);

        expect(
          find.descendant(of: toggleButton, matching: find.text('完成')),
          findsOneWidget,
        );
        // No redundant full-width red banner in delete mode.
        expect(bannerFinder, findsNothing);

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
        await _pumpManageFrames(tester);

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
        await _pumpManageFrames(tester);
        expect(find.text('确认删除规格？'), findsOneWidget);
        expect(find.textContaining('黑色 · M'), findsAtLeastNWidgets(1));

        await tester.tap(find.text('取消'));
        await _pumpManageFrames(tester);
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
        await _pumpManageFrames(tester);
        await tester.tap(find.byKey(const Key('confirm_delete_button')));
        await _pumpManageFrames(tester);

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
        await _pumpManageFrames(tester);
        expect(find.text('确认删除整款？'), findsOneWidget);
        expect(find.textContaining('6112'), findsAtLeastNWidgets(1));

        await tester.tap(find.text('取消'));
        await _pumpManageFrames(tester);
        expect(find.text('6112'), findsOneWidget);

        // 4. Tap Style "删款" -> confirm soft deletes Style
        await tester.tap(style1DeleteBtn);
        await _pumpManageFrames(tester);
        await tester.tap(find.byKey(const Key('confirm_delete_button')));
        await _pumpManageFrames(tester);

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
        await _pumpManageFrames(tester);
        expect(
          find.descendant(of: toggleButton, matching: find.text('完成')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('mobile_delete_mode_banner')), findsNothing);

        // Switch to Warehouse B
        await tester.tap(find.byKey(const Key('mobile_warehouse_switcher')));
        await _pumpManageFrames(tester);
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
        await _pumpManageFrames(tester);
        expect(
          find.descendant(of: toggleButton, matching: find.text('完成')),
          findsOneWidget,
        );
        expect(bannerFinder, findsNothing);

        await tester.tap(find.byKey(const Key('mobile_warehouse_switcher')));
        await _pumpManageFrames(tester);
        await tester.tap(find.byKey(const Key('warehouse_sheet_add_button')));
        await _pumpManageFrames(tester);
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
        expect(
          find.descendant(of: toggleButton, matching: find.text('完成')),
          findsOneWidget,
        );
        expect(bannerFinder, findsNothing);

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
            platformIO: InMemoryPeerIO(),
          ),
          clock: clock,
          discoveryTransport: NoopDiscoveryTransport(),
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
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        final clientSync = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/client_peers.json',
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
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
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        final clientSync = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/client_err_peers.json',
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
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

        expect(find.textContaining('无法连接，请确认在同一 Wi-Fi'), findsOneWidget);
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
            platformIO: InMemoryPeerIO(),
          ),
          clock: clock,
          discoveryTransport: NoopDiscoveryTransport(),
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
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        final clientSync = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/auto_client_peers.json',
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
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
        await _waitForFinder(tester, find.text('LAUNCH-101'));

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

        await _waitForFinder(tester, find.text('RESUME-202'));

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
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        final clientSync = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/cooldown_client_peers.json',
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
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
        await tester.tap(find.byKey(const Key('mobile_lan_sync_button')));
        await _waitForFinder(tester, find.text('COOLDOWN-303'));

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
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        final clientSync = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/offline_client_peers.json',
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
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
            platformIO: InMemoryPeerIO(),
          ),
          clock: clock,
          discoveryTransport: NoopDiscoveryTransport(),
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
        expect(find.textContaining('无法连接，请确认在同一 Wi-Fi'), findsNothing);
      },
    );

    testWidgets(
      'streamlined mobile copy omits empty-state subtitle, search parenthetical, and form jargon hints',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 19)),
        );

        await _pumpMobileScreen(tester, service: service);

        // Empty warehouse omits developer subtitle.
        expect(find.text('当前仓库暂无库存记录'), findsOneWidget);
        expect(find.textContaining('已完成离线数据库初始化'), findsNothing);

        // Search placeholder omits parenthetical "(空格分词)".
        final searchField = tester.widget<TextField>(
          find.byKey(const Key('mobile_search_field')),
        );
        expect(searchField.decoration?.hintText, '搜索货号、颜色、码数或备注');

        // Registration page omits "非负整数" and "货号级".
        await tester.tap(find.byKey(const Key('mobile_register_button')));
        await tester.pumpAndSettle();
        final qtyField = tester.widget<TextField>(
          find.byKey(const Key('mobile_register_qty_field')),
        );
        expect(qtyField.decoration?.hintText, isNull);
        expect(find.text('备注（可选）'), findsOneWidget);
        expect(find.textContaining('货号级'), findsNothing);
      },
    );

    group('manage-mode drag-to-reorder & jiggle', () {
      testWidgets(
        'normal mode has no drag handles and quantity edits keep order; manage mode shows handles and drag-reorders persistently',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: FakeClock(DateTime.utc(2026, 12, 19)),
          );

          // Top-insertion order: S-3 (qty 1), S-2 (qty 5), S-1 (qty 20).
          final s1 = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'S-1',
            color: '黑色',
            size: 'M',
            quantity: 20,
          );
          final s2 = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'S-2',
            color: '白色',
            size: 'L',
            quantity: 5,
          );
          final s3 = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'S-3',
            color: '灰色',
            size: 'S',
            quantity: 1,
          );

          await _pumpMobileScreen(tester, service: service);

          final handleS1 = find.byKey(
            Key('mobile_style_drag_handle_${s1.styleId}'),
          );
          final handleS2 = find.byKey(
            Key('mobile_style_drag_handle_${s2.styleId}'),
          );
          final handleS3 = find.byKey(
            Key('mobile_style_drag_handle_${s3.styleId}'),
          );
          final cardS1 = find.byKey(Key('mobile_style_card_${s1.styleId}'));
          final cardS2 = find.byKey(Key('mobile_style_card_${s2.styleId}'));
          final cardS3 = find.byKey(Key('mobile_style_card_${s3.styleId}'));

          // 1. Normal mode: no drag handles, no ReorderableListView.
          expect(handleS1, findsNothing);
          expect(handleS2, findsNothing);
          expect(handleS3, findsNothing);
          expect(find.byType(ReorderableListView), findsNothing);

          // Initial order: S-3 above S-2 above S-1.
          expect(
            tester.getTopLeft(cardS3).dy,
            lessThan(tester.getTopLeft(cardS2).dy),
          );
          expect(
            tester.getTopLeft(cardS2).dy,
            lessThan(tester.getTopLeft(cardS1).dy),
          );

          // Adjusting SKU quantity in normal mode never changes Style order.
          await tester.tap(find.byKey(Key('mobile_sku_inc_${s1.skuId}')));
          await tester.pumpAndSettle();
          expect(
            tester.getTopLeft(cardS3).dy,
            lessThan(tester.getTopLeft(cardS2).dy),
          );
          expect(
            tester.getTopLeft(cardS2).dy,
            lessThan(tester.getTopLeft(cardS1).dy),
          );

          // 2. Enter manage mode -> drag handles appear alongside 删款 & 删除.
          await tester.tap(find.byKey(const Key('mobile_manage_mode_button')));
          await tester.pump(const Duration(milliseconds: 100));

          expect(handleS1, findsOneWidget);
          expect(handleS2, findsOneWidget);
          expect(handleS3, findsOneWidget);
          expect(
            find.byKey(Key('mobile_style_delete_mode_btn_${s1.styleId}')),
            findsOneWidget,
          );
          expect(
            find.byKey(Key('mobile_sku_delete_mode_btn_${s1.skuId}')),
            findsOneWidget,
          );

          // 3. Drag S-1 (bottom) above S-3 (top) via its drag handle.
          final startPos = tester.getCenter(handleS1);
          final targetPos = tester.getCenter(handleS3) - const Offset(0, 40);
          final gesture = await tester.startGesture(startPos);
          await tester.pump(const Duration(milliseconds: 50));
          const steps = 10;
          final delta = (targetPos - startPos) / steps.toDouble();
          for (var i = 0; i < steps; i++) {
            await gesture.moveBy(delta);
            await tester.pump(const Duration(milliseconds: 20));
          }
          await gesture.up();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pump(const Duration(milliseconds: 100));

          // S-1 is now above S-3, which is above S-2.
          expect(
            tester.getTopLeft(cardS1).dy,
            lessThan(tester.getTopLeft(cardS3).dy),
          );
          expect(
            tester.getTopLeft(cardS3).dy,
            lessThan(tester.getTopLeft(cardS2).dy),
          );

          // Persisted in DB.
          final persisted = await service.listWarehouseInventory(
            warehouseId: WarehouseIds.warehouseA,
          );
          expect(
            persisted.map((d) => d.style.itemCode).toList(),
            ['S-1', 'S-3', 'S-2'],
          );

          // 4. Reloading a fresh MobileInventoryScreen preserves the dragged order.
          await tester.pumpWidget(const SizedBox.shrink());
          await _pumpMobileScreen(tester, service: service);
          expect(
            tester.getTopLeft(cardS1).dy,
            lessThan(tester.getTopLeft(cardS3).dy),
          );
          expect(
            tester.getTopLeft(cardS3).dy,
            lessThan(tester.getTopLeft(cardS2).dy),
          );
        },
      );

      double readCardRotationRadians(WidgetTester tester, Finder cardFinder) {
        final transforms = tester.widgetList<Transform>(
          find.ancestor(of: cardFinder, matching: find.byType(Transform)),
        );
        var totalAngle = 0.0;
        for (final t in transforms) {
          final m = t.transform;
          totalAngle += math.atan2(m.storage[1], m.storage[0]);
        }
        return totalAngle;
      }

      testWidgets(
        'manage mode applies subtle phase-staggered jiggle animation and pauses jiggle on actively dragged proxy card',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: FakeClock(DateTime.utc(2026, 12, 19)),
          );

          final s1 = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'J-1',
            color: '黑色',
            size: 'M',
            quantity: 10,
          );
          final s2 = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'J-2',
            color: '白色',
            size: 'L',
            quantity: 5,
          );
          final s3 = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'J-3',
            color: '灰色',
            size: 'S',
            quantity: 2,
          );

          await _pumpMobileScreen(tester, service: service);

          final cardS1 = find.byKey(Key('mobile_style_card_${s1.styleId}'));
          final cardS2 = find.byKey(Key('mobile_style_card_${s2.styleId}'));
          final cardS3 = find.byKey(Key('mobile_style_card_${s3.styleId}'));

          // Normal mode: zero rotation on all cards.
          expect(readCardRotationRadians(tester, cardS1), closeTo(0.0, 1e-6));
          expect(readCardRotationRadians(tester, cardS2), closeTo(0.0, 1e-6));
          expect(readCardRotationRadians(tester, cardS3), closeTo(0.0, 1e-6));

          // Enter manage mode -> subtle, phase-staggered jiggle begins.
          await tester.tap(find.byKey(const Key('mobile_manage_mode_button')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 70));

          final a1t1 = readCardRotationRadians(tester, cardS1);
          final a2t1 = readCardRotationRadians(tester, cardS2);
          final a3t1 = readCardRotationRadians(tester, cardS3);

          // All angles stay subtle (<= ~0.85°, targeting ~±0.6° / 0.0105 rad).
          expect(a1t1.abs(), lessThanOrEqualTo(0.015));
          expect(a2t1.abs(), lessThanOrEqualTo(0.015));
          expect(a3t1.abs(), lessThanOrEqualTo(0.015));

          // At least one card has non-zero tilt at t1, and cards are phase-staggered (not lockstep).
          expect(
            math.max(a1t1.abs(), math.max(a2t1.abs(), a3t1.abs())),
            greaterThan(0.002),
          );
          expect((a1t1 - a2t1).abs() + (a2t1 - a3t1).abs(), greaterThan(0.002));

          // Advance half-cycle -> tilt changes over time (oscillating).
          await tester.pump(const Duration(milliseconds: 140));
          final a1t2 = readCardRotationRadians(tester, cardS1);
          final a2t2 = readCardRotationRadians(tester, cardS2);
          expect(
            (a1t2 - a1t1).abs() + (a2t2 - a2t1).abs(),
            greaterThan(0.002),
          );

          // Start dragging S-1 by its handle -> dragged proxy card has zero rotation.
          final handleS1 = find.byKey(
            Key('mobile_style_drag_handle_${s1.styleId}'),
          );
          final startPos = tester.getCenter(handleS1);
          final gesture = await tester.startGesture(startPos);
          await tester.pump(const Duration(milliseconds: 50));
          await gesture.moveBy(const Offset(0, -40));
          await tester.pump(const Duration(milliseconds: 70));

          // While dragging, S-1's visible card (rendered in overlay proxy) must not jiggle.
          expect(
            readCardRotationRadians(tester, cardS1.last),
            closeTo(0.0, 1e-6),
          );

          await gesture.up();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
        },
      );

      testWidgets(
        'search query in manage mode hides drag handles, disables reordering, and stops jiggle; clearing restores them',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: FakeClock(DateTime.utc(2026, 12, 19)),
          );

          final s1 = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'Q-1',
            color: '黑色',
            size: 'M',
            quantity: 10,
          );
          final s2 = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'Q-2',
            color: '白色',
            size: 'L',
            quantity: 5,
          );

          await _pumpMobileScreen(tester, service: service);

          // Enter manage mode.
          await tester.tap(find.byKey(const Key('mobile_manage_mode_button')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 70));

          final handleS1 = find.byKey(
            Key('mobile_style_drag_handle_${s1.styleId}'),
          );
          final handleS2 = find.byKey(
            Key('mobile_style_drag_handle_${s2.styleId}'),
          );
          final cardS1 = find.byKey(Key('mobile_style_card_${s1.styleId}'));
          final cardS2 = find.byKey(Key('mobile_style_card_${s2.styleId}'));

          expect(handleS1, findsOneWidget);
          expect(handleS2, findsOneWidget);
          expect(find.byType(ReorderableListView), findsOneWidget);

          // Enter search query while in manage mode -> handles hidden, no ReorderableListView, jiggle stops (pumpAndSettle succeeds).
          await tester.enterText(
            find.byKey(const Key('mobile_search_field')),
            'Q-',
          );
          await tester.pumpAndSettle();

          expect(handleS1, findsNothing);
          expect(handleS2, findsNothing);
          expect(find.byType(ReorderableListView), findsNothing);
          expect(readCardRotationRadians(tester, cardS1), closeTo(0.0, 1e-6));
          expect(readCardRotationRadians(tester, cardS2), closeTo(0.0, 1e-6));

          // Delete buttons still remain visible in manage mode while searching.
          expect(
            find.byKey(Key('mobile_style_delete_mode_btn_${s1.styleId}')),
            findsOneWidget,
          );

          // Clear search -> drag handles and jiggle resume.
          await tester.tap(find.byKey(const Key('mobile_search_clear_button')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 70));

          expect(handleS1, findsOneWidget);
          expect(handleS2, findsOneWidget);
          expect(find.byType(ReorderableListView), findsOneWidget);
          expect(
            math.max(
              readCardRotationRadians(tester, cardS1).abs(),
              readCardRotationRadians(tester, cardS2).abs(),
            ),
            greaterThan(0.002),
          );
        },
      );

      testWidgets(
        'exiting manage mode via Done or switching Warehouses stops jiggle, hides drag handles, and restores steppers',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: FakeClock(DateTime.utc(2026, 12, 19)),
          );

          final sA = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'EX-A',
            color: '黑色',
            size: 'M',
            quantity: 8,
          );
          final sB = await service.registerStock(
            warehouseId: WarehouseIds.warehouseB,
            itemCode: 'EX-B',
            color: '白色',
            size: 'L',
            quantity: 4,
          );

          await _pumpMobileScreen(tester, service: service);

          // 1. Enter manage mode -> then tap "完成".
          await tester.tap(find.byKey(const Key('mobile_manage_mode_button')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 70));
          expect(
            find.byKey(Key('mobile_style_drag_handle_${sA.styleId}')),
            findsOneWidget,
          );

          await tester.tap(find.byKey(const Key('mobile_manage_mode_button')));
          await tester.pumpAndSettle();

          expect(
            find.byKey(Key('mobile_style_drag_handle_${sA.styleId}')),
            findsNothing,
          );
          expect(
            readCardRotationRadians(
              tester,
              find.byKey(Key('mobile_style_card_${sA.styleId}')),
            ),
            closeTo(0.0, 1e-6),
          );
          expect(
            find.byKey(Key('mobile_sku_inc_${sA.skuId}')),
            findsOneWidget,
          );

          // 2. Re-enter manage mode -> switch to Warehouse B.
          await tester.tap(find.byKey(const Key('mobile_manage_mode_button')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 70));
          expect(
            find.byKey(Key('mobile_style_drag_handle_${sA.styleId}')),
            findsOneWidget,
          );

          await tester.tap(find.byKey(const Key('mobile_warehouse_switcher')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          await tester.tap(
            find.byKey(const Key('warehouse_sheet_item_${WarehouseIds.warehouseB}')),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(Key('mobile_style_drag_handle_${sB.styleId}')),
            findsNothing,
          );
          expect(
            readCardRotationRadians(
              tester,
              find.byKey(Key('mobile_style_card_${sB.styleId}')),
            ),
            closeTo(0.0, 1e-6),
          );
          expect(
            find.byKey(Key('mobile_sku_inc_${sB.skuId}')),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'MediaQuery.disableAnimations keeps manage-mode cards draggable by handle without jiggling',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: FakeClock(DateTime.utc(2026, 12, 19)),
          );

          final s1 = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'RM-1',
            color: '黑色',
            size: 'M',
            quantity: 10,
          );
          final s2 = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'RM-2',
            color: '白色',
            size: 'L',
            quantity: 5,
          );

          await _pumpMobileScreen(
            tester,
            service: service,
            disableAnimations: true,
          );

          // Enter manage mode -> pumpAndSettle must succeed (no repeating jiggle).
          await tester.tap(find.byKey(const Key('mobile_manage_mode_button')));
          await tester.pumpAndSettle();

          final handleS1 = find.byKey(
            Key('mobile_style_drag_handle_${s1.styleId}'),
          );
          final handleS2 = find.byKey(
            Key('mobile_style_drag_handle_${s2.styleId}'),
          );
          final cardS1 = find.byKey(Key('mobile_style_card_${s1.styleId}'));
          final cardS2 = find.byKey(Key('mobile_style_card_${s2.styleId}'));

          expect(handleS1, findsOneWidget);
          expect(handleS2, findsOneWidget);
          expect(readCardRotationRadians(tester, cardS1), closeTo(0.0, 1e-6));
          expect(readCardRotationRadians(tester, cardS2), closeTo(0.0, 1e-6));

          // Drag RM-1 (bottom) above RM-2 (top) still reorders persistently.
          final startPos = tester.getCenter(handleS1);
          final targetPos = tester.getCenter(handleS2) - const Offset(0, 40);
          final gesture = await tester.startGesture(startPos);
          await tester.pump(const Duration(milliseconds: 50));
          const steps = 10;
          final delta = (targetPos - startPos) / steps.toDouble();
          for (var i = 0; i < steps; i++) {
            await gesture.moveBy(delta);
            await tester.pump(const Duration(milliseconds: 20));
          }
          await gesture.up();
          await tester.pumpAndSettle();

          expect(
            tester.getTopLeft(cardS1).dy,
            lessThan(tester.getTopLeft(cardS2).dy),
          );
          final persisted = await service.listWarehouseInventory(
            warehouseId: WarehouseIds.warehouseA,
          );
          expect(
            persisted.map((d) => d.style.itemCode).toList(),
            ['RM-1', 'RM-2'],
          );
        },
      );
    });

    group('Apple HIG mobile ledger refinement (#96)', () {
      testWidgets(
        'manage-mode Done button uses primary brand fill and manage controls meet >= 44x44dp touch targets',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: FakeClock(DateTime.utc(2026, 12, 20)),
          );

          final reg = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6112',
            color: '黑色',
            size: 'M',
            quantity: 5,
          );

          await _pumpMobileScreen(
            tester,
            service: service,
            disableAnimations: true,
          );

          final manageBtnFinder = find.byKey(
            const Key('mobile_manage_mode_button'),
          );
          final manageBtnSize = tester.getSize(manageBtnFinder);
          expect(manageBtnSize.width, greaterThanOrEqualTo(44));
          expect(manageBtnSize.height, greaterThanOrEqualTo(44));

          await tester.tap(manageBtnFinder);
          await tester.pumpAndSettle();

          final doneButton = tester.widget<FilledButton>(manageBtnFinder);
          final resolvedBg = doneButton.style?.backgroundColor?.resolve({});
          final resolvedFg = doneButton.style?.foregroundColor?.resolve({});
          expect(resolvedBg, AppTokens.light.brandFill);
          expect(resolvedBg, isNot(AppTokens.light.destructiveFill));
          expect(resolvedFg, AppTokens.light.onBrandFill);

          final doneSize = tester.getSize(manageBtnFinder);
          expect(doneSize.width, greaterThanOrEqualTo(44));
          expect(doneSize.height, greaterThanOrEqualTo(48));

          final styleDeleteFinder = find.byKey(
            Key('mobile_style_delete_mode_btn_${reg.styleId}'),
          );
          final styleDeleteSize = tester.getSize(styleDeleteFinder);
          expect(styleDeleteSize.width, greaterThanOrEqualTo(44));
          expect(styleDeleteSize.height, greaterThanOrEqualTo(48));

          final dragHandleFinder = find.byKey(
            Key('mobile_style_drag_handle_${reg.styleId}'),
          );
          final dragHandleSize = tester.getSize(dragHandleFinder);
          expect(dragHandleSize.width, greaterThanOrEqualTo(44));
          expect(dragHandleSize.height, greaterThanOrEqualTo(44));
        },
      );

      testWidgets(
        'mobile Style cards use neutral surfaces, concentric radii, tabular numerals, and amber zero-stock badge in light and dark modes',
        (tester) async {
          for (final brightness in [Brightness.light, Brightness.dark]) {
            final expectedTokens = brightness == Brightness.dark
                ? AppTokens.dark
                : AppTokens.light;
            final db = createInMemoryTestDatabase();
            addTearDown(db.close);
            final service = InventoryService(
              db: db,
              deviceId: kTestDeviceId,
              clock: FakeClock(DateTime.utc(2026, 12, 20)),
            );

            final nonZero = await service.registerStock(
              warehouseId: WarehouseIds.warehouseA,
              itemCode: '6112',
              color: '黑色',
              size: 'M',
              quantity: 8,
            );
            final zero = await service.registerStock(
              warehouseId: WarehouseIds.warehouseA,
              itemCode: '6112',
              color: '白色',
              size: 'L',
              quantity: 0,
            );

            await _pumpMobileScreen(
              tester,
              service: service,
              brightness: brightness,
            );

            // Neutral canvas background on Scaffold.
            final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
            expect(scaffold.backgroundColor, expectedTokens.canvas);

            // Style card surface, concentric card radius (14), hairline border.
            final card = tester.widget<Card>(
              find.byKey(Key('mobile_style_card_${nonZero.styleId}')),
            );
            expect(card.color, expectedTokens.surface);
            final shape = card.shape! as RoundedRectangleBorder;
            expect(shape.borderRadius, AppRadius.cardBorder);
            expect(shape.side.color, expectedTokens.hairlineBorder);

            // Tabular numerals on style total & inline quantity input.
            final totalText = tester.widget<Text>(
              find.descendant(
                of: find.byKey(Key('mobile_style_total_${nonZero.styleId}')),
                matching: find.byType(Text),
              ),
            );
            expect(
              totalText.style?.fontFeatures,
              contains(const FontFeature.tabularFigures()),
            );
            final qtyField = tester.widget<TextField>(
              find.byKey(Key('mobile_sku_qty_input_${nonZero.skuId}')),
            );
            expect(
              qtyField.style?.fontFeatures,
              contains(const FontFeature.tabularFigures()),
            );

            // Amber zero-stock badge only on 0-qty SKU with chip radius (6).
            final zeroBadgeFinder = find.byKey(
              Key('mobile_sku_zero_stock_badge_${zero.skuId}'),
            );
            expect(zeroBadgeFinder, findsOneWidget);
            expect(
              find.byKey(Key('mobile_sku_zero_stock_badge_${nonZero.skuId}')),
              findsNothing,
            );
            final badgeContainer = tester.widget<Container>(zeroBadgeFinder);
            final badgeDecoration =
                badgeContainer.decoration! as BoxDecoration;
            expect(badgeDecoration.color, expectedTokens.warningTint);
            expect(badgeDecoration.borderRadius, AppRadius.chipBorder);

            final badgeText = tester.widget<Text>(
              find.descendant(
                of: zeroBadgeFinder,
                matching: find.byType(Text),
              ),
            );
            expect(badgeText.style?.color, expectedTokens.onWarningTint);

            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();
          }
        },
      );

      testWidgets(
        'inline On-Hand Quantity inputs and manage-mode drag handles expose accessible Semantics labels',
        (tester) async {
          final semantics = tester.ensureSemantics();
          try {
            final db = createInMemoryTestDatabase();
            addTearDown(db.close);
            final service = InventoryService(
              db: db,
              deviceId: kTestDeviceId,
              clock: FakeClock(DateTime.utc(2026, 12, 20)),
            );

            final reg = await service.registerStock(
              warehouseId: WarehouseIds.warehouseA,
              itemCode: '6112',
              color: '黑色',
              size: 'M',
              quantity: 7,
            );

            await _pumpMobileScreen(
              tester,
              service: service,
              disableAnimations: true,
            );

            final qtySemantics = tester.getSemantics(
              find.byKey(Key('mobile_sku_qty_input_${reg.skuId}')),
            );
            expect(qtySemantics.label, contains('黑色'));
            expect(qtySemantics.label, contains('M'));
            expect(qtySemantics.label, contains('在库数量'));

            // Enter manage mode and verify drag handle Semantics label.
            await tester.tap(find.byKey(const Key('mobile_manage_mode_button')));
            await tester.pumpAndSettle();

            final dragSemantics = tester.getSemantics(
              find.byKey(Key('mobile_style_drag_handle_${reg.styleId}')),
            );
            expect(dragSemantics.label, contains('6112'));
            expect(dragSemantics.label, contains('排序'));
          } finally {
            semantics.dispose();
          }
        },
      );

      testWidgets(
        'empty-Warehouse state shows concise guiding copy aligned with bottom primary action while search-empty state remains distinct',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: FakeClock(DateTime.utc(2026, 12, 20)),
          );

          await _pumpMobileScreen(tester, service: service);

          // Empty-Warehouse state displays headline + guiding subtitle pointing to bottom CTA.
          expect(find.text('当前仓库暂无库存记录'), findsOneWidget);
          final subtitleFinder = find.byKey(
            const Key('mobile_empty_inventory_subtitle'),
          );
          expect(subtitleFinder, findsOneWidget);
          final subtitleText = tester.widget<Text>(subtitleFinder);
          expect(subtitleText.data, contains('登记库存'));
          expect(find.text('登记第一件库存'), findsNothing);
          expect(find.textContaining('已完成离线数据库初始化'), findsNothing);
          expect(
            find.byKey(const Key('mobile_empty_clear_search_button')),
            findsNothing,
          );

          // Search-empty state stays distinct and omits the empty-Warehouse guiding subtitle.
          await tester.enterText(
            find.byKey(const Key('mobile_search_field')),
            'NOT-EXIST',
          );
          await tester.pumpAndSettle();

          expect(find.text('未找到匹配的库存记录'), findsOneWidget);
          expect(subtitleFinder, findsNothing);
          expect(
            find.byKey(const Key('mobile_empty_clear_search_button')),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'warehouse switcher displays active warehouse name without truncation on 360dp phone viewport in normal and manage modes',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: FakeClock(DateTime.utc(2026, 12, 20)),
          );
          await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'K-360',
            color: '黑色',
            size: 'M',
            quantity: 5,
          );

          await _pumpMobileScreen(
            tester,
            service: service,
            surfaceSize: const Size(360, 800),
          );

          final switcherFinder = find.byKey(
            const Key('mobile_warehouse_switcher'),
          );
          final labelFinder = find.descendant(
            of: switcherFinder,
            matching: find.text('仓库 A'),
          );
          expect(labelFinder, findsOneWidget);

          final normalRenderBox = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: labelFinder,
              matching: find.byType(RichText),
            ),
          );
          expect(normalRenderBox.didExceedMaxLines, isFalse);
          expect(tester.getSize(labelFinder).width, greaterThanOrEqualTo(40));

          // Enter manage mode where top-right button becomes a FilledButton
          // (MobileJiggleCard repeats continuously, so pump instead of settling).
          await tester.tap(find.byKey(const Key('mobile_manage_mode_button')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));

          final manageRenderBox = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: labelFinder,
              matching: find.byType(RichText),
            ),
          );
          expect(manageRenderBox.didExceedMaxLines, isFalse);
          expect(tester.getSize(labelFinder).width, greaterThanOrEqualTo(40));
          expect(tester.takeException(), isNull);
        },
      );
    });
  });

  group('MobileInventoryScreen foreground SSE live auto-sync (#118)', () {
    HttpOverrides? previousHttpOverrides;

    setUp(() {
      previousHttpOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
    });

    tearDown(() {
      HttpOverrides.global = previousHttpOverrides;
    });

    testWidgets(
      'auto-syncs in foreground when Windows edits arrive over SSE, bypasses 5s cooldown, shows toast when receivedCount > 0, and stays silent when receivedCount == 0',
      (tester) async {
        final clockHost = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final clockClient = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final dbHost = createInMemoryTestDatabase(
          deviceId: 'host-sse-ui-1',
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

        final hostSync = LanSyncService(
          db: dbHost,
          deviceId: 'host-sse-ui-1',
          deviceName: 'Windows-PC',
          peerStore: SyncPeerStore(
            filePath: '/mem/sse_ui_host_peers.json',
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: NoopDiscoveryTransport(),
          sseDebounce: const Duration(milliseconds: 50),
          sseMaxWait: const Duration(milliseconds: 150),
        );
        final clientSync = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/sse_ui_client_peers.json',
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        addTearDown(hostSync.dispose);
        addTearDown(clientSync.dispose);

        final inventoryHost = InventoryService(
          db: dbHost,
          deviceId: 'host-sse-ui-1',
          clock: clockHost,
          onDataMutated: hostSync.notifyLocalDataChanged,
        );
        final inventoryClient = InventoryService(
          db: dbClient,
          deviceId: kTestDeviceId,
          clock: clockClient,
        );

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
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 200));
        expect(hostSync.activeHostSseClientCount, 1);

        // Do NOT advance clockClient past the 5s cooldown: SSE must bypass cooldown.
        clockHost.advance(const Duration(seconds: 2));
        await tester.runAsync(
          () => inventoryHost.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'LIVE-SSE-101',
            color: '黑色',
            size: 'M',
            quantity: 9,
          ),
        );

        await _waitForFinder(tester, find.text('LIVE-SSE-101'));
        expect(find.text('LIVE-SSE-101'), findsOneWidget);
        expect(find.text('已自动同步来自 Windows-PC 的更新'), findsOneWidget);

        // Let 1.5s toast dismiss.
        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(find.textContaining('已自动同步来自'), findsNothing);

        // Trigger a change notification with no new DB delta -> receivedCount == 0 -> silent.
        await tester.runAsync(() async {
          hostSync.notifyLocalDataChanged();
        });
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 250));
        expect(find.textContaining('已自动同步来自'), findsNothing);
      },
    );

    testWidgets(
      'suppresses self echo, treats new hostSessionId as baseline only, and runs one catch-up sync when higher revision arrives mid-sync',
      (tester) async {
        final clockHost = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final clockClient = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final dbHost = createInMemoryTestDatabase(
          deviceId: 'host-sse-ui-2',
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

        final sseController = StreamController<LanSyncSseEvent>.broadcast();
        addTearDown(sseController.close);

        final hostSync = LanSyncService(
          db: dbHost,
          deviceId: 'host-sse-ui-2',
          deviceName: 'Windows-PC',
          peerStore: SyncPeerStore(
            filePath: '/mem/sse_ui_host2_peers.json',
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        final clientSync = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/sse_ui_client2_peers.json',
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
          eventStreamOpener: (_) => sseController.stream,
        );
        addTearDown(hostSync.dispose);
        addTearDown(clientSync.dispose);

        final inventoryHost = InventoryService(
          db: dbHost,
          deviceId: 'host-sse-ui-2',
          clock: clockHost,
        );
        final inventoryClient = InventoryService(
          db: dbClient,
          deviceId: kTestDeviceId,
          clock: clockClient,
        );

        final session = await tester.runAsync(() => hostSync.startHost());
        await tester.runAsync(
          () => clientSync.syncWithPairCode(
            host: session!.host,
            port: session.port,
            pairCode: session.pairCode,
          ),
        );

        var hostSyncCount = 0;
        final hostSyncSub = hostSync.onHostSyncCompleted.listen((_) {
          hostSyncCount++;
        });
        addTearDown(hostSyncSub.cancel);

        await _pumpMobileScreen(
          tester,
          service: inventoryClient,
          clock: clockClient,
          lanSyncService: clientSync,
        );
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 200));
        final countAfterLaunch = hostSyncCount;

        // Hello establishes baseline (session-A, rev 0) without syncing.
        sseController.add(
          const LanSyncSseEvent(
            type: LanSyncSseEventType.hello,
            hostSessionId: 'session-A',
            revision: 0,
          ),
        );
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 120));
        expect(hostSyncCount, countAfterLaunch);

        // Self-originated change (originDeviceId == kTestDeviceId) -> echo suppressed!
        sseController.add(
          const LanSyncSseEvent(
            type: LanSyncSseEventType.change,
            hostSessionId: 'session-A',
            revision: 1,
            originDeviceId: kTestDeviceId,
          ),
        );
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 120));
        expect(hostSyncCount, countAfterLaunch);

        // Host restart produces new hostSessionId (session-B) -> baseline only, no sync!
        sseController.add(
          const LanSyncSseEvent(
            type: LanSyncSseEventType.change,
            hostSessionId: 'session-B',
            revision: 1,
          ),
        );
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 120));
        expect(hostSyncCount, countAfterLaunch);

        // Same session (session-B), higher revision (rev 2) + another higher revision (rev 3)
        // arriving immediately while rev 2 sync is in flight -> catch-up sync runs!
        clockHost.advance(const Duration(minutes: 1));
        await tester.runAsync(
          () => inventoryHost.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'CATCHUP-303',
            color: '米白',
            size: 'L',
            quantity: 3,
          ),
        );

        sseController.add(
          const LanSyncSseEvent(
            type: LanSyncSseEventType.change,
            hostSessionId: 'session-B',
            revision: 2,
            originDeviceId: 'other-android-device',
          ),
        );
        sseController.add(
          const LanSyncSseEvent(
            type: LanSyncSseEventType.change,
            hostSessionId: 'session-B',
            revision: 3,
            originDeviceId: 'other-android-device',
          ),
        );

        await _waitForFinder(tester, find.text('CATCHUP-303'));
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 250));
        expect(hostSyncCount, greaterThanOrEqualTo(countAfterLaunch + 2));
      },
    );

    testWidgets(
      'disconnects SSE when leaving foreground, reconnects on resume, and switches or stops SSE when target peer changes or is forgotten',
      (tester) async {
        final clockHost1 = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final clockHost2 = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final clockClient = FakeClock(DateTime.utc(2026, 12, 15, 10));
        final dbHost1 = createInMemoryTestDatabase(
          deviceId: 'host-sse-switch-1',
          clock: clockHost1,
        );
        final dbHost2 = createInMemoryTestDatabase(
          deviceId: 'host-sse-switch-2',
          clock: clockHost2,
        );
        final dbClient = createInMemoryTestDatabase(
          deviceId: kTestDeviceId,
          clock: clockClient,
        );
        addTearDown(dbHost1.close);
        addTearDown(dbHost2.close);
        addTearDown(dbClient.close);
        await dbHost1.listWarehouses();
        await dbHost2.listWarehouses();
        await dbClient.listWarehouses();

        final host1Sync = LanSyncService(
          db: dbHost1,
          deviceId: 'host-sse-switch-1',
          deviceName: 'Windows-1',
          peerStore: SyncPeerStore(
            filePath: '/mem/sse_switch_host1.json',
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockHost1,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        final host2Sync = LanSyncService(
          db: dbHost2,
          deviceId: 'host-sse-switch-2',
          deviceName: 'Windows-2',
          peerStore: SyncPeerStore(
            filePath: '/mem/sse_switch_host2.json',
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockHost2,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        final activeClientPeers = <String>[];
        final realEventClient = const LanSyncEventClient();
        Stream<LanSyncSseEvent> trackedEventOpener(SyncPeerRecord peer) {
          late final StreamController<LanSyncSseEvent> proxy;
          StreamSubscription<LanSyncSseEvent>? innerSub;
          proxy = StreamController<LanSyncSseEvent>(
            onListen: () {
              activeClientPeers.add(peer.peerDeviceId);
              innerSub = realEventClient.openEventStream(peer).listen(
                proxy.add,
                onError: proxy.addError,
                onDone: () {
                  activeClientPeers.remove(peer.peerDeviceId);
                  unawaited(proxy.close());
                },
              );
            },
            onCancel: () {
              activeClientPeers.remove(peer.peerDeviceId);
              return innerSub?.cancel();
            },
          );
          return proxy.stream;
        }

        final clientSync = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/sse_switch_client.json',
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
          eventStreamOpener: trackedEventOpener,
        );
        addTearDown(host1Sync.dispose);
        addTearDown(host2Sync.dispose);
        addTearDown(clientSync.dispose);

        final inventoryClient = InventoryService(
          db: dbClient,
          deviceId: kTestDeviceId,
          clock: clockClient,
        );

        final session1 = await tester.runAsync(() => host1Sync.startHost());
        final session2 = await tester.runAsync(() => host2Sync.startHost());
        await tester.runAsync(
          () => clientSync.syncWithPairCode(
            host: session1!.host,
            port: session1.port,
            pairCode: session1.pairCode,
          ),
        );

        await _pumpMobileScreen(
          tester,
          service: inventoryClient,
          clock: clockClient,
          lanSyncService: clientSync,
        );
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 200));
        expect(activeClientPeers, ['host-sse-switch-1']);
        expect(host1Sync.activeHostSseClientCount, 1);

        // Backgrounding (inactive -> hidden -> paused) immediately disconnects SSE.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 100));
        expect(activeClientPeers, isEmpty);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 100));
        expect(activeClientPeers, isEmpty);

        // Resuming (hidden -> inactive -> resumed) reconnects SSE to host1.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 200));
        expect(activeClientPeers, ['host-sse-switch-1']);

        // Manual sync to Host 2 makes Host 2 peers.first -> SSE switches to Host 2!
        clockClient.advance(const Duration(minutes: 1));
        await tester.runAsync(
          () => clientSync.syncWithPairCode(
            host: session2!.host,
            port: session2.port,
            pairCode: session2.pairCode,
          ),
        );
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 250));
        expect(activeClientPeers, ['host-sse-switch-2']);
        expect(host2Sync.activeHostSseClientCount, 1);

        // Forgetting both hosts stops SSE completely.
        await tester.runAsync(() async {
          await clientSync.removeRememberedPeer('host-sse-switch-2');
          await clientSync.removeRememberedPeer('host-sse-switch-1');
        });
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 150));
        expect(activeClientPeers, isEmpty);
      },
    );

    testWidgets(
      'legacy host returning 404 on GET /sync/events degrades silently without error toast while resume and manual sync keep working (#119)',
      (tester) async {
        final clockHost = FakeClock(DateTime.utc(2026, 12, 20, 12, 0, 0));
        final clockClient = FakeClock(DateTime.utc(2026, 12, 20, 12, 0, 0));

        final dbHost = createInMemoryTestDatabase(
          deviceId: 'host-legacy-404',
          clock: clockHost,
        );
        final dbClient = createInMemoryTestDatabase(
          deviceId: kTestDeviceId,
          clock: clockClient,
        );
        addTearDown(dbHost.close);
        addTearDown(dbClient.close);

        final hostSync = LanSyncService(
          db: dbHost,
          deviceId: 'host-legacy-404',
          deviceName: 'Legacy-Windows',
          peerStore: SyncPeerStore(
            filePath: '/mem/legacy_404_host.json',
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        var sseAttempts = 0;
        final clientSync = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/legacy_404_client.json',
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
          eventStreamOpener: (_) {
            sseAttempts++;
            return Stream<LanSyncSseEvent>.error(
              const LanSyncSseHttpException(HttpStatus.notFound),
            );
          },
        );
        addTearDown(hostSync.dispose);
        addTearDown(clientSync.dispose);

        final inventoryHost = InventoryService(
          db: dbHost,
          deviceId: 'host-legacy-404',
          clock: clockHost,
        );
        final inventoryClient = InventoryService(
          db: dbClient,
          deviceId: kTestDeviceId,
          clock: clockClient,
        );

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
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 200));

        // 404 was received once, no error SnackBar shown, no SSE retry loop.
        expect(sseAttempts, 1);
        expect(find.byType(SnackBar), findsNothing);

        // Windows adds stock -> app resume auto-sync still pulls it.
        clockHost.advance(const Duration(seconds: 10));
        clockClient.advance(const Duration(seconds: 10));
        await tester.runAsync(
          () => inventoryHost.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'LEGACY-RESUME-1',
            color: '黑色',
            size: 'M',
            quantity: 3,
          ),
        );
        _simulateAppResume(tester);
        await _waitForFinder(tester, find.text('LEGACY-RESUME-1'));
        expect(sseAttempts, 1);

        // Windows adds another style -> manual one-tap sync still pulls it.
        clockHost.advance(const Duration(seconds: 10));
        clockClient.advance(const Duration(seconds: 10));
        await tester.runAsync(
          () => inventoryHost.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'LEGACY-MANUAL-2',
            color: '白色',
            size: 'L',
            quantity: 5,
          ),
        );
        await tester.tap(find.byKey(const Key('mobile_lan_sync_button')));
        await tester.pump();
        await _waitForFinder(tester, find.text('LEGACY-MANUAL-2'));
        expect(sseAttempts, 1);
      },
    );
  });

  group('MobileInventoryScreen foreground SSE active-edit safety (#120)', () {
    HttpOverrides? previousHttpOverrides;

    setUp(() {
      previousHttpOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
    });

    tearDown(() {
      HttpOverrides.global = previousHttpOverrides;
    });

    Future<
        ({
          FakeClock clockHost,
          FakeClock clockClient,
          InventoryService inventoryHost,
          InventoryService inventoryClient,
          LanSyncService hostSync,
          LanSyncService clientSync,
        })> startPairedSseEnvironment(
      WidgetTester tester,
      String tag,
    ) async {
      final clockHost = FakeClock(DateTime.utc(2026, 12, 15, 10));
      final clockClient = FakeClock(DateTime.utc(2026, 12, 15, 10));
      final dbHost = createInMemoryTestDatabase(
        deviceId: 'host-safety-$tag',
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

      final hostSync = LanSyncService(
        db: dbHost,
        deviceId: 'host-safety-$tag',
        deviceName: 'Windows-PC',
        peerStore: SyncPeerStore(
          filePath: '/mem/safety_${tag}_host_peers.json',
          platformIO: InMemoryPeerIO(),
        ),
        clock: clockHost,
        hostBindAddress: InternetAddress.loopbackIPv4,
        hostAdvertisedIp: '127.0.0.1',
        hostPreferredPort: 0,
        discoveryTransport: NoopDiscoveryTransport(),
        sseDebounce: const Duration(milliseconds: 50),
        sseMaxWait: const Duration(milliseconds: 120),
      );
      final clientSync = LanSyncService(
        db: dbClient,
        deviceId: kTestDeviceId,
        deviceName: 'Android-Phone',
        peerStore: SyncPeerStore(
          filePath: '/mem/safety_${tag}_client_peers.json',
          platformIO: InMemoryPeerIO(),
        ),
        clock: clockClient,
        discoveryTransport: NoopDiscoveryTransport(),
      );
      addTearDown(hostSync.dispose);
      addTearDown(clientSync.dispose);

      final inventoryHost = InventoryService(
        db: dbHost,
        deviceId: 'host-safety-$tag',
        clock: clockHost,
        onDataMutated: hostSync.notifyLocalDataChanged,
      );
      final inventoryClient = InventoryService(
        db: dbClient,
        deviceId: kTestDeviceId,
        clock: clockClient,
      );

      final session = await tester.runAsync(() => hostSync.startHost());
      await tester.runAsync(
        () => clientSync.syncWithPairCode(
          host: session!.host,
          port: session.port,
          pairCode: session.pairCode,
        ),
      );

      return (
        clockHost: clockHost,
        clockClient: clockClient,
        inventoryHost: inventoryHost,
        inventoryClient: inventoryClient,
        hostSync: hostSync,
        clientSync: clientSync,
      );
    }

    testWidgets(
      'MobileStyleCard preserves focused inline SKU quantity draft text when parent rebuilds with updated On-Hand Quantity',
      (tester) async {
        const now = 1700000000000;
        const style = Style(
          id: 'style-1',
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'SAFE-100',
          itemCodeNorm: 'safe-100',
          sortOrder: 1,
          createdAt: now,
          updatedAt: now,
          updatedByDeviceId: kTestDeviceId,
        );
        const sku = SkusData(
          id: 'sku-1',
          styleId: 'style-1',
          color: '黑色',
          colorNorm: '黑色',
          size: 'M',
          sizeNorm: 'm',
          createdAt: now,
          updatedAt: now,
          updatedByDeviceId: kTestDeviceId,
        );

        Widget buildCard(int onHandQuantity) {
          return MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            theme: AppTheme.light(),
            home: Scaffold(
              body: MobileStyleCard(
                detail: StyleDetail(
                  style: style,
                  skus: [
                    SkuWithQuantity(sku: sku, onHandQuantity: onHandQuantity),
                  ],
                  totalQuantity: onHandQuantity,
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(buildCard(10));
        await tester.pumpAndSettle();

        final qtyFinder = find.byKey(const Key('mobile_sku_qty_input_sku-1'));
        await tester.tap(qtyFinder);
        await tester.pump();
        await tester.enterText(qtyFinder, '42');
        await tester.pump();

        expect(
          tester.widget<TextField>(qtyFinder).controller?.text,
          '42',
        );

        // External refresh arrives with a different onHandQuantity (25) while focused.
        await tester.pumpWidget(buildCard(25));
        await tester.pump();

        // Focused draft text must NOT be overwritten!
        expect(
          tester.widget<TextField>(qtyFinder).controller?.text,
          '42',
        );
      },
    );

    testWidgets(
      'defers SSE auto-sync while inline SKU quantity field is focused, preserves draft text, and flushes sync after blur commit',
      (tester) async {
        final env = await startPairedSseEnvironment(tester, 'inline_focus');

        final seeded = await tester.runAsync(
          () => env.inventoryClient.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'EDIT-100',
            color: '黑色',
            size: 'M',
            quantity: 10,
          ),
        );

        await _pumpMobileScreen(
          tester,
          service: env.inventoryClient,
          clock: env.clockClient,
          lanSyncService: env.clientSync,
        );
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 200));
        expect(env.hostSync.activeHostSseClientCount, 1);

        // Focus inline quantity input and type uncommitted draft '42'.
        final qtyFinder = find.byKey(
          Key('mobile_sku_qty_input_${seeded!.skuId}'),
        );
        await tester.tap(qtyFinder);
        await tester.pump();
        await tester.enterText(qtyFinder, '42');
        await tester.pump();
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '42');

        // Windows adds a new Style while inline quantity field is focused.
        env.clockHost.advance(const Duration(seconds: 10));
        await tester.runAsync(
          () => env.inventoryHost.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'DEFERRED-INLINE-200',
            color: '白色',
            size: 'L',
            quantity: 8,
          ),
        );

        // Give SSE ample time to deliver; sync must stay deferred while focused.
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 300));
        expect(find.text('DEFERRED-INLINE-200'), findsNothing);
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '42');

        // Blur the field -> commits '42' locally and automatically flushes deferred SSE sync.
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();

        await _waitForFinder(tester, find.text('DEFERRED-INLINE-200'));
        expect(find.text('DEFERRED-INLINE-200'), findsOneWidget);
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '42');

        // Verify local edit '42' was committed before/with the flushed sync and reached Windows.
        final hostStyles = await env.inventoryHost.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        final syncedStyle = hostStyles.firstWhere(
          (d) => d.style.itemCode == 'EDIT-100',
        );
        expect(syncedStyle.totalQuantity, 42);
      },
    );

    testWidgets(
      'defers SSE auto-sync while in manage mode and flushes sync automatically after exiting manage mode',
      (tester) async {
        final env = await startPairedSseEnvironment(tester, 'manage_mode');

        await tester.runAsync(
          () => env.inventoryClient.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'MANAGE-100',
            color: '黑色',
            size: 'M',
            quantity: 5,
          ),
        );

        await _pumpMobileScreen(
          tester,
          service: env.inventoryClient,
          clock: env.clockClient,
          lanSyncService: env.clientSync,
        );
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 200));
        expect(env.hostSync.activeHostSseClientCount, 1);

        // Enter manage/jiggle-reorder mode.
        await tester.tap(find.byKey(const Key('mobile_manage_mode_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 70));

        // Windows adds a new Style while Android is in manage mode.
        env.clockHost.advance(const Duration(seconds: 10));
        await tester.runAsync(
          () => env.inventoryHost.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'DEFERRED-MANAGE-300',
            color: '白色',
            size: 'L',
            quantity: 6,
          ),
        );

        // Sync must stay deferred while in manage mode.
        await _drainRealAsync(
          tester,
          duration: const Duration(milliseconds: 300),
          settle: false,
        );
        expect(find.text('DEFERRED-MANAGE-300'), findsNothing);

        // Exit manage mode -> deferred SSE sync flushes automatically.
        await tester.tap(find.byKey(const Key('mobile_manage_mode_button')));
        await tester.pump();

        await _waitForFinder(tester, find.text('DEFERRED-MANAGE-300'));
        expect(find.text('DEFERRED-MANAGE-300'), findsOneWidget);
      },
    );

    testWidgets(
      'defers SSE auto-sync while dialogs, bottom sheets, or pushed sub-pages are open and flushes automatically upon returning',
      (tester) async {
        final env = await startPairedSseEnvironment(tester, 'non_current_route');

        final seeded = await tester.runAsync(
          () => env.inventoryClient.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'ROUTE-BASE-100',
            color: '黑色',
            size: 'M',
            quantity: 5,
          ),
        );

        var hostSyncCount = 0;
        final hostSyncSub = env.hostSync.onHostSyncCompleted.listen((_) {
          hostSyncCount++;
        });
        addTearDown(hostSyncSub.cancel);

        await _pumpMobileScreen(
          tester,
          service: env.inventoryClient,
          clock: env.clockClient,
          lanSyncService: env.clientSync,
        );
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 200));
        expect(env.hostSync.activeHostSseClientCount, 1);

        Future<void> triggerRemoteStyle(String itemCode) async {
          env.clockHost.advance(const Duration(seconds: 10));
          await tester.runAsync(
            () => env.inventoryHost.registerStock(
              warehouseId: WarehouseIds.warehouseA,
              itemCode: itemCode,
              color: '白色',
              size: 'L',
              quantity: 3,
            ),
          );
          await _drainRealAsync(tester, duration: const Duration(milliseconds: 280));
        }

        // 1. Edit SKU dialog.
        final countBeforeDialog = hostSyncCount;
        await tester.tap(find.byKey(Key('mobile_sku_label_${seeded!.skuId}')));
        await tester.pumpAndSettle();
        await triggerRemoteStyle('DEFERRED-DIALOG-401');
        expect(hostSyncCount, countBeforeDialog);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        await _waitForFinder(tester, find.text('DEFERRED-DIALOG-401'));
        expect(hostSyncCount, greaterThan(countBeforeDialog));
        expect(find.text('DEFERRED-DIALOG-401'), findsOneWidget);

        // 2. Warehouse switcher bottom sheet.
        final countBeforeSheet = hostSyncCount;
        await tester.tap(find.byKey(const Key('mobile_warehouse_switcher')));
        await tester.pumpAndSettle();
        await triggerRemoteStyle('DEFERRED-SHEET-402');
        expect(hostSyncCount, countBeforeSheet);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        await _waitForFinder(tester, find.text('DEFERRED-SHEET-402'));
        expect(hostSyncCount, greaterThan(countBeforeSheet));
        expect(find.text('DEFERRED-SHEET-402'), findsOneWidget);

        // 3. RegisterStockPage.
        final countBeforeRegister = hostSyncCount;
        await tester.tap(find.byKey(const Key('mobile_register_button')));
        await tester.pumpAndSettle();
        await triggerRemoteStyle('DEFERRED-REG-403');
        expect(hostSyncCount, countBeforeRegister);
        Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
        await tester.pumpAndSettle();
        await _waitForFinder(tester, find.text('DEFERRED-REG-403'));
        expect(hostSyncCount, greaterThan(countBeforeRegister));
        expect(find.text('DEFERRED-REG-403'), findsOneWidget);

        // 4. MobileSettingsPage.
        final countBeforeSettings = hostSyncCount;
        await tester.tap(find.byKey(const Key('mobile_more_menu_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('mobile_menu_settings')));
        await tester.pumpAndSettle();
        await triggerRemoteStyle('DEFERRED-SETTINGS-404');
        expect(hostSyncCount, countBeforeSettings);
        Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
        await tester.pumpAndSettle();
        await _waitForFinder(tester, find.text('DEFERRED-SETTINGS-404'));
        expect(hostSyncCount, greaterThan(countBeforeSettings));
        expect(find.text('DEFERRED-SETTINGS-404'), findsOneWidget);

        // 5. LanSyncPage.
        final countBeforeLanSync = hostSyncCount;
        await tester.tap(find.byKey(const Key('mobile_more_menu_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('mobile_menu_lan_sync_management')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(LanSyncPage), findsOneWidget);
        await triggerRemoteStyle('DEFERRED-LANSYNC-405');
        expect(hostSyncCount, countBeforeLanSync);
        Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
        await tester.pumpAndSettle();
        await _waitForFinder(tester, find.text('DEFERRED-LANSYNC-405'));
        expect(hostSyncCount, greaterThan(countBeforeLanSync));
        expect(find.text('DEFERRED-LANSYNC-405'), findsOneWidget);
      },
    );

    testWidgets(
      'does not treat focused top search field as busy: SSE auto-sync refreshes filtered list in place while preserving query and focus',
      (tester) async {
        final env = await startPairedSseEnvironment(tester, 'search_live');

        await tester.runAsync(() async {
          await env.inventoryClient.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'SEARCH-MATCH-1',
            color: '黑色',
            size: 'M',
            quantity: 5,
          );
          await env.inventoryClient.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'OTHER-999',
            color: '灰色',
            size: 'S',
            quantity: 2,
          );
        });

        await _pumpMobileScreen(
          tester,
          service: env.inventoryClient,
          clock: env.clockClient,
          lanSyncService: env.clientSync,
        );
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 200));
        expect(env.hostSync.activeHostSseClientCount, 1);

        final searchFinder = find.byKey(const Key('mobile_search_field'));
        final searchEditableFinder = find.descendant(
          of: searchFinder,
          matching: find.byType(EditableText),
        );

        // Focus search field and type query 'SEARCH-MATCH'.
        await tester.tap(searchFinder);
        await tester.pump();
        await tester.enterText(searchFinder, 'SEARCH-MATCH');
        await tester.pumpAndSettle();

        expect(find.text('SEARCH-MATCH-1'), findsOneWidget);
        expect(find.text('OTHER-999'), findsNothing);
        expect(
          tester.widget<EditableText>(searchEditableFinder).focusNode.hasFocus,
          isTrue,
        );

        // Windows adds one matching Style and one non-matching Style while search field is focused.
        env.clockHost.advance(const Duration(seconds: 10));
        await tester.runAsync(() async {
          await env.inventoryHost.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'SEARCH-MATCH-2',
            color: '白色',
            size: 'L',
            quantity: 7,
          );
          await env.inventoryHost.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'UNRELATED-888',
            color: '蓝色',
            size: 'XL',
            quantity: 4,
          );
        });

        // Must sync immediately without blurring the search field!
        await _waitForFinder(tester, find.text('SEARCH-MATCH-2'));
        expect(find.text('SEARCH-MATCH-1'), findsOneWidget);
        expect(find.text('SEARCH-MATCH-2'), findsOneWidget);
        expect(find.text('UNRELATED-888'), findsNothing);
        expect(
          tester.widget<TextField>(searchFinder).controller?.text,
          'SEARCH-MATCH',
        );
        expect(
          tester.widget<EditableText>(searchEditableFinder).focusNode.hasFocus,
          isTrue,
        );
      },
    );
  });

  group('Restore syncEpoch guard banner, badge, and resolution dialog', () {
    HttpOverrides? previousHttpOverrides;

    setUp(() {
      previousHttpOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
    });

    tearDown(() {
      HttpOverrides.global = previousHttpOverrides;
    });

    testWidgets(
      'shows persistent banner and alert badge on host epoch mismatch across restart, blocks silent merge, and resolves via bidirectional merge resuming SSE',
      (tester) async {
        final clockHost = FakeClock(DateTime.utc(2026, 12, 16, 10));
        final clockClient = FakeClock(DateTime.utc(2026, 12, 16, 10));
        final dbHost = createInMemoryTestDatabase(
          deviceId: 'host-epoch-ui-1',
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

        final sharedClientPeerIO = InMemoryPeerIO();
        final hostPeerStore = SyncPeerStore(
          filePath: '/mem/epoch_ui_host_peers.json',
          platformIO: InMemoryPeerIO(),
        );
        final clientPeerStore1 = SyncPeerStore(
          filePath: '/mem/epoch_ui_client_peers.json',
          platformIO: sharedClientPeerIO,
        );

        final hostSync = LanSyncService(
          db: dbHost,
          deviceId: 'host-epoch-ui-1',
          deviceName: 'Windows-Store-PC',
          peerStore: hostPeerStore,
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: NoopDiscoveryTransport(),
          sseDebounce: const Duration(milliseconds: 40),
          sseMaxWait: const Duration(milliseconds: 120),
        );
        final clientSync1 = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: clientPeerStore1,
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        addTearDown(hostSync.dispose);
        addTearDown(clientSync1.dispose);

        final inventoryHost = InventoryService(
          db: dbHost,
          deviceId: 'host-epoch-ui-1',
          clock: clockHost,
          onDataMutated: hostSync.notifyLocalDataChanged,
        );
        final inventoryClient = InventoryService(
          db: dbClient,
          deviceId: kTestDeviceId,
          clock: clockClient,
        );

        // Initial pair & sync establishes lastPeerSyncEpoch.
        final session = await tester.runAsync(() => hostSync.startHost());
        await tester.runAsync(
          () => clientSync1.syncWithPairCode(
            host: session!.host,
            port: session.port,
            pairCode: session.pairCode,
          ),
        );

        // Add local Android record that must NOT silently merge after host restore.
        await tester.runAsync(
          () => inventoryClient.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'PHONE-ONLY-01',
            color: '黑',
            size: 'M',
            quantity: 4,
          ),
        );

        // Simulate Windows .jmbak restore: stop host, rotate epoch, restart on same port.
        await tester.runAsync(() async {
          await hostSync.stopHost();
          await hostSync.rotateHostSyncEpoch();
          await hostSync.startHost(port: session!.port);
        });

        // Launch Android UI: launch auto-sync detects epoch mismatch -> shows Banner + badge.
        await _pumpMobileScreen(
          tester,
          service: inventoryClient,
          clock: clockClient,
          lanSyncService: clientSync1,
        );
        await _waitForFinder(
          tester,
          find.byKey(const Key('mobile_restore_conflict_banner')),
        );
        expect(find.text('检测到备份恢复，自动同步已暂停'), findsOneWidget);
        expect(find.text('立即处理'), findsOneWidget);
        expect(
          find.byKey(const Key('mobile_lan_sync_conflict_badge')),
          findsOneWidget,
        );

        // Host must NOT have received PHONE-ONLY-01 silently.
        final hostStylesBefore = await tester.runAsync(
          () => inventoryHost.listWarehouseInventory(
            warehouseId: WarehouseIds.warehouseA,
          ),
        );
        expect(
          hostStylesBefore!.where((s) => s.style.itemCode == 'PHONE-ONLY-01'),
          isEmpty,
        );

        // Simulate app restart: mount a fresh MobileInventoryScreen backed by a new
        // LanSyncService reading the same sync_peers.json -> Banner & badge persist!
        final clientSync2 = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/epoch_ui_client_peers.json',
            platformIO: sharedClientPeerIO,
          ),
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        addTearDown(clientSync2.dispose);

        await _pumpMobileScreen(
          tester,
          service: inventoryClient,
          clock: clockClient,
          lanSyncService: clientSync2,
        );
        await _waitForFinder(
          tester,
          find.byKey(const Key('mobile_restore_conflict_banner')),
        );
        expect(
          find.byKey(const Key('mobile_lan_sync_conflict_badge')),
          findsOneWidget,
        );

        // Tap "立即处理" -> opens conflict resolution dialog.
        await tester.tap(
          find.byKey(const Key('mobile_restore_conflict_resolve_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('lan_sync_restore_conflict_dialog')),
          findsOneWidget,
        );
        expect(find.text('常规双向合并（保留手机新增记录）'), findsOneWidget);

        // Choose bidirectional merge -> merges data, clears Banner & badge, resumes SSE.
        await tester.tap(
          find.byKey(const Key('lan_sync_conflict_merge_button')),
        );
        final mergeDeadline = DateTime.now().add(const Duration(seconds: 5));
        while (DateTime.now().isBefore(mergeDeadline)) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
          if (find
                  .byKey(const Key('lan_sync_restore_conflict_dialog'))
                  .evaluate()
                  .isEmpty &&
              find
                  .byKey(const Key('mobile_restore_conflict_banner'))
                  .evaluate()
                  .isEmpty) {
            break;
          }
        }
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 150));

        expect(
          find.byKey(const Key('mobile_restore_conflict_banner')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('mobile_lan_sync_conflict_badge')),
          findsNothing,
        );

        final hostStylesAfter = await tester.runAsync(
          () => inventoryHost.listWarehouseInventory(
            warehouseId: WarehouseIds.warehouseA,
          ),
        );
        expect(
          hostStylesAfter!.where((s) => s.style.itemCode == 'PHONE-ONLY-01'),
          hasLength(1),
        );

        // Verify foreground SSE auto-sync resumed after resolution!
        clockHost.advance(const Duration(minutes: 1));
        await tester.runAsync(
          () => inventoryHost.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'POST-RESOLVE-SSE',
            color: '白',
            size: 'L',
            quantity: 7,
          ),
        );
        await _waitForFinder(tester, find.text('POST-RESOLVE-SSE'));
      },
    );

    testWidgets(
      'local Android restore guard pauses auto-sync and opens resolution dialog when tapping top-bar sync icon',
      (tester) async {
        final clockHost = FakeClock(DateTime.utc(2026, 12, 16, 10));
        final clockClient = FakeClock(DateTime.utc(2026, 12, 16, 10));
        final dbHost = createInMemoryTestDatabase(
          deviceId: 'host-local-guard-1',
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

        final hostSync = LanSyncService(
          db: dbHost,
          deviceId: 'host-local-guard-1',
          deviceName: 'Windows-Store-PC',
          peerStore: SyncPeerStore(
            filePath: '/mem/local_guard_host_peers.json',
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        final clientSync = LanSyncService(
          db: dbClient,
          deviceId: kTestDeviceId,
          deviceName: 'Android-Phone',
          peerStore: SyncPeerStore(
            filePath: '/mem/local_guard_client_peers.json',
            platformIO: InMemoryPeerIO(),
          ),
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        addTearDown(hostSync.dispose);
        addTearDown(clientSync.dispose);

        final inventoryHost = InventoryService(
          db: dbHost,
          deviceId: 'host-local-guard-1',
          clock: clockHost,
          onDataMutated: hostSync.notifyLocalDataChanged,
        );
        final inventoryClient = InventoryService(
          db: dbClient,
          deviceId: kTestDeviceId,
          clock: clockClient,
        );

        final session = await tester.runAsync(() => hostSync.startHost());
        await tester.runAsync(
          () => clientSync.syncWithPairCode(
            host: session!.host,
            port: session.port,
            pairCode: session.pairCode,
          ),
        );

        // Host adds a record, then Android restores a local backup.
        await tester.runAsync(
          () => inventoryHost.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'HOST-ONLY-AFTER-LOCAL-RESTORE',
            color: '红',
            size: 'S',
            quantity: 2,
          ),
        );
        await tester.runAsync(() => clientSync.markLocalBackupRestored());

        await _pumpMobileScreen(
          tester,
          service: inventoryClient,
          clock: clockClient,
          lanSyncService: clientSync,
        );
        await _waitForFinder(
          tester,
          find.byKey(const Key('mobile_restore_conflict_banner')),
        );
        expect(
          find.byKey(const Key('mobile_lan_sync_conflict_badge')),
          findsOneWidget,
        );

        // Resume lifecycle must not auto-sync while local restore guard is active.
        clockClient.advance(const Duration(seconds: 10));
        _simulateAppResume(tester);
        await _drainRealAsync(tester, duration: const Duration(milliseconds: 200));
        expect(find.text('HOST-ONLY-AFTER-LOCAL-RESTORE'), findsNothing);

        // Tapping top-bar sync icon opens the conflict resolution dialog.
        await tester.tap(find.byKey(const Key('mobile_lan_sync_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('lan_sync_restore_conflict_dialog')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const Key('lan_sync_conflict_merge_button')),
        );
        await _waitForFinder(tester, find.text('HOST-ONLY-AFTER-LOCAL-RESTORE'));
        expect(
          find.byKey(const Key('mobile_restore_conflict_banner')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('mobile_lan_sync_conflict_badge')),
          findsNothing,
        );
      },
    );
  });
}
