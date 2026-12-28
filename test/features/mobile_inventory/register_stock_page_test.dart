import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/theme/app_theme.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/features/mobile_inventory/register_stock_page.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_clock.dart';
import '../../support/test_database.dart';

void _setPhoneSurface(WidgetTester tester, Size surfaceSize) {
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _pumpRegisterStockPage(
  WidgetTester tester, {
  required InventoryService service,
  required List<Warehouse> warehouses,
  String initialWarehouseId = WarehouseIds.warehouseA,
  String? initialItemCode,
  String? initialNote,
  Size surfaceSize = const Size(390, 844),
  Brightness brightness = Brightness.light,
  TextScaler textScaler = TextScaler.noScaling,
  void Function(RegisterStockPageResult? result)? onPopped,
}) async {
  _setPhoneSurface(tester, surfaceSize);

  final theme = brightness == Brightness.dark
      ? AppTheme.dark(platform: TargetPlatform.android)
      : AppTheme.light(platform: TargetPlatform.android);

  Widget page = RegisterStockPage(
    inventoryService: service,
    warehouses: warehouses,
    initialWarehouseId: initialWarehouseId,
    initialItemCode: initialItemCode,
    initialNote: initialNote,
  );

  if (onPopped != null) {
    page = Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: FilledButton(
            key: const Key('open_register_page'),
            onPressed: () async {
              final result = await Navigator.of(context)
                  .push<RegisterStockPageResult>(
                    MaterialPageRoute(
                      builder: (_) => RegisterStockPage(
                        inventoryService: service,
                        warehouses: warehouses,
                        initialWarehouseId: initialWarehouseId,
                        initialItemCode: initialItemCode,
                        initialNote: initialNote,
                      ),
                    ),
                  );
              onPopped(result);
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
  }

  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(
        size: surfaceSize,
        textScaler: textScaler,
      ),
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: theme,
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();

  if (onPopped != null) {
    await tester.tap(find.byKey(const Key('open_register_page')));
    await tester.pumpAndSettle();
  }
}

void main() {
  group('RegisterStockPage', () {
    testWidgets(
      'groups inputs into two token-styled surface cards on neutral canvas and submits stock',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 27)),
        );
        final warehouses = await service.listWarehouses();

        RegisterStockPageResult? pageResult;
        await _pumpRegisterStockPage(
          tester,
          service: service,
          warehouses: warehouses,
          onPopped: (result) => pageResult = result,
        );

        final tokens = AppTokens.light;
        final scaffold = tester.widget<Scaffold>(
          find.descendant(
            of: find.byType(RegisterStockPage),
            matching: find.byType(Scaffold),
          ),
        );
        expect(scaffold.backgroundColor, tokens.canvas);

        final styleSectionFinder = find.byKey(
          const Key('mobile_register_style_section'),
        );
        final skuSectionFinder = find.byKey(
          const Key('mobile_register_sku_section'),
        );
        expect(styleSectionFinder, findsOneWidget);
        expect(skuSectionFinder, findsOneWidget);

        // Verify card surface, hairline border, and concentric card radius.
        for (final finder in [styleSectionFinder, skuSectionFinder]) {
          final container = tester.widget<Container>(finder);
          final decoration = container.decoration as BoxDecoration;
          expect(decoration.color, tokens.surface);
          expect(decoration.borderRadius, AppRadius.cardBorder);
          expect(
            decoration.border,
            Border.all(color: tokens.hairlineBorder),
          );
        }

        // Warehouse & Item Code live inside the first section card.
        expect(
          find.descendant(
            of: styleSectionFinder,
            matching: find.byKey(
              const Key('mobile_register_warehouse_${WarehouseIds.warehouseA}'),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: styleSectionFinder,
            matching: find.byKey(const Key('mobile_register_item_code_field')),
          ),
          findsOneWidget,
        );

        // Color, Size, Quantity, and Note live inside the second section card.
        expect(
          find.descendant(
            of: skuSectionFinder,
            matching: find.textContaining('备注'),
          ),
          findsWidgets,
        );
        expect(
          find.descendant(
            of: skuSectionFinder,
            matching: find.byKey(const Key('mobile_register_color_field')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: skuSectionFinder,
            matching: find.byKey(const Key('mobile_register_size_field')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: skuSectionFinder,
            matching: find.byKey(const Key('mobile_register_qty_field')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: skuSectionFinder,
            matching: find.byKey(const Key('mobile_register_note_field')),
          ),
          findsOneWidget,
        );

        // Quantity field uses tabular numerals.
        final qtyField = tester.widget<TextField>(
          find.byKey(const Key('mobile_register_qty_field')),
        );
        expect(
          qtyField.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        // Submit grouped form and verify persisted stock.
        await tester.enterText(
          find.byKey(const Key('mobile_register_item_code_field')),
          '8801',
        );
        await tester.enterText(
          find.byKey(const Key('mobile_register_color_field')),
          '米白',
        );
        await tester.enterText(
          find.byKey(const Key('mobile_register_size_field')),
          'L',
        );
        await tester.enterText(
          find.byKey(const Key('mobile_register_qty_field')),
          '6',
        );
        await tester.enterText(
          find.byKey(const Key('mobile_register_note_field')),
          '十三行二楼',
        );
        await tester.tap(find.byKey(const Key('mobile_register_save_return')));
        await tester.pumpAndSettle();

        expect(pageResult, isNotNull);
        expect(pageResult!.anySaved, isTrue);
        expect(pageResult!.savedOnClose, isTrue);
        expect(pageResult!.lastResult?.itemCode, '8801');
        expect(pageResult!.lastResult?.onHandQuantity, 6);

        final styles = await service.listActiveStyles(
          WarehouseIds.warehouseA,
        );
        expect(styles, hasLength(1));
        expect(styles.first.style.itemCode, '8801');
        expect(styles.first.style.note, '十三行二楼');
        expect(styles.first.skus.single.onHandQuantity, 6);
      },
    );

    for (final brightness in Brightness.values) {
      testWidgets(
        'renders semantic error and status confirmation banners with AppTokens in ${brightness.name} mode',
        (tester) async {
          final db = createInMemoryTestDatabase();
          addTearDown(db.close);
          final service = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: FakeClock(DateTime.utc(2026, 12, 27)),
          );
          final warehouses = await service.listWarehouses();
          final expectedTokens = brightness == Brightness.dark
              ? AppTokens.dark
              : AppTokens.light;

          await _pumpRegisterStockPage(
            tester,
            service: service,
            warehouses: warehouses,
            brightness: brightness,
          );

          // Trigger inline error banner via empty Item Code submission.
          await tester.tap(find.byKey(const Key('mobile_register_save_return')));
          await tester.pumpAndSettle();

          final errorBannerFinder = find.byKey(
            const Key('mobile_register_error_banner'),
          );
          expect(errorBannerFinder, findsOneWidget);
          final errorContainer = tester.widget<Container>(
            find
                .descendant(
                  of: errorBannerFinder,
                  matching: find.byType(Container),
                )
                .first,
          );
          final errorDecoration = errorContainer.decoration as BoxDecoration;
          expect(errorDecoration.color, expectedTokens.destructiveTint);
          expect(errorDecoration.borderRadius, AppRadius.controlBorder);

          final errorText = tester.widget<Text>(
            find.descendant(
              of: errorBannerFinder,
              matching: find.text('货号不能为空'),
            ),
          );
          expect(errorText.style?.color, expectedTokens.onDestructiveTint);

          final errorIcon = tester.widget<Icon>(
            find.descendant(
              of: errorBannerFinder,
              matching: find.byIcon(Icons.error_outline),
            ),
          );
          expect(errorIcon.color, expectedTokens.onDestructiveTint);

          // Fill fields and trigger "Save & Continue" to show status banner.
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
            '5',
          );
          await tester.enterText(
            find.byKey(const Key('mobile_register_note_field')),
            '十三行档口',
          );
          await tester.tap(
            find.byKey(const Key('mobile_register_save_continue')),
          );
          await tester.pumpAndSettle();

          expect(errorBannerFinder, findsNothing);

          final statusBannerFinder = find.byKey(
            const Key('mobile_register_status_banner'),
          );
          expect(statusBannerFinder, findsOneWidget);
          final statusContainer = tester.widget<Container>(statusBannerFinder);
          final statusDecoration = statusContainer.decoration as BoxDecoration?;
          final statusBgColor = statusDecoration?.color ?? statusContainer.color;
          expect(statusBgColor, expectedTokens.successTint);

          final statusText = tester.widget<Text>(
            find.descendant(
              of: statusBannerFinder,
              matching: find.text('已保存'),
            ),
          );
          expect(statusText.style?.color, expectedTokens.onSuccessTint);

          final statusIcon = tester.widget<Icon>(
            find.descendant(
              of: statusBannerFinder,
              matching: find.byIcon(Icons.check_circle_outline),
            ),
          );
          expect(statusIcon.color, expectedTokens.onSuccessTint);

          // Continuous entry preserves itemCode, color, note; clears size & qty; focuses size.
          final sizeField = tester.widget<TextField>(
            find.byKey(const Key('mobile_register_size_field')),
          );
          final qtyField = tester.widget<TextField>(
            find.byKey(const Key('mobile_register_qty_field')),
          );
          expect(sizeField.controller?.text, isEmpty);
          expect(qtyField.controller?.text, isEmpty);
          expect(sizeField.focusNode?.hasFocus, isTrue);
        },
      );
    }

    testWidgets(
      'survives enlarged 2.0x system text scaling without overflow or clipped button labels',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 27)),
        );
        // Seed history suggestions for item code, color, size, and style note.
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 3,
          note: '十三行三楼档口',
        );
        final warehouses = await service.listWarehouses();

        await _pumpRegisterStockPage(
          tester,
          service: service,
          warehouses: warehouses,
          surfaceSize: const Size(360, 780),
          textScaler: const TextScaler.linear(2.0),
        );

        expect(tester.takeException(), isNull);

        // Trigger error banner at 2.0x text scale.
        await tester.tap(find.byKey(const Key('mobile_register_save_return')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('mobile_register_error_banner')),
          findsOneWidget,
        );

        // Verify both bottom buttons meet 48dp min height and do not clip labels.
        final saveContinueBtn = find.byKey(
          const Key('mobile_register_save_continue'),
        );
        final saveReturnBtn = find.byKey(
          const Key('mobile_register_save_return'),
        );
        expect(tester.getSize(saveContinueBtn).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(saveReturnBtn).height, greaterThanOrEqualTo(48));

        for (final label in ['保存并继续记本款', '保存并返回']) {
          final textFinder = find.text(label);
          expect(textFinder, findsOneWidget);
          final textWidget = tester.widget<Text>(textFinder);
          expect(textWidget.overflow, isNot(TextOverflow.ellipsis));
          final renderParagraph = tester.renderObject<RenderParagraph>(
            textFinder,
          );
          expect(
            renderParagraph.didExceedMaxLines,
            isFalse,
            reason: 'Button label "$label" should not clip at 2.0x text scale',
          );
        }

        // Select item code suggestion chip (auto-fills note), color chip, enter size & qty, Save & Continue.
        await tester.ensureVisible(
          find.byKey(const Key('suggest_item_code_6112')),
        );
        await tester.tap(find.byKey(const Key('suggest_item_code_6112')));
        await tester.pumpAndSettle();

        final noteField = tester.widget<TextField>(
          find.byKey(const Key('mobile_register_note_field')),
        );
        expect(noteField.controller?.text, '十三行三楼档口');

        await tester.ensureVisible(find.byKey(const Key('suggest_color_黑色')));
        await tester.tap(find.byKey(const Key('suggest_color_黑色')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const Key('mobile_register_size_field')),
        );
        await tester.enterText(
          find.byKey(const Key('mobile_register_size_field')),
          'XL',
        );
        await tester.ensureVisible(
          find.byKey(const Key('mobile_register_qty_field')),
        );
        await tester.enterText(
          find.byKey(const Key('mobile_register_qty_field')),
          '2',
        );

        await tester.tap(saveContinueBtn);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('mobile_register_status_banner')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'uppercases ASCII Size input live while preserving cursor position and Chinese IME composing',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: FakeClock(DateTime.utc(2026, 12, 27)),
        );
        final warehouses = await service.listWarehouses();

        await _pumpRegisterStockPage(
          tester,
          service: service,
          warehouses: warehouses,
        );

        final sizeFinder = find.byKey(const Key('mobile_register_size_field'));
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
            text: 'm码',
            selection: TextSelection.collapsed(offset: 2),
          ),
        );
        await tester.pump();
        expect(sizeController().text, 'M码');

        await tester.enterText(
          find.byKey(const Key('mobile_register_item_code_field')),
          '9001',
        );
        await tester.enterText(
          find.byKey(const Key('mobile_register_color_field')),
          '黑色',
        );
        await tester.enterText(
          find.byKey(const Key('mobile_register_qty_field')),
          '4',
        );
        await tester.tap(find.byKey(const Key('mobile_register_save_return')));
        await tester.pumpAndSettle();

        final styles = await service.listActiveStyles(WarehouseIds.warehouseA);
        expect(styles, hasLength(1));
        expect(styles.single.skus.single.sku.size, 'M码');
        expect(styles.single.skus.single.onHandQuantity, 4);
      },
    );
  });
}
