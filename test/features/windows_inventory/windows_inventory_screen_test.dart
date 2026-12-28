import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/theme/app_theme.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/features/windows_inventory/windows_inventory_screen.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_clock.dart';
import '../../support/fake_lan_sync_support.dart';
import '../../support/test_database.dart';

class _ControllableInventoryService extends InventoryService {
  _ControllableInventoryService({
    required super.db,
    required super.deviceId,
    super.clock,
  });

  final List<Completer<void>> listGates = [];
  bool gateListCalls = false;

  Completer<void>? findStyleGate;

  @override
  Future<List<StyleDetail>> listWarehouseInventory({
    required String warehouseId,
    String query = '',
  }) async {
    final result = await super.listWarehouseInventory(
      warehouseId: warehouseId,
      query: query,
    );
    if (gateListCalls) {
      final gate = Completer<void>();
      listGates.add(gate);
      await gate.future;
    }
    return result;
  }

  @override
  Future<Style?> findStyleByItemCode({
    required String warehouseId,
    required String itemCode,
  }) async {
    final gate = findStyleGate;
    if (gate != null && !gate.isCompleted) {
      await gate.future;
    }
    return super.findStyleByItemCode(
      warehouseId: warehouseId,
      itemCode: itemCode,
    );
  }
}

void _setDesktopSurface(WidgetTester tester, Size surfaceSize) {
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _pumpDesktopScreen(
  WidgetTester tester, {
  required InventoryService service,
  LanSyncService? lanSyncService,
  Size surfaceSize = const Size(1280, 800),
  ThemeMode themeMode = ThemeMode.light,
  TextScaler? textScaler,
}) async {
  _setDesktopSurface(tester, surfaceSize);

  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      theme: AppTheme.light(platform: TargetPlatform.windows),
      darkTheme: AppTheme.dark(platform: TargetPlatform.windows),
      themeMode: themeMode,
      builder: textScaler == null
          ? null
          : (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: textScaler),
              child: child!,
            ),
      home: WindowsInventoryScreen(
        inventoryService: service,
        storageMode: StorageMode.windowsInstalled,
        deviceId: kTestDeviceId,
        lanSyncService: lanSyncService,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpDesktopApp(
  WidgetTester tester, {
  required AppSession session,
  Size surfaceSize = const Size(1280, 800),
}) async {
  _setDesktopSurface(tester, surfaceSize);

  await tester.pumpWidget(
    JiuMiInventoryApp(
      targetPlatformOverride: TargetPlatform.windows,
      sessionFuture: Future.value(session),
    ),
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

        // Linked size picker immediately reflects newly saved 'M'; pick it to merge-add 3 more.
        expect(find.byKey(const Key('suggest_size_M')), findsNothing);
        await tester.tap(find.byKey(const Key('register_size_picker_trigger')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('desktop_linked_size_option_M')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('desktop_linked_size_option_M')));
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

    testWidgets(
      'register dialog uppercases ASCII Size input live while preserving cursor and Chinese IME composing',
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

        await tester.tap(find.byKey(const Key('empty_register_first_button')));
        await tester.pumpAndSettle();

        final sizeFinder = find.byKey(const Key('register_size_field'));
        TextEditingController sizeController() =>
            tester.widget<TextField>(sizeFinder).controller!;

        await tester.enterText(sizeFinder, 'm');
        await tester.pump();
        expect(sizeController().text, 'M');

        await tester.enterText(sizeFinder, '2xl');
        await tester.pump();
        expect(sizeController().text, '2XL');

        await tester.enterText(sizeFinder, '160/84a');
        await tester.pump();
        expect(sizeController().text, '160/84A');

        // Insert a lowercase letter in the middle and verify cursor does not jump.
        await tester.tap(sizeFinder);
        await tester.pump();
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: '2L',
            selection: TextSelection.collapsed(offset: 1),
          ),
        );
        await tester.pump();
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: '2xL',
            selection: TextSelection.collapsed(offset: 2),
          ),
        );
        await tester.pump();
        expect(sizeController().text, '2XL');
        expect(
          sizeController().selection,
          const TextSelection.collapsed(offset: 2),
        );

        // Active IME composing text (e.g. pinyin for 均码) must not be rewritten.
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'junma',
            selection: TextSelection.collapsed(offset: 5),
            composing: TextRange(start: 0, end: 5),
          ),
        );
        await tester.pump();
        expect(sizeController().text, 'junma');
        expect(
          sizeController().value.composing,
          const TextRange(start: 0, end: 5),
        );

        // Committing Chinese text keeps it intact.
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: '均码',
            selection: TextSelection.collapsed(offset: 2),
          ),
        );
        await tester.pump();
        expect(sizeController().text, '均码');

        // Mixed ASCII + Chinese uppercases only ASCII letters and persists consistently.
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: '160/84a',
            selection: TextSelection.collapsed(offset: 7),
          ),
        );
        await tester.pump();
        expect(sizeController().text, '160/84A');

        await tester.enterText(
          find.byKey(const Key('register_item_code_field')),
          '7701',
        );
        await tester.enterText(
          find.byKey(const Key('register_color_field')),
          '奶白',
        );
        await tester.enterText(
          find.byKey(const Key('register_qty_field')),
          '6',
        );
        await tester.tap(find.byKey(const Key('register_save_return_button')));
        await tester.pumpAndSettle();

        expect(find.text('7701'), findsOneWidget);
        expect(find.text('奶白 · 160/84A'), findsOneWidget);
      },
    );

    testWidgets(
      'register dialog removes external color/size chips, shows linked style summary, and auto-links colors and (itemCode, color)-filtered sizes in anchored popovers',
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
          itemCode: '6100',
          color: '白色',
          size: 'S',
          quantity: 5,
          note: '十三行旺达',
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6100',
          color: '白色',
          size: 'M',
          quantity: 12,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6100',
          color: '白色',
          size: 'L',
          quantity: 0,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6100',
          color: '黑色',
          size: 'M',
          quantity: 6,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6100',
          color: '黑色',
          size: 'XL',
          quantity: 4,
        );

        await _pumpDesktopScreen(tester, service: service);

        await tester.tap(find.byKey(const Key('top_register_button')));
        await tester.pumpAndSettle();

        // Item Code suggestion chip remains; external Color/Size strips are gone.
        expect(find.byKey(const Key('suggest_item_code_6100')), findsOneWidget);
        expect(find.byKey(const Key('suggest_color_白色')), findsNothing);
        expect(find.byKey(const Key('suggest_size_M')), findsNothing);

        // Entering existing Item Code 6100 shows linked style summary & highlights Color trigger.
        await tester.enterText(
          find.byKey(const Key('register_item_code_field')),
          '6100',
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('register_linked_style_summary')),
          findsOneWidget,
        );
        expect(find.text('已关联：2 色 · 5 规格 · 共 27 件'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('register_color_picker_trigger')),
            matching: find.text('2色'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('register_size_picker_trigger')),
            matching: find.text('先选颜色'),
          ),
          findsOneWidget,
        );

        // Open anchored Color popover.
        await tester.tap(find.byKey(const Key('register_color_picker_trigger')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('desktop_linked_color_popover')),
          findsOneWidget,
        );
        expect(find.text('已有码数：S / M / L'), findsOneWidget);
        expect(find.text('在库 17'), findsOneWidget);
        expect(find.text('已有码数：M / XL'), findsOneWidget);
        expect(find.text('在库 10'), findsOneWidget);

        // Select 白色 -> fills field and closes popover.
        await tester.tap(
          find.byKey(const Key('desktop_linked_color_option_白色')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('desktop_linked_color_popover')),
          findsNothing,
        );
        final colorField = tester.widget<TextField>(
          find.byKey(const Key('register_color_field')),
        );
        expect(colorField.controller?.text, '白色');

        // Size trigger updates to 3码 for (6100, 白色).
        expect(
          find.descendant(
            of: find.byKey(const Key('register_size_picker_trigger')),
            matching: find.text('3码'),
          ),
          findsOneWidget,
        );

        // Open anchored Size popover -> strictly 白色's S/M/L (not XL from 黑色).
        await tester.tap(find.byKey(const Key('register_size_picker_trigger')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('desktop_linked_size_popover')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('desktop_linked_size_option_S')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('desktop_linked_size_option_M')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('desktop_linked_size_option_L')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('desktop_linked_size_option_XL')),
          findsNothing,
        );

        // Zero-stock warning badge on L.
        final zeroBadgeFinder = find.byKey(
          const Key('desktop_linked_zero_stock_badge_L'),
        );
        expect(zeroBadgeFinder, findsOneWidget);
        final zeroBadge = tester.widget<Container>(zeroBadgeFinder);
        final zeroDecoration = zeroBadge.decoration as BoxDecoration;
        expect(zeroDecoration.color, AppTokens.light.warningTint);
        final zeroText = tester.widget<Text>(
          find.descendant(of: zeroBadgeFinder, matching: find.text('在库 0')),
        );
        expect(zeroText.style?.color, AppTokens.light.onWarningTint);

        // Pick L -> fills size field and closes popover.
        await tester.tap(find.byKey(const Key('desktop_linked_size_option_L')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('desktop_linked_size_popover')),
          findsNothing,
        );
        final sizeField = tester.widget<TextField>(
          find.byKey(const Key('register_size_field')),
        );
        expect(sizeField.controller?.text, 'L');

        // Re-open Color popover -> 白色 has check mark; switch to 黑色 -> Size updates to 2码 (M, XL).
        await tester.tap(find.byKey(const Key('register_color_picker_trigger')));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const Key('desktop_linked_color_option_白色')),
            matching: find.byIcon(Icons.check),
          ),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('desktop_linked_color_option_黑色')),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const Key('register_size_picker_trigger')),
            matching: find.text('2码'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('register_size_picker_trigger')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('desktop_linked_size_option_M')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('desktop_linked_size_option_XL')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('desktop_linked_size_option_S')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'register dialog popovers dismiss on outside click and Escape without closing dialog, isolate warehouses/new entries, never auto-open on typing, and refresh on save-and-continue',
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
          itemCode: '6100',
          color: '白色',
          size: 'M',
          quantity: 5,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: '8801',
          color: '米白',
          size: 'L',
          quantity: 4,
        );

        await _pumpDesktopScreen(tester, service: service);

        await tester.tap(find.byKey(const Key('top_register_button')));
        await tester.pumpAndSettle();

        // 1. Empty Item Code -> muted "无记录" triggers and empty hints.
        expect(
          find.descendant(
            of: find.byKey(const Key('register_color_picker_trigger')),
            matching: find.text('无记录'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('register_size_picker_trigger')),
            matching: find.text('无记录'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('register_color_picker_trigger')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('desktop_linked_color_popover')),
          findsOneWidget,
        );
        expect(find.text('请先输入货号，再查看该货号在库颜色。'), findsOneWidget);

        // Dismiss via outside click -> popover closes, dialog stays open.
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('desktop_linked_color_popover')),
          findsNothing,
        );
        expect(find.byKey(const Key('register_item_code_field')), findsOneWidget);

        // 2. New Item Code 9999 -> shows new-style hint, never leaks 6100 or Warehouse B.
        await tester.enterText(
          find.byKey(const Key('register_item_code_field')),
          '9999',
        );
        await tester.pumpAndSettle();
        expect(find.text('新货号（将新建款式）'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('register_color_picker_trigger')),
            matching: find.text('新货号'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('register_size_picker_trigger')),
            matching: find.text('新货号'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('register_color_picker_trigger')));
        await tester.pumpAndSettle();
        expect(
          find.text('当前仓库暂无货号「9999」的颜色记录，请直接手动输入。'),
          findsOneWidget,
        );
        expect(find.text('白色'), findsNothing);
        expect(find.text('米白'), findsNothing);

        // Dismiss via Escape key -> popover closes, dialog stays open.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('desktop_linked_color_popover')),
          findsNothing,
        );
        expect(find.byKey(const Key('register_item_code_field')), findsOneWidget);

        // 3. Existing Item Code 6100 with empty Color -> Size popover prompts to pick color first.
        await tester.enterText(
          find.byKey(const Key('register_item_code_field')),
          '6100',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('register_size_picker_trigger')));
        await tester.pumpAndSettle();
        expect(
          find.text('请先选择或输入「6100」的颜色，以查看该颜色在库码数。'),
          findsOneWidget,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        // 4. Typing a new Color directly never auto-opens any popover; Size shows "新颜色" and empty hint.
        await tester.enterText(
          find.byKey(const Key('register_color_field')),
          '藏青',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('desktop_linked_color_popover')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('desktop_linked_size_popover')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('register_size_picker_trigger')),
            matching: find.text('新颜色'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('register_size_picker_trigger')));
        await tester.pumpAndSettle();
        expect(
          find.text('「6100 · 藏青」在当前仓库暂无已有码数，请直接手动输入新码数。'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('desktop_linked_size_option_M')),
          findsNothing,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        // 5. Warehouse isolation: switching to Warehouse B clears Warehouse A's 6100 linkage.
        await tester.tap(
          find.byKey(const Key('register_warehouse_${WarehouseIds.warehouseB}')),
        );
        await tester.pumpAndSettle();
        expect(find.text('新货号（将新建款式）'), findsOneWidget);

        // Switch back to Warehouse A -> restores 6100 linkage.
        await tester.tap(
          find.byKey(const Key('register_warehouse_${WarehouseIds.warehouseA}')),
        );
        await tester.pumpAndSettle();
        expect(find.text('已关联：1 色 · 1 规格 · 共 5 件'), findsOneWidget);

        // 6. Save & Continue immediately refreshes linked style summary and Size popover.
        await tester.enterText(
          find.byKey(const Key('register_size_field')),
          'xl',
        );
        await tester.enterText(
          find.byKey(const Key('register_qty_field')),
          '3',
        );
        await tester.tap(find.byKey(const Key('register_save_continue_button')));
        await tester.pumpAndSettle();

        expect(find.text('已关联：2 色 · 2 规格 · 共 8 件'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('register_color_picker_trigger')),
            matching: find.text('2色'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('register_size_picker_trigger')),
            matching: find.text('1码'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('register_size_picker_trigger')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('desktop_linked_size_option_XL')),
          findsOneWidget,
        );
        expect(find.text('在库 3'), findsOneWidget);
      },
    );


    testWidgets(
      'drops stale async responses during fast warehouse switching and rapid search typing',
      (tester) async {
        final clock = FakeClock(DateTime.utc(2026, 5, 1, 10, 0));
        final db = createInMemoryTestDatabase(clock: clock);
        addTearDown(db.close);
        final service = _ControllableInventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: clock,
        );

        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 10,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: '8801',
          color: '米白',
          size: 'L',
          quantity: 5,
        );

        await _pumpDesktopScreen(tester, service: service);
        expect(find.text('6112'), findsOneWidget);

        // 1. Rapid warehouse switch A -> B -> A: resolve A first, then stale B last.
        service.gateListCalls = true;
        await tester.tap(find.text('仓库 B'));
        await tester.pump();
        await tester.tap(find.text('仓库 A'));
        await tester.pump();

        expect(service.listGates, hasLength(2));
        // Resolve the newer request (Warehouse A) first.
        service.listGates[1].complete();
        await tester.pump();
        // Now resolve the stale Warehouse B request.
        service.listGates[0].complete();
        await tester.pumpAndSettle();

        expect(find.text('6112'), findsOneWidget);
        expect(find.text('8801'), findsNothing);

        // 2. Rapid search typing: '6112' -> '9999', resolve '9999' first, stale '6112' last.
        service.listGates.clear();
        final searchField = find.byKey(const Key('desktop_search_field'));
        await tester.enterText(searchField, '6112');
        await tester.pump();
        await tester.enterText(searchField, '9999');
        await tester.pump();

        expect(service.listGates, hasLength(2));
        service.listGates[1].complete();
        await tester.pump();
        service.listGates[0].complete();
        await tester.pumpAndSettle();

        expect(find.text('未找到匹配的库存记录'), findsOneWidget);
        expect(find.text('6112'), findsNothing);
      },
    );

    testWidgets(
      'preserves existing style note if user submits before async note auto-fill completes',
      (tester) async {
        final clock = FakeClock(DateTime.utc(2026, 5, 1, 10, 0));
        final db = createInMemoryTestDatabase(clock: clock);
        addTearDown(db.close);
        final service = _ControllableInventoryService(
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

        await _pumpDesktopScreen(tester, service: service);

        final pendingLookup = Completer<void>();
        service.findStyleGate = pendingLookup;

        await tester.tap(find.byKey(const Key('top_register_button')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('register_item_code_field')),
          '6112',
        );
        await tester.enterText(
          find.byKey(const Key('register_color_field')),
          '白色',
        );
        await tester.enterText(
          find.byKey(const Key('register_size_field')),
          'L',
        );
        await tester.enterText(
          find.byKey(const Key('register_qty_field')),
          '2',
        );

        // Submit while note auto-fill lookup is still in flight and note box is empty.
        await tester.tap(find.byKey(const Key('register_save_return_button')));
        await tester.pumpAndSettle();

        pendingLookup.complete();
        await tester.pumpAndSettle();

        final detail = await service.getStyleDetail(seeded.styleId);
        expect(detail, isNotNull);
        expect(detail!.style.note, 'A仓档口');
        expect(detail.skus, hasLength(2));
      },
    );

    testWidgets(
      'does not show duplicate SnackBar when canceling after save-and-continue, but shows once on save-and-return',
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

        // Open register dialog, save-and-continue, then tap Cancel.
        await tester.tap(find.byKey(const Key('empty_register_first_button')));
        await tester.pumpAndSettle();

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
          '3',
        );
        await tester.tap(find.byKey(const Key('register_save_continue_button')));
        await tester.pumpAndSettle();
        expect(find.text('已保存'), findsOneWidget);

        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        // Main screen refreshed with the saved item, with NO duplicate SnackBar.
        expect(find.text('6112'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);

        // Save-and-return still shows a single completion SnackBar.
        await tester.tap(find.byKey(const Key('top_register_button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('register_item_code_field')),
          '6112',
        );
        await tester.enterText(
          find.byKey(const Key('register_color_field')),
          '白色',
        );
        await tester.enterText(
          find.byKey(const Key('register_size_field')),
          'L',
        );
        await tester.enterText(
          find.byKey(const Key('register_qty_field')),
          '2',
        );
        await tester.tap(find.byKey(const Key('register_save_return_button')));
        await tester.pumpAndSettle();

        expect(find.byType(SnackBar), findsOneWidget);
        expect(find.text('已登记库存'), findsOneWidget);
      },
    );

    testWidgets(
      'warehouse settings dialog scrolls cleanly without overflow on short window heights',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);

        await _pumpDesktopApp(
          tester,
          surfaceSize: const Size(900, 320),
          session: AppSession(
            database: db,
            storageMode: StorageMode.windowsInstalled,
            deviceId: kTestDeviceId,
          ),
        );

        await tester.tap(find.byKey(const Key('top_settings_button')));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('仓库与本机设置'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(SingleChildScrollView),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'reverts invalid empty inline quantity on blur, switches warehouse on non-active registration, shows localized dialog errors, and lays out narrow top bar cleanly',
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
        );
        final secondSku = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'L',
          quantity: 2,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6113',
          color: '白色',
          size: 'S',
          quantity: 1,
        );

        // Narrow desktop viewport triggers two-row top bar without overflow.
        await _pumpDesktopApp(
          tester,
          surfaceSize: const Size(820, 720),
          session: AppSession(
            database: db,
            storageMode: StorageMode.windowsInstalled,
            deviceId: kTestDeviceId,
            clock: clock,
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('desktop_search_field')), findsOneWidget);
        expect(find.byKey(const Key('top_register_button')), findsOneWidget);

        // 1. Inline invalid/empty quantity reverts on blur without altering DB.
        final qtyInput = find.byKey(Key('sku_qty_input_${first.skuId}'));
        await tester.enterText(qtyInput, '');
        await tester.tap(find.byKey(const Key('desktop_search_field')));
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(qtyInput).controller!.text, '4');
        expect(
          (await service.getStyleDetail(first.styleId))!
              .skus
              .firstWhere((s) => s.sku.id == first.skuId)
              .onHandQuantity,
          4,
        );

        // 2. Register dialog validation error banner + non-active warehouse switch.
        await tester.tap(find.byKey(const Key('top_register_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('register_save_return_button')));
        await tester.pumpAndSettle();
        expect(find.text('货号不能为空'), findsOneWidget);

        // Select Warehouse B while currently viewing Warehouse A, then save.
        await tester.tap(
          find.byKey(const Key('register_warehouse_${WarehouseIds.warehouseB}')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('register_item_code_field')),
          '8801',
        );
        await tester.enterText(
          find.byKey(const Key('register_color_field')),
          '米白',
        );
        await tester.enterText(
          find.byKey(const Key('register_size_field')),
          'XL',
        );
        await tester.enterText(
          find.byKey(const Key('register_qty_field')),
          '6',
        );
        await tester.tap(find.byKey(const Key('register_save_return_button')));
        await tester.pumpAndSettle();

        // Main screen switched active warehouse to Warehouse B and shows 8801.
        expect(find.text('8801'), findsOneWidget);
        expect(find.text('米白 · XL'), findsOneWidget);
        expect(find.text('6112'), findsNothing);

        // Switch back to Warehouse A to verify Edit Style / Edit SKU / Rename Warehouse error banners.
        await tester.tap(find.text('仓库 A'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(Key('style_edit_${first.styleId}')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('edit_style_item_code_field')),
          '6113',
        );
        await tester.tap(find.byKey(const Key('edit_style_save_button')));
        await tester.pumpAndSettle();
        expect(find.text('当前仓库已存在货号「6113」，无法重复命名'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(Key('sku_edit_${secondSku.skuId}')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('edit_sku_size_field')),
          'M',
        );
        await tester.tap(find.byKey(const Key('edit_sku_save_button')));
        await tester.pumpAndSettle();
        expect(find.text('该货号下已存在「黑色 / M」规格，无法重复命名'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('top_settings_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('settings_rename_${WarehouseIds.warehouseA}')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('rename_warehouse_field')),
          '仓库 B',
        );
        await tester.tap(find.byKey(const Key('rename_warehouse_save_button')));
        await tester.pumpAndSettle();
        expect(find.text('已存在同名仓库「仓库 B」'), findsOneWidget);
      },
    );

    group('multi-warehouse creation & overflow-safe top bar', () {
      testWidgets(
        'adds a warehouse from Warehouse Settings dialog with validation',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: FakeClock(DateTime.utc(2026, 12, 15)),
          );

          await _pumpDesktopScreen(tester, service: service);

          await tester.tap(find.byKey(const Key('top_settings_button')));
          await tester.pumpAndSettle();

          await tester.tap(
            find.byKey(const Key('windows_settings_add_warehouse_button')),
          );
          await tester.pumpAndSettle();

          // Blank name validation
          await tester.tap(
            find.byKey(const Key('create_warehouse_save_button')),
          );
          await tester.pumpAndSettle();
          expect(find.text('仓库名称不能为空'), findsOneWidget);

          // Duplicate name validation
          await tester.enterText(
            find.byKey(const Key('create_warehouse_field')),
            '仓库 A',
          );
          await tester.tap(
            find.byKey(const Key('create_warehouse_save_button')),
          );
          await tester.pumpAndSettle();
          expect(find.text('已存在同名仓库「仓库 A」'), findsOneWidget);

          // Valid creation
          await tester.enterText(
            find.byKey(const Key('create_warehouse_field')),
            '深圳南油仓',
          );
          await tester.tap(
            find.byKey(const Key('create_warehouse_save_button')),
          );
          await tester.pumpAndSettle();

          expect(find.text('深圳南油仓'), findsOneWidget);

          // Close settings -> new warehouse tab appears in top bar
          await tester.tap(find.byKey(const Key('settings_close_button')));
          await tester.pumpAndSettle();

          expect(find.text('深圳南油仓'), findsOneWidget);
        },
      );

      testWidgets(
        'adds a warehouse from top bar and renders 8 warehouses without overflow on wide and narrow windows',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: FakeClock(DateTime.utc(2026, 12, 15)),
          );

          for (var i = 1; i <= 6; i++) {
            await service.createWarehouse(name: '合作分仓 $i');
          }

          // Wide desktop window (1280x800) with 8 warehouses
          await _pumpDesktopScreen(
            tester,
            service: service,
            surfaceSize: const Size(1280, 800),
          );
          expect(tester.takeException(), isNull);
          expect(find.byKey(const Key('desktop_search_field')), findsOneWidget);
          expect(find.byKey(const Key('top_register_button')), findsOneWidget);
          expect(find.byKey(const Key('top_settings_button')), findsOneWidget);
          expect(
            find.byKey(const Key('top_add_warehouse_button')),
            findsOneWidget,
          );

          // Narrower desktop window (960x700) still renders without overflow
          tester.view.physicalSize = const Size(960, 700);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Add a 9th warehouse via the top bar shortcut
          await tester.tap(find.byKey(const Key('top_add_warehouse_button')));
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const Key('create_warehouse_field')),
            '退货中转仓',
          );
          await tester.tap(
            find.byKey(const Key('create_warehouse_save_button')),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          final all = await service.listWarehouses();
          expect(all.any((w) => w.name == '退货中转仓'), isTrue);
        },
      );
    });

    group('warehouse soft delete', () {
      testWidgets(
        'deletes non-empty Default Warehouse with impact summary confirmation, disables delete on last remaining Warehouse, and auto-switches active tab',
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
            itemCode: 'WIN-A1',
            color: '黑色',
            size: 'M',
            quantity: 8,
          );
          await service.registerStock(
            warehouseId: WarehouseIds.warehouseB,
            itemCode: 'WIN-B2',
            color: '白色',
            size: 'L',
            quantity: 3,
          );

          await _pumpDesktopScreen(tester, service: service);
          expect(find.text('WIN-A1'), findsOneWidget);

          // Open Warehouse Settings dialog.
          await tester.tap(find.byKey(const Key('top_settings_button')));
          await tester.pumpAndSettle();

          // Tap delete on Default Warehouse A.
          final deleteABtn = find.byKey(
            const Key('settings_delete_${WarehouseIds.warehouseA}'),
          );
          expect(deleteABtn, findsOneWidget);
          await tester.tap(deleteABtn);
          await tester.pumpAndSettle();

          // Confirmation dialog explicitly states Style count (1) and On-Hand Quantity (8).
          expect(find.text('确认删除仓库？'), findsOneWidget);
          expect(
            find.text('将删除仓库「仓库 A」及其下 1 个货号（共 8 件）。'),
            findsOneWidget,
          );
          expect(find.textContaining('历史库存变动记录仍会保留'), findsNothing);

          // Confirm delete.
          await tester.tap(find.byKey(const Key('confirm_delete_button')));
          await tester.pumpAndSettle();

          // Warehouse A removed; Warehouse B delete button disabled (last remaining).
          expect(
            find.byKey(const Key('settings_delete_${WarehouseIds.warehouseA}')),
            findsNothing,
          );
          final deleteBBtn = find.byKey(
            const Key('settings_delete_${WarehouseIds.warehouseB}'),
          );
          expect(deleteBBtn, findsOneWidget);
          expect(tester.widget<IconButton>(deleteBBtn).onPressed, isNull);

          // Close Settings dialog -> main screen auto-switches to Warehouse B showing WIN-B2.
          await tester.tap(find.byKey(const Key('settings_close_button')));
          await tester.pumpAndSettle();

          expect(find.text('WIN-B2'), findsOneWidget);
          expect(find.text('WIN-A1'), findsNothing);
        },
      );

      testWidgets(
        'reloads warehouses and switches away from deleted active Warehouse even when settings dialog is dismissed via backdrop or About tile',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: FakeClock(DateTime.utc(2026, 12, 15)),
          );

          final whC = await service.createWarehouse(name: '仓库 C');
          await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'DEL-A',
            color: '黑色',
            size: 'M',
            quantity: 2,
          );
          await service.registerStock(
            warehouseId: WarehouseIds.warehouseB,
            itemCode: 'KEEP-B',
            color: '白色',
            size: 'L',
            quantity: 5,
          );
          await service.registerStock(
            warehouseId: whC.id,
            itemCode: 'KEEP-C',
            color: '卡其',
            size: 'XL',
            quantity: 1,
          );

          await _pumpDesktopScreen(tester, service: service);
          expect(find.text('DEL-A'), findsOneWidget);

          // 1. Delete active Warehouse A and dismiss dialog via backdrop tap (pop null).
          await tester.tap(find.byKey(const Key('top_settings_button')));
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const Key('settings_delete_${WarehouseIds.warehouseA}')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('confirm_delete_button')));
          await tester.pumpAndSettle();

          // Dismiss via backdrop outside AlertDialog.
          await tester.tapAt(const Offset(10, 10));
          await tester.pumpAndSettle();

          expect(find.text('KEEP-B'), findsOneWidget);
          expect(find.text('DEL-A'), findsNothing);

          // 2. Delete active Warehouse B and leave via About tile (pop false).
          await tester.tap(find.byKey(const Key('top_settings_button')));
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const Key('settings_delete_${WarehouseIds.warehouseB}')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('confirm_delete_button')));
          await tester.pumpAndSettle();

          await tester.tap(
            find.byKey(const Key('windows_settings_about_tile')),
          );
          await tester.pumpAndSettle();

          // Pop About page back to main screen.
          await tester.tap(find.byIcon(Icons.arrow_back));
          await tester.pumpAndSettle();

          expect(find.text('KEEP-C'), findsOneWidget);
          expect(find.text('KEEP-B'), findsNothing);
        },
      );
    });

    group('live refresh on incoming background LAN Sync', () {
      HttpOverrides? previousHttpOverrides;

      setUp(() {
        previousHttpOverrides = HttpOverrides.current;
        HttpOverrides.global = null;
      });

      tearDown(() {
        HttpOverrides.global = previousHttpOverrides;
      });

      testWidgets(
        'immediately refreshes inventory, warehouse bar, and falls back from soft-deleted active warehouse with toast when receivedCount > 0',
        (tester) async {
          final clockHost = FakeClock(DateTime.utc(2026, 12, 15, 10));
          final clockClient = FakeClock(DateTime.utc(2026, 12, 15, 10));
          final dbHost = createInMemoryTestDatabase(
            deviceId: kTestDeviceId,
            clock: clockHost,
          );
          final dbClient = createInMemoryTestDatabase(
            deviceId: 'android-client-1',
            clock: clockClient,
          );
          addTearDown(dbHost.close);
          addTearDown(dbClient.close);
          await dbHost.listWarehouses();
          await dbClient.listWarehouses();

          final inventoryHost = InventoryService(
            db: dbHost,
            deviceId: kTestDeviceId,
            clock: clockHost,
          );
          final inventoryClient = InventoryService(
            db: dbClient,
            deviceId: 'android-client-1',
            clock: clockClient,
          );

          final hostSync = LanSyncService(
            db: dbHost,
            deviceId: kTestDeviceId,
            deviceName: 'Windows-PC',
            peerStore: SyncPeerStore(
              filePath: '/mem/win_live_host_peers.json',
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
            deviceId: 'android-client-1',
            deviceName: 'Android-Phone',
            peerStore: SyncPeerStore(
              filePath: '/mem/win_live_client_peers.json',
              platformIO: InMemoryPeerIO(),
            ),
            clock: clockClient,
            discoveryTransport: NoopDiscoveryTransport(),
          );
          addTearDown(hostSync.dispose);
          addTearDown(clientSync.dispose);

          final session = await tester.runAsync(() => hostSync.startHost());

          await _pumpDesktopScreen(
            tester,
            service: inventoryHost,
            lanSyncService: hostSync,
          );
          expect(find.text('LIVE-901'), findsNothing);

          // 1. Phone adds a Style in Warehouse A and a new Warehouse C, then syncs.
          clockClient.advance(const Duration(minutes: 1));
          await inventoryClient.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'LIVE-901',
            color: '黑色',
            size: 'M',
            quantity: 9,
          );
          await inventoryClient.createWarehouse(name: '手机新建仓');

          await tester.runAsync(
            () => clientSync.syncWithPairCode(
              host: session!.host,
              port: session.port,
              pairCode: session.pairCode,
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('LIVE-901'), findsOneWidget);
          expect(find.text('共 9 件'), findsOneWidget);
          expect(find.text('手机新建仓'), findsOneWidget);
          expect(find.text('已接收来自 Android-Phone 的同步'), findsOneWidget);

          // 2. Phone soft-deletes Warehouse A (currently active on Windows) and adds stock to Warehouse B.
          clockClient.advance(const Duration(minutes: 2));
          await inventoryClient.registerStock(
            warehouseId: WarehouseIds.warehouseB,
            itemCode: 'FALLBACK-B',
            color: '白色',
            size: 'L',
            quantity: 4,
          );
          await inventoryClient.softDeleteWarehouse(WarehouseIds.warehouseA);

          final peers = await clientSync.listRememberedPeers();
          await tester.runAsync(() => clientSync.syncWithPeer(peers.first));
          await tester.pumpAndSettle();

          // Windows automatically switches away from deleted Warehouse A to remaining Warehouse B.
          expect(
            find.byKey(const Key('warehouse_tab_${WarehouseIds.warehouseA}')),
            findsNothing,
          );
          expect(find.text('FALLBACK-B'), findsOneWidget);
          expect(find.text('LIVE-901'), findsNothing);
        },
      );

      testWidgets(
        'does not show incoming sync toast when receivedCount == 0',
        (tester) async {
          final clockHost = FakeClock(DateTime.utc(2026, 12, 15, 10));
          final clockClient = FakeClock(DateTime.utc(2026, 12, 15, 10));
          final dbHost = createInMemoryTestDatabase(
            deviceId: kTestDeviceId,
            clock: clockHost,
          );
          final dbClient = createInMemoryTestDatabase(
            deviceId: 'android-client-noop',
            clock: clockClient,
          );
          addTearDown(dbHost.close);
          addTearDown(dbClient.close);
          await dbHost.listWarehouses();
          await dbClient.listWarehouses();

          final inventoryHost = InventoryService(
            db: dbHost,
            deviceId: kTestDeviceId,
            clock: clockHost,
          );

          final hostSync = LanSyncService(
            db: dbHost,
            deviceId: kTestDeviceId,
            deviceName: 'Windows-PC',
            peerStore: SyncPeerStore(
              filePath: '/mem/win_noop_host_peers.json',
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
            deviceId: 'android-client-noop',
            deviceName: 'Android-Quiet',
            peerStore: SyncPeerStore(
              filePath: '/mem/win_noop_client_peers.json',
              platformIO: InMemoryPeerIO(),
            ),
            clock: clockClient,
            discoveryTransport: NoopDiscoveryTransport(),
          );
          addTearDown(hostSync.dispose);
          addTearDown(clientSync.dispose);

          final session = await tester.runAsync(() => hostSync.startHost());
          // Initial pairing sync before Windows screen opens so both DBs are already in sync.
          await tester.runAsync(
            () => clientSync.syncWithPairCode(
              host: session!.host,
              port: session.port,
              pairCode: session.pairCode,
            ),
          );

          await _pumpDesktopScreen(
            tester,
            service: inventoryHost,
            lanSyncService: hostSync,
          );

          // Second sync with zero new records from client -> receivedCount == 0.
          final peers = await clientSync.listRememberedPeers();
          final summary =
              await tester.runAsync(() => clientSync.syncWithPeer(peers.first));
          expect(summary!.sentCount, 0);
          await tester.pumpAndSettle();

          expect(find.textContaining('已接收来自'), findsNothing);
        },
      );
    });

    testWidgets(
      'streamlined desktop copy omits redundant subtitles, jargon hints, and duplicate add-warehouse tooltip',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 19)),
        );

        await _pumpDesktopScreen(tester, service: service);

        // Empty warehouse shows headline + CTA without developer subtitle.
        expect(find.text('当前仓库暂无库存记录'), findsOneWidget);
        expect(find.textContaining('已完成离线数据库初始化'), findsNothing);

        // Search placeholder omits parenthetical "(空格分词)".
        final searchField = tester.widget<TextField>(
          find.byKey(const Key('desktop_search_field')),
        );
        expect(searchField.decoration?.hintText, '搜索货号、颜色、码数或备注');

        // "新增仓库" button has no redundant Tooltip ancestor.
        expect(
          find.ancestor(
            of: find.byKey(const Key('top_add_warehouse_button')),
            matching: find.byType(Tooltip),
          ),
          findsNothing,
        );

        // Registration dialog omits "非负整数" and "货号级".
        await tester.tap(find.byKey(const Key('top_register_button')));
        await tester.pumpAndSettle();
        final qtyField = tester.widget<TextField>(
          find.byKey(const Key('register_qty_field')),
        );
        expect(qtyField.decoration?.hintText, isNull);
        expect(find.text('备注（可选）'), findsOneWidget);
        expect(find.textContaining('货号级'), findsNothing);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        // Settings dialog omits redundant tile subtitles.
        await tester.tap(find.byKey(const Key('top_settings_button')));
        await tester.pumpAndSettle();
        expect(find.text('本地 .jmbak 备份与恢复'), findsNothing);
        expect(find.textContaining('离线优先极简服装库存本'), findsNothing);
      },
    );

    group('custom Style drag-to-reorder', () {
      testWidgets(
        'renders drag handles when not searching, persists dragged order across reloads, keeps order on qty edit, and hides handles while searching',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: FakeClock(DateTime.utc(2026, 12, 19)),
          );

          // Register 3 styles -> top-insertion order: S-3 (qty 1), S-2 (qty 5), S-1 (qty 20).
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

          await _pumpDesktopScreen(tester, service: service);

          // 1. All 3 drag handles render when not searching.
          final handleS1 = find.byKey(Key('style_drag_handle_${s1.styleId}'));
          final handleS2 = find.byKey(Key('style_drag_handle_${s2.styleId}'));
          final handleS3 = find.byKey(Key('style_drag_handle_${s3.styleId}'));
          expect(handleS1, findsOneWidget);
          expect(handleS2, findsOneWidget);
          expect(handleS3, findsOneWidget);

          final cardS1 = find.byKey(Key('style_card_${s1.styleId}'));
          final cardS2 = find.byKey(Key('style_card_${s2.styleId}'));
          final cardS3 = find.byKey(Key('style_card_${s3.styleId}'));

          // Initial vertical order: S-3 above S-2 above S-1.
          expect(
            tester.getTopLeft(cardS3).dy,
            lessThan(tester.getTopLeft(cardS2).dy),
          );
          expect(
            tester.getTopLeft(cardS2).dy,
            lessThan(tester.getTopLeft(cardS1).dy),
          );

          // 2. Increment S-1 quantity (+) -> order must NOT change.
          await tester.tap(find.byKey(Key('sku_inc_${s1.skuId}')));
          await tester.pumpAndSettle();
          expect(
            tester.getTopLeft(cardS3).dy,
            lessThan(tester.getTopLeft(cardS2).dy),
          );
          expect(
            tester.getTopLeft(cardS2).dy,
            lessThan(tester.getTopLeft(cardS1).dy),
          );

          // 3. Drag S-1 (bottom) up above S-3 (top) using its drag handle.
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
          await tester.pumpAndSettle();

          // S-1 is now above S-3, which is above S-2.
          expect(
            tester.getTopLeft(cardS1).dy,
            lessThan(tester.getTopLeft(cardS3).dy),
          );
          expect(
            tester.getTopLeft(cardS3).dy,
            lessThan(tester.getTopLeft(cardS2).dy),
          );

          // Verify persisted in DB.
          final persisted = await service.listWarehouseInventory(
            warehouseId: WarehouseIds.warehouseA,
          );
          expect(
            persisted.map((d) => d.style.itemCode).toList(),
            ['S-1', 'S-3', 'S-2'],
          );

          // 4. Entering a search query hides drag handles and disables ReorderableListView.
          await tester.enterText(
            find.byKey(const Key('desktop_search_field')),
            'S-',
          );
          await tester.pumpAndSettle();
          expect(handleS1, findsNothing);
          expect(handleS2, findsNothing);
          expect(handleS3, findsNothing);
          expect(find.byType(ReorderableListView), findsNothing);

          // Clearing search restores drag handles and persisted order.
          await tester.enterText(
            find.byKey(const Key('desktop_search_field')),
            '',
          );
          await tester.pumpAndSettle();
          expect(handleS1, findsOneWidget);
          expect(handleS2, findsOneWidget);
          expect(handleS3, findsOneWidget);

          // 5. Re-pumping a fresh WindowsInventoryScreen preserves the dragged order.
          await _pumpDesktopScreen(tester, service: service);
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
    });

    group('desktop toolbar hierarchy, accessibility & keyboard workflow', () {
      testWidgets(
        'renders Register Stock as sole prominent FilledButton in top bar, uses lighter secondary actions, and applies token canvas background',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(db: db, deviceId: kTestDeviceId);
          await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6112',
            color: '黑色',
            size: 'M',
            quantity: 5,
          );

          await _pumpDesktopScreen(
            tester,
            service: service,
            themeMode: ThemeMode.light,
          );

          // Scaffold uses neutral token canvas (not legacy #F5F7F6).
          final lightScaffold = tester.widget<Scaffold>(find.byType(Scaffold));
          expect(lightScaffold.backgroundColor, AppTokens.light.canvas);

          // Register Stock is the only FilledButton in the top bar (and on screen when inventory is non-empty).
          expect(find.byType(FilledButton), findsOneWidget);
          expect(
            tester.widget(find.byKey(const Key('top_register_button'))),
            isA<FilledButton>(),
          );

          // Secondary top-bar actions use lighter TextButton styling instead of OutlinedButton.
          for (final key in const [
            Key('top_export_button'),
            Key('top_lan_sync_button'),
            Key('top_settings_button'),
            Key('top_add_warehouse_button'),
          ]) {
            expect(find.byKey(key), findsOneWidget);
            expect(tester.widget(find.byKey(key)), isA<TextButton>());
          }

          // Dark appearance uses dark token canvas.
          await _pumpDesktopScreen(
            tester,
            service: service,
            themeMode: ThemeMode.dark,
          );
          final darkScaffold = tester.widget<Scaffold>(find.byType(Scaffold));
          expect(darkScaffold.backgroundColor, AppTokens.dark.canvas);
        },
      );

      testWidgets(
        'exposes button and selected Semantics on Warehouse tabs and updates selection state',
        (tester) async {
          final semantics = tester.ensureSemantics();
          try {
            final db = createInMemoryTestDatabase();
            addTearDown(db.close);
            final service = InventoryService(db: db, deviceId: kTestDeviceId);

            await _pumpDesktopScreen(tester, service: service);

            final tabAFinder = find.byKey(
              const Key('warehouse_tab_${WarehouseIds.warehouseA}'),
            );
            final tabBFinder = find.byKey(
              const Key('warehouse_tab_${WarehouseIds.warehouseB}'),
            );

            expect(
              tester.getSemantics(tabAFinder),
              matchesSemantics(
                label: '仓库 A',
                isButton: true,
                hasSelectedState: true,
                isSelected: true,
                isFocusable: true,
                hasTapAction: true,
                hasFocusAction: true,
              ),
            );
            expect(
              tester.getSemantics(tabBFinder),
              matchesSemantics(
                label: '仓库 B',
                isButton: true,
                hasSelectedState: true,
                isSelected: false,
                isFocusable: true,
                hasTapAction: true,
                hasFocusAction: true,
              ),
            );

            // Switching to Warehouse B updates selected semantics cleanly.
            await tester.tap(tabBFinder);
            await tester.pumpAndSettle();

            expect(
              tester.getSemantics(tabAFinder),
              matchesSemantics(
                label: '仓库 A',
                isButton: true,
                hasSelectedState: true,
                isSelected: false,
                isFocusable: true,
                hasTapAction: true,
                hasFocusAction: true,
              ),
            );
            expect(
              tester.getSemantics(tabBFinder),
              matchesSemantics(
                label: '仓库 B',
                isButton: true,
                hasSelectedState: true,
                isSelected: true,
                isFocusable: true,
                hasTapAction: true,
                hasFocusAction: true,
              ),
            );
          } finally {
            semantics.dispose();
          }
        },
      );

      testWidgets(
        'grows desktop search field without clipping or overflow under 2.0x text scaling',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(db: db, deviceId: kTestDeviceId);

          // Wide desktop viewport at 2.0x text scale.
          await _pumpDesktopScreen(
            tester,
            service: service,
            surfaceSize: const Size(1440, 900),
            textScaler: const TextScaler.linear(2.0),
          );
          expect(tester.takeException(), isNull);

          final searchFinder = find.byKey(const Key('desktop_search_field'));
          expect(searchFinder, findsOneWidget);
          expect(tester.getSize(searchFinder).height, greaterThan(40));

          // Narrow desktop viewport at 2.0x text scale.
          await _pumpDesktopScreen(
            tester,
            service: service,
            surfaceSize: const Size(820, 800),
            textScaler: const TextScaler.linear(2.0),
          );
          expect(tester.takeException(), isNull);
          expect(tester.getSize(searchFinder).height, greaterThan(40));
        },
      );

      testWidgets(
        'supports Ctrl+F, Esc, and Ctrl+N keyboard shortcuts and surfaces shortcut hints in tooltips',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(db: db, deviceId: kTestDeviceId);
          await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6112',
            color: '黑色',
            size: 'M',
            quantity: 5,
          );
          await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '8801',
            color: '白色',
            size: 'L',
            quantity: 3,
          );

          await _pumpDesktopScreen(tester, service: service);

          // Tooltips surface keyboard shortcut hints.
          final registerTooltip = tester.widget<Tooltip>(
            find.ancestor(
              of: find.byKey(const Key('top_register_button')),
              matching: find.byType(Tooltip),
            ),
          );
          expect(registerTooltip.message, contains('Ctrl+N'));

          final searchTooltip = tester.widget<Tooltip>(
            find.ancestor(
              of: find.byKey(const Key('desktop_search_field')),
              matching: find.byType(Tooltip),
            ),
          );
          expect(searchTooltip.message, contains('Ctrl+F'));

          Future<void> pressCtrlCombo(LogicalKeyboardKey key) async {
            await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
            await tester.sendKeyDownEvent(key);
            await tester.sendKeyUpEvent(key);
            await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
            await tester.pumpAndSettle();
          }

          final searchFinder = find.byKey(const Key('desktop_search_field'));
          TextField searchField() => tester.widget<TextField>(searchFinder);

          // 1. Ctrl+F focuses desktop search field.
          expect(searchField().focusNode?.hasFocus, isFalse);
          await pressCtrlCombo(LogicalKeyboardKey.keyF);
          expect(searchField().focusNode?.hasFocus, isTrue);

          // Filter inventory and move cursor to end, then press Ctrl+F again to select all.
          await tester.enterText(searchFinder, '6112');
          await tester.pumpAndSettle();
          expect(find.text('6112'), findsWidgets);
          expect(find.text('8801'), findsNothing);

          searchField().controller!.selection = const TextSelection.collapsed(
            offset: 4,
          );
          await pressCtrlCombo(LogicalKeyboardKey.keyF);
          expect(searchField().focusNode?.hasFocus, isTrue);
          expect(
            searchField().controller!.selection,
            const TextSelection(baseOffset: 0, extentOffset: 4),
          );

          // 2. First Esc clears active search query and restores full list.
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(searchField().controller!.text, isEmpty);
          expect(find.text('8801'), findsOneWidget);

          // 3. Second Esc when search is empty dismisses input focus.
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(searchField().focusNode?.hasFocus, isFalse);

          // 4. Ctrl+N opens the stock registration dialog even after Esc unfocused input.
          await pressCtrlCombo(LogicalKeyboardKey.keyN);
          expect(
            find.byKey(const Key('register_item_code_field')),
            findsOneWidget,
          );
        },
      );
    });
  });
}
