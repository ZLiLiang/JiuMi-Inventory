import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/theme/app_theme.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/features/windows_inventory/windows_inventory_screen.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_clock.dart';
import '../../support/test_database.dart';

void _setDesktopSurface(WidgetTester tester, Size surfaceSize) {
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _pumpDesktopLedger(
  WidgetTester tester, {
  required InventoryService service,
  Brightness brightness = Brightness.light,
  TextScaler textScaler = TextScaler.noScaling,
  Size surfaceSize = const Size(1280, 800),
}) async {
  _setDesktopSurface(tester, surfaceSize);

  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh'),
      theme: AppTheme.light(platform: TargetPlatform.windows),
      darkTheme: AppTheme.dark(platform: TargetPlatform.windows),
      themeMode: brightness == Brightness.dark
          ? ThemeMode.dark
          : ThemeMode.light,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: textScaler),
          child: child!,
        );
      },
      home: WindowsInventoryScreen(
        inventoryService: service,
        storageMode: StorageMode.windowsInstalled,
        deviceId: kTestDeviceId,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Windows desktop Precision SKU Ledger (#95)', () {
    testWidgets(
      'zero-stock SKU displays semantic amber warning badge and Style card uses unified surface with concentric radii in light and dark mode',
      (tester) async {
        final clock = FakeClock(DateTime.utc(2026, 12, 15, 12, 0, 0));
        final db = createInMemoryTestDatabase(clock: clock);
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: clock,
        );

        final zeroSku = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 0,
          note: '十三行三楼',
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '白色',
          size: 'L',
          quantity: 5,
        );

        for (final brightness in [Brightness.light, Brightness.dark]) {
          final tokens = brightness == Brightness.dark
              ? AppTokens.dark
              : AppTokens.light;

          await _pumpDesktopLedger(
            tester,
            service: service,
            brightness: brightness,
          );

          // Card uses unified surface and concentric Card 14 radius.
          final cardFinder = find.byKey(Key('style_card_${zeroSku.styleId}'));
          expect(cardFinder, findsOneWidget);
          final card = tester.widget<Card>(cardFinder);
          expect(card.color, tokens.surface);
          final shape = card.shape! as RoundedRectangleBorder;
          expect(shape.borderRadius, AppRadius.cardBorder);
          expect(shape.side.color, tokens.hairlineBorder);

          // Style total badge uses brand tint, pill radius, and tabular numerals.
          final totalFinder = find.byKey(Key('style_total_${zeroSku.styleId}'));
          final totalContainer = tester.widget<Container>(totalFinder);
          final totalDeco = totalContainer.decoration! as BoxDecoration;
          expect(totalDeco.color, tokens.brandTint);
          expect(totalDeco.borderRadius, AppRadius.pillBorder);

          final totalText = tester.widget<Text>(
            find.descendant(of: totalFinder, matching: find.byType(Text)),
          );
          expect(totalText.style?.color, tokens.onBrandTint);
          expect(
            totalText.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );

          // Zero-stock badge uses semantic amber warning tokens and chip radius.
          final badgeTextFinder = find.text('0 库存');
          expect(badgeTextFinder, findsOneWidget);
          final badgeText = tester.widget<Text>(badgeTextFinder);
          expect(badgeText.style?.color, tokens.onWarningTint);

          final badgeContainerFinder = find.ancestor(
            of: badgeTextFinder,
            matching: find.byType(Container),
          );
          final badgeContainer = tester.widget<Container>(
            badgeContainerFinder.first,
          );
          final badgeDeco = badgeContainer.decoration! as BoxDecoration;
          expect(badgeDeco.color, tokens.warningTint);
          expect(badgeDeco.borderRadius, AppRadius.chipBorder);

          // Warehouse summary counter uses tabular numerals and secondaryLabel.
          final summaryFinder = find.text('1 个货号 · 共 5 件');
          expect(summaryFinder, findsOneWidget);
          final summaryText = tester.widget<Text>(summaryFinder);
          expect(summaryText.style?.color, tokens.secondaryLabel);
          expect(
            summaryText.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );
        }
      },
    );

    testWidgets(
      'hovering over a desktop SKU row highlights the full row and raises edit/delete button contrast without hiding them at rest',
      (tester) async {
        final clock = FakeClock(DateTime.utc(2026, 12, 15, 12, 0, 0));
        final db = createInMemoryTestDatabase(clock: clock);
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: clock,
        );

        final saved = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6200',
          color: '米白',
          size: 'L',
          quantity: 4,
        );

        await _pumpDesktopLedger(tester, service: service);

        final rowFinder = find.byKey(Key('sku_row_${saved.skuId}'));
        final editFinder = find.byKey(Key('sku_edit_${saved.skuId}'));
        final deleteFinder = find.byKey(Key('sku_delete_${saved.skuId}'));

        expect(rowFinder, findsOneWidget);
        expect(editFinder, findsOneWidget);
        expect(deleteFinder, findsOneWidget);

        // Helper to read the row highlight BoxDecoration color.
        Color? readRowColor() {
          final container = tester.widget<AnimatedContainer>(
            find
                .descendant(
                  of: rowFinder,
                  matching: find.byType(AnimatedContainer),
                )
                .first,
          );
          final deco = container.decoration as BoxDecoration?;
          return deco?.color;
        }

        Color? readIconColor(Finder buttonFinder) {
          final icon = tester.widget<Icon>(
            find.descendant(of: buttonFinder, matching: find.byType(Icon)),
          );
          return icon.color;
        }

        // At rest: transparent row background, controls visible with lower weight.
        expect(readRowColor(), Colors.transparent);
        final restEditColor = readIconColor(editFinder)!;
        final restDeleteColor = readIconColor(deleteFinder)!;
        expect(restEditColor.a, lessThan(1.0));
        expect(restDeleteColor.a, lessThan(1.0));

        // Hover over the SKU row with a mouse pointer.
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);
        await gesture.moveTo(tester.getCenter(rowFinder));
        await tester.pumpAndSettle();

        expect(readRowColor(), AppTokens.light.subtleFill);
        expect(readIconColor(editFinder), AppTokens.light.primaryLabel);
        expect(readIconColor(deleteFinder), AppTokens.light.destructiveText);

        // Moving pointer away restores rest state.
        await gesture.moveTo(Offset.zero);
        await tester.pumpAndSettle();

        expect(readRowColor(), Colors.transparent);
        expect(readIconColor(editFinder)!.a, lessThan(1.0));
        expect(readIconColor(deleteFinder)!.a, lessThan(1.0));
      },
    );

    testWidgets(
      'inline On-Hand Quantity input uses tabular numerals and expands vertically under 2.0x text scaling without clipping or overflow',
      (tester) async {
        final clock = FakeClock(DateTime.utc(2026, 12, 15, 12, 0, 0));
        final db = createInMemoryTestDatabase(clock: clock);
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: clock,
        );

        final saved = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '8801',
          color: '深灰',
          size: 'XL',
          quantity: 120,
        );

        await _pumpDesktopLedger(
          tester,
          service: service,
          textScaler: const TextScaler.linear(2.0),
        );

        expect(tester.takeException(), isNull);

        final qtyInputFinder = find.byKey(Key('sku_qty_input_${saved.skuId}'));
        expect(qtyInputFinder, findsOneWidget);

        // Must use tabular numerals.
        final qtyField = tester.widget<TextField>(qtyInputFinder);
        expect(
          qtyField.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        // Under 2.0x text scaling, the input must grow beyond the old fixed 36px height.
        final qtySize = tester.getSize(qtyInputFinder);
        expect(qtySize.height, greaterThan(36.0));

        // Direct typing and incrementing still work cleanly under 2.0x scaling.
        await tester.enterText(qtyInputFinder, '125');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final refreshed = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(refreshed.single.skus.single.onHandQuantity, 125);
      },
    );

    testWidgets(
      'inline On-Hand Quantity inputs expose Color/Size/quantity Semantics and Style drag handles expose reorder Semantics and Tooltip',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          final clock = FakeClock(DateTime.utc(2026, 12, 15, 12, 0, 0));
          final db = createInMemoryTestDatabase(clock: clock);
          addTearDown(db.close);
          final service = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: clock,
          );

          final saved = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6112',
            color: '卡其',
            size: 'S',
            quantity: 7,
          );

          await _pumpDesktopLedger(tester, service: service);

          // Inline On-Hand Quantity input announces Color, Size, and quantity label.
          final qtyInputFinder = find.byKey(
            Key('sku_qty_input_${saved.skuId}'),
          );
          expect(qtyInputFinder, findsOneWidget);
          final qtySemantics = tester.getSemantics(qtyInputFinder);
          expect(qtySemantics.label, contains('卡其'));
          expect(qtySemantics.label, contains('S'));
          expect(qtySemantics.label, contains('在库数量'));

          // Style drag handle exposes reorder Tooltip and Semantics label with Item Code.
          final dragHandleFinder = find.byKey(
            Key('style_drag_handle_${saved.styleId}'),
          );
          expect(dragHandleFinder, findsOneWidget);

          final tooltipFinder = find.ancestor(
            of: dragHandleFinder,
            matching: find.byType(Tooltip),
          );
          expect(tooltipFinder, findsOneWidget);
          final tooltip = tester.widget<Tooltip>(tooltipFinder);
          expect(tooltip.message, isNotEmpty);

          final dragSemantics = tester.getSemantics(dragHandleFinder);
          expect(dragSemantics.label, contains('6112'));
          expect(dragSemantics.label, contains('排序'));
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'desktop stock registration dialog aligns error and status banners with AppTokens while preserving validation and Save & Continue flow',
      (tester) async {
        final clock = FakeClock(DateTime.utc(2026, 12, 15, 12, 0, 0));
        final db = createInMemoryTestDatabase(clock: clock);
        addTearDown(db.close);
        final service = InventoryService(
          db: db,
          deviceId: kTestDeviceId,
          clock: clock,
        );

        await _pumpDesktopLedger(
          tester,
          service: service,
          brightness: Brightness.dark,
        );

        await tester.tap(find.byKey(const Key('top_register_button')));
        await tester.pumpAndSettle();

        // Quantity field uses tabular numerals.
        final qtyField = tester.widget<TextField>(
          find.byKey(const Key('register_qty_field')),
        );
        expect(
          qtyField.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        // Trigger validation error -> DialogErrorBanner uses destructive semantic tokens + error icon.
        await tester.tap(
          find.byKey(const Key('register_save_continue_button')),
        );
        await tester.pumpAndSettle();

        final errorBannerText = find.text('货号不能为空');
        expect(errorBannerText, findsOneWidget);
        expect(find.byIcon(Icons.error_outline), findsOneWidget);
        final errorContainer = tester.widget<Container>(
          find
              .ancestor(
                of: errorBannerText,
                matching: find.byType(Container),
              )
              .first,
        );
        final errorDeco = errorContainer.decoration! as BoxDecoration;
        expect(errorDeco.color, AppTokens.dark.destructiveTint);
        expect(errorDeco.borderRadius, AppRadius.controlBorder);

        // Fill valid fields and Save & Continue -> status banner uses success semantic tokens + check icon.
        await tester.enterText(
          find.byKey(const Key('register_item_code_field')),
          '9001',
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
        await tester.tap(
          find.byKey(const Key('register_save_continue_button')),
        );
        await tester.pumpAndSettle();

        final statusBannerText = find.text('已保存');
        expect(statusBannerText, findsOneWidget);
        expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
        final statusContainer = tester.widget<Container>(
          find
              .ancestor(
                of: statusBannerText,
                matching: find.byType(Container),
              )
              .first,
        );
        final statusDeco = statusContainer.decoration! as BoxDecoration;
        expect(statusDeco.color, AppTokens.dark.successTint);
        expect(statusDeco.borderRadius, AppRadius.controlBorder);

        // Save & Continue preserved itemCode & color and cleared size & qty.
        final itemCodeField = tester.widget<TextField>(
          find.byKey(const Key('register_item_code_field')),
        );
        final colorField = tester.widget<TextField>(
          find.byKey(const Key('register_color_field')),
        );
        final sizeField = tester.widget<TextField>(
          find.byKey(const Key('register_size_field')),
        );
        expect(itemCodeField.controller?.text, '9001');
        expect(colorField.controller?.text, '黑色');
        expect(sizeField.controller?.text, isEmpty);
      },
    );
  });
}
