import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_clock.dart';
import '../../support/test_database.dart';

Future<void> _pumpDesktopApp(
  WidgetTester tester, {
  required AppSession session,
  Size surfaceSize = const Size(1280, 800),
}) async {
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    JiuMiInventoryApp(sessionFuture: Future.value(session)),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('WindowsInventoryScreen', () {
    testWidgets(
      'renders integrated top bar and empty state CTA when warehouse is empty',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);

        await _pumpDesktopApp(
          tester,
          session: AppSession(
            database: db,
            storageMode: StorageMode.windowsInstalled,
            deviceId: kTestDeviceId,
          ),
        );

        expect(find.text('久米库存本'), findsOneWidget);
        expect(find.text('仓库 A'), findsOneWidget);
        expect(find.text('仓库 B'), findsOneWidget);
        expect(find.text('登记库存'), findsOneWidget);
        expect(find.text('导出 Excel'), findsOneWidget);
        expect(find.text('局域网同步'), findsOneWidget);
        expect(find.text('设置'), findsOneWidget);
        expect(find.text('当前仓库暂无库存记录'), findsOneWidget);
        expect(find.text('登记第一件库存'), findsOneWidget);
      },
    );

    testWidgets(
      'switches between Warehouse A and Warehouse B with complete data isolation and cross-field search',
      (tester) async {
        final clock = FakeClock(DateTime.utc(2026, 5, 1, 10, 0));
        final db = createInMemoryTestDatabase(clock: clock);
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: clock,
        );

        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 12,
          note: '十三行三楼',
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: '8801',
          color: '米白',
          size: 'L',
          quantity: 5,
          note: '沙河档口',
        );

        await _pumpDesktopApp(
          tester,
          session: AppSession(
            database: db,
            storageMode: StorageMode.windowsInstalled,
            deviceId: kTestDeviceId,
          ),
        );

        // Default Warehouse A shows 6112 only.
        expect(find.text('6112'), findsOneWidget);
        expect(find.text('十三行三楼'), findsOneWidget);
        expect(find.text('黑色 · M'), findsOneWidget);
        expect(find.text('8801'), findsNothing);

        // Switch to Warehouse B.
        await tester.tap(find.text('仓库 B'));
        await tester.pumpAndSettle();

        expect(find.text('8801'), findsOneWidget);
        expect(find.text('沙河档口'), findsOneWidget);
        expect(find.text('米白 · L'), findsOneWidget);
        expect(find.text('6112'), findsNothing);

        // Cross-field search in Warehouse B filters cleanly.
        final searchField = find.byKey(const Key('desktop_search_field'));
        await tester.enterText(searchField, '不存在的货号');
        await tester.pumpAndSettle();
        expect(find.text('未找到匹配的库存记录'), findsOneWidget);

        await tester.tap(find.text('清空搜索'));
        await tester.pumpAndSettle();
        expect(find.text('8801'), findsOneWidget);
      },
    );

    testWidgets(
      'supports inline - / + stepper, Enter submit, blur auto-save, and retains zero-stock SKU',
      (tester) async {
        final clock = FakeClock(DateTime.utc(2026, 5, 1, 10, 0));
        final db = createInMemoryTestDatabase(clock: clock);
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: clock,
        );

        final registered = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 1,
        );

        await _pumpDesktopApp(
          tester,
          session: AppSession(
            database: db,
            storageMode: StorageMode.windowsInstalled,
            deviceId: kTestDeviceId,
            clock: clock,
          ),
        );

        final skuId = registered.skuId;
        final incButton = find.byKey(Key('sku_inc_$skuId'));
        final decButton = find.byKey(Key('sku_dec_$skuId'));
        final qtyInput = find.byKey(Key('sku_qty_input_$skuId'));

        expect(find.text('共 1 件'), findsOneWidget);

        // Tap + to increment 1 -> 2 and auto-save.
        await tester.tap(incButton);
        await tester.pumpAndSettle();
        expect(find.text('共 2 件'), findsOneWidget);
        expect(
          (await service.getStyleDetail(registered.styleId))!.totalQuantity,
          2,
        );

        // Edit inline number field and submit with keyboard Enter -> 10.
        await tester.enterText(qtyInput, '10');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(find.text('共 10 件'), findsOneWidget);
        expect(
          (await service.getStyleDetail(registered.styleId))!.totalQuantity,
          10,
        );

        // Edit inline number field and unfocus (blur) -> 0 (retains SKU).
        await tester.enterText(qtyInput, '0');
        await tester.tap(find.byKey(const Key('desktop_search_field')));
        await tester.pumpAndSettle();
        expect(find.text('共 0 件'), findsOneWidget);
        expect(find.text('黑色 · M'), findsOneWidget);
        expect(find.text('0 库存'), findsOneWidget);

        // Decrement at 0 floors at 0 and stays visible.
        await tester.tap(decButton, warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(
          (await service.getStyleDetail(registered.styleId))!.totalQuantity,
          0,
        );
      },
    );

    testWidgets(
      'registers stock via save-and-continue, uses history suggestions, and merges duplicate SKU quantity',
      (tester) async {
        final clock = FakeClock(DateTime.utc(2026, 5, 1, 10, 0));
        final db = createInMemoryTestDatabase(clock: clock);
        addTearDown(db.close);

        await _pumpDesktopApp(
          tester,
          session: AppSession(
            database: db,
            storageMode: StorageMode.windowsInstalled,
            deviceId: kTestDeviceId,
            clock: clock,
          ),
        );

        // Open registration dialog from empty state CTA.
        await tester.tap(find.byKey(const Key('empty_register_first_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('register_item_code_field')), findsOneWidget);

        // Register 6112 / 黑色 / M / 5 / 十三行档口 with "保存并继续记本款".
        await tester.enterText(
          find.byKey(const Key('register_item_code_field')),
          '6112',
        );
        await tester.enterText(
          find.byKey(const Key('register_color_field')),
          '黑色',
        );
        await tester.enterText(
          find.byKey(const Key('register_size_field')),
          'M',
        );
        await tester.enterText(
          find.byKey(const Key('register_qty_field')),
          '5',
        );
        await tester.enterText(
          find.byKey(const Key('register_note_field')),
          '十三行档口',
        );

        await tester.tap(find.byKey(const Key('register_save_continue_button')));
        await tester.pumpAndSettle();

        // Item code, color, and note are preserved; size and qty are cleared.
        final itemCodeField = tester.widget<TextField>(
          find.byKey(const Key('register_item_code_field')),
        );
        final colorField = tester.widget<TextField>(
          find.byKey(const Key('register_color_field')),
        );
        final sizeField = tester.widget<TextField>(
          find.byKey(const Key('register_size_field')),
        );
        final qtyField = tester.widget<TextField>(
          find.byKey(const Key('register_qty_field')),
        );
        final noteField = tester.widget<TextField>(
          find.byKey(const Key('register_note_field')),
        );

        expect(itemCodeField.controller!.text, '6112');
        expect(colorField.controller!.text, '黑色');
        expect(noteField.controller!.text, '十三行档口');
        expect(sizeField.controller!.text, '');
        expect(qtyField.controller!.text, '');

        // History suggestion chip for size 'M' appears; tap it to merge-add 3 more.
        expect(find.byKey(const Key('suggest_size_M')), findsOneWidget);
        await tester.tap(find.byKey(const Key('suggest_size_M')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('register_qty_field')),
          '3',
        );

        await tester.tap(find.byKey(const Key('register_save_return_button')));
        await tester.pumpAndSettle();

        // Dialog closed; merged quantity 5 + 3 = 8 is shown with merge toast.
        expect(find.text('已合并累加至 8 件'), findsOneWidget);
        expect(find.text('6112'), findsOneWidget);
        expect(find.text('十三行档口'), findsOneWidget);
        expect(find.text('共 8 件'), findsOneWidget);
        expect(find.text('黑色 · M'), findsOneWidget);
      },
    );

    testWidgets(
      'supports editing style/SKU names, two-step confirmation deletes, and warehouse settings',
      (tester) async {
        final clock = FakeClock(DateTime.utc(2026, 5, 1, 10, 0));
        final db = createInMemoryTestDatabase(clock: clock);
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: clock,
        );

        final first = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 4,
          note: '老备注',
        );
        final second = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '白色',
          size: 'L',
          quantity: 2,
        );

        await _pumpDesktopApp(
          tester,
          session: AppSession(
            database: db,
            storageMode: StorageMode.windowsInstalled,
            deviceId: kTestDeviceId,
            clock: clock,
          ),
        );

        // Edit style item code and note.
        await tester.tap(find.byKey(Key('style_edit_${first.styleId}')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('edit_style_item_code_field')),
          '6112A',
        );
        await tester.enterText(
          find.byKey(const Key('edit_style_note_field')),
          '新档口备注',
        );
        await tester.tap(find.byKey(const Key('edit_style_save_button')));
        await tester.pumpAndSettle();
        expect(find.text('6112A'), findsOneWidget);
        expect(find.text('新档口备注'), findsOneWidget);

        // Edit SKU color and size.
        await tester.tap(find.byKey(Key('sku_edit_${first.skuId}')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('edit_sku_color_field')),
          '炭黑',
        );
        await tester.enterText(
          find.byKey(const Key('edit_sku_size_field')),
          'XL',
        );
        await tester.tap(find.byKey(const Key('edit_sku_save_button')));
        await tester.pumpAndSettle();
        expect(find.text('炭黑 · XL'), findsOneWidget);

        // Delete a single SKU with two-step confirmation.
        await tester.tap(find.byKey(Key('sku_delete_${second.skuId}')));
        await tester.pumpAndSettle();
        expect(find.text('确认删除规格？'), findsOneWidget);
        await tester.tap(find.byKey(const Key('confirm_delete_button')));
        await tester.pumpAndSettle();
        expect(find.text('白色 · L'), findsNothing);
        expect(find.text('共 4 件'), findsOneWidget);

        // Delete the whole style with two-step confirmation -> returns to empty state.
        await tester.tap(find.byKey(Key('style_delete_${first.styleId}')));
        await tester.pumpAndSettle();
        expect(find.text('确认删除整款？'), findsOneWidget);
        await tester.tap(find.byKey(const Key('confirm_delete_button')));
        await tester.pumpAndSettle();
        expect(find.text('当前仓库暂无库存记录'), findsOneWidget);

        // Open Settings dialog, rename Warehouse A, and switch default warehouse to B.
        await tester.tap(find.byKey(const Key('top_settings_button')));
        await tester.pumpAndSettle();
        expect(find.text('仓库与本机设置'), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('settings_rename_${WarehouseIds.warehouseA}')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('rename_warehouse_field')),
          '合伙模式一',
        );
        await tester.tap(find.byKey(const Key('rename_warehouse_save_button')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(
            const Key('settings_set_default_${WarehouseIds.warehouseB}'),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('settings_close_button')));
        await tester.pumpAndSettle();

        expect(find.text('合伙模式一'), findsOneWidget);
        expect(
          (await service.getDefaultWarehouse()).id,
          WarehouseIds.warehouseB,
        );
      },
    );

    testWidgets(
      'syncs auto-filled note across item codes/warehouses, refreshes on barrier dismiss, and avoids blur+step race',
      (tester) async {
        final clock = FakeClock(DateTime.utc(2026, 5, 1, 10, 0));
        final db = createInMemoryTestDatabase(clock: clock);
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: clock,
        );

        final seeded = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 4,
          note: 'A仓档口',
        );

        await _pumpDesktopApp(
          tester,
          session: AppSession(
            database: db,
            storageMode: StorageMode.windowsInstalled,
            deviceId: kTestDeviceId,
            clock: clock,
          ),
        );

        // Typing into inline qty input and immediately tapping + commits 10 then steps to 11.
        final qtyInput = find.byKey(Key('sku_qty_input_${seeded.skuId}'));
        await tester.enterText(qtyInput, '10');
        await tester.tap(find.byKey(Key('sku_inc_${seeded.skuId}')));
        await tester.pumpAndSettle();
        expect(find.text('共 11 件'), findsOneWidget);
        expect(
          (await service.getStyleDetail(seeded.styleId))!.totalQuantity,
          11,
        );

        // Open register dialog: typing 6112 auto-fills 'A仓档口'; changing to 9999 clears it.
        await tester.tap(find.byKey(const Key('top_register_button')));
        await tester.pumpAndSettle();

        final noteFieldFinder = find.byKey(const Key('register_note_field'));
        await tester.enterText(
          find.byKey(const Key('register_item_code_field')),
          '6112',
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(noteFieldFinder).controller!.text,
          'A仓档口',
        );

        // Switching to Warehouse B clears A's auto-filled note.
        await tester.tap(
          find.byKey(const Key('register_warehouse_${WarehouseIds.warehouseB}')),
        );
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(noteFieldFinder).controller!.text, '');

        // Switch back to Warehouse A -> auto-fills again; then change to new itemCode '9999' -> clears.
        await tester.tap(
          find.byKey(const Key('register_warehouse_${WarehouseIds.warehouseA}')),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(noteFieldFinder).controller!.text,
          'A仓档口',
        );

        await tester.enterText(
          find.byKey(const Key('register_item_code_field')),
          '9999',
        );
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(noteFieldFinder).controller!.text, '');

        // Save 9999 via "保存并继续记本款", then dismiss via barrier tap -> main list refreshes.
        await tester.enterText(
          find.byKey(const Key('register_color_field')),
          '米白',
        );
        await tester.enterText(
          find.byKey(const Key('register_size_field')),
          'S',
        );
        await tester.enterText(
          find.byKey(const Key('register_qty_field')),
          '3',
        );
        await tester.tap(find.byKey(const Key('register_save_continue_button')));
        await tester.pumpAndSettle();

        // Dismiss dialog by tapping top-left barrier outside AlertDialog.
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        expect(find.text('9999'), findsOneWidget);
        expect(find.text('米白 · S'), findsOneWidget);
      },
    );
  });
}
