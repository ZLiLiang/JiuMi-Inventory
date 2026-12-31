import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:material_ui/material_ui.dart';

import 'support/e2e_artifacts.dart';
import 'support/e2e_harness.dart';

const bool _kForceAllPlatforms = bool.fromEnvironment(
  'AI_E2E_ALL_PLATFORMS',
  defaultValue: false,
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Journey 1: Core Inventory Persistence E2E', () {
    testWidgets(
      'Windows desktop: create Style/SKU, adjust On-Hand Quantity, Soft Delete, and persist across real restart',
      (tester) async {
        final harness = E2eAppHarness(
          runName: 'journey_1_inventory_persistence',
          targetPlatform: TargetPlatform.windows,
        );
        final session1 = await harness.launch(tester);
        final dbFile = File(session1.storageLayout!.databasePath);
        expect(await tester.runAsync(dbFile.exists), isTrue);
        expect(await tester.runAsync(dbFile.length), greaterThan(0));

        E2eArtifactReport? report;
        try {
          await harness.captureScreenshot(tester, 'initial_empty');

          // 1. Register Style JM-1001 with two SKUs (save & continue -> save & return)
          await tester.tap(find.byKey(const Key('top_register_button')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('register_item_code_field')),
          );

          await tester.enterText(
            find.byKey(const Key('register_item_code_field')),
            'JM-1001',
          );
          await tester.enterText(
            find.byKey(const Key('register_color_field')),
            '黑色',
          );
          await tester.enterText(
            find.byKey(const Key('register_size_field')),
            'L',
          );
          await tester.enterText(
            find.byKey(const Key('register_qty_field')),
            '10',
          );
          await tester.enterText(
            find.byKey(const Key('register_note_field')),
            '广州十三行 A档',
          );
          await tester.tap(
            find.byKey(const Key('register_save_continue_button')),
          );
          await harness.waitUntil(
            tester,
            () {
              final sizeField = tester.widget<TextField>(
                find.byKey(const Key('register_size_field')),
              );
              return (sizeField.controller?.text ?? '').isEmpty;
            },
            reason:
                'Expected register_size_field to clear after Save & Continue.',
          );

          // Second SKU under JM-1001
          await tester.enterText(
            find.byKey(const Key('register_color_field')),
            '白色',
          );
          await tester.enterText(
            find.byKey(const Key('register_size_field')),
            'M',
          );
          await tester.enterText(
            find.byKey(const Key('register_qty_field')),
            '5',
          );
          await tester.tap(
            find.byKey(const Key('register_save_return_button')),
          );
          await harness.waitUntilGone(
            tester,
            find.byKey(const Key('register_item_code_field')),
          );
          await harness.waitForFinder(tester, find.text('JM-1001'));

          // 2. Register Style JM-2002 (to verify Style-level Soft Delete)
          await tester.tap(find.byKey(const Key('top_register_button')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('register_item_code_field')),
          );
          await tester.enterText(
            find.byKey(const Key('register_item_code_field')),
            'JM-2002',
          );
          await tester.enterText(
            find.byKey(const Key('register_color_field')),
            '米色',
          );
          await tester.enterText(
            find.byKey(const Key('register_size_field')),
            'XL',
          );
          await tester.enterText(
            find.byKey(const Key('register_qty_field')),
            '3',
          );
          await tester.tap(
            find.byKey(const Key('register_save_return_button')),
          );
          await harness.waitUntilGone(
            tester,
            find.byKey(const Key('register_item_code_field')),
          );
          await harness.waitForFinder(tester, find.text('JM-2002'));
          await harness.pumpFor(tester, const Duration(milliseconds: 120));

          await harness.captureScreenshot(tester, 'styles_and_skus_created');

          // Resolve IDs from real on-disk DB so we target exact widget keys.
          final service1 = InventoryService(
            db: session1.database,
            deviceId: session1.deviceId,
          );
          final createdStyles = (await tester.runAsync(
            () => service1.listWarehouseInventory(
              warehouseId: WarehouseIds.warehouseA,
            ),
          ))!;
          final style1001 = createdStyles.firstWhere(
            (s) => s.style.itemCode == 'JM-1001',
          );
          final style2002 = createdStyles.firstWhere(
            (s) => s.style.itemCode == 'JM-2002',
          );
          final skuBlackL = style1001.skus.firstWhere(
            (s) => s.sku.color == '黑色' && s.sku.size == 'L',
          );
          final skuWhiteM = style1001.skus.firstWhere(
            (s) => s.sku.color == '白色' && s.sku.size == 'M',
          );

          // 3. Adjust On-Hand Quantity via Stock Movements (+1, +1, -1 => 10 -> 11)
          Future<void> waitForBlackLQty(String expected) => harness.waitUntil(
            tester,
            () {
              final field = tester.widget<TextField>(
                find.byKey(Key('sku_qty_input_${skuBlackL.sku.id}')),
              );
              return field.controller?.text == expected;
            },
            reason: 'Expected JM-1001 黑色/L quantity to update to $expected.',
          );
          await tester.tap(find.byKey(Key('sku_inc_${skuBlackL.sku.id}')));
          await waitForBlackLQty('11');
          await tester.tap(find.byKey(Key('sku_inc_${skuBlackL.sku.id}')));
          await waitForBlackLQty('12');
          await tester.tap(find.byKey(Key('sku_dec_${skuBlackL.sku.id}')));
          await waitForBlackLQty('11');
          await harness.captureScreenshot(tester, 'quantity_adjusted');

          // 4. Soft Delete SKU (白色/M) and Soft Delete Style (JM-2002)
          await tester.tap(find.byKey(Key('sku_delete_${skuWhiteM.sku.id}')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('confirm_delete_button')),
          );
          await tester.tap(find.byKey(const Key('confirm_delete_button')));
          await harness.waitUntilGone(
            tester,
            find.byKey(Key('sku_row_${skuWhiteM.sku.id}')),
          );
          await harness.waitUntilGone(
            tester,
            find.byKey(const Key('confirm_delete_button')),
          );

          await tester.tap(find.byKey(Key('style_delete_${style2002.style.id}')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('confirm_delete_button')),
          );
          await tester.tap(find.byKey(const Key('confirm_delete_button')));
          await harness.waitUntilGone(
            tester,
            find.byKey(Key('style_card_${style2002.style.id}')),
          );
          await harness.pumpFor(tester, const Duration(milliseconds: 120));
          await harness.captureScreenshot(tester, 'after_soft_delete');

          // 5. Real App Restart against the exact same on-disk SQLite directory
          final session2 = await harness.restart(tester);
          await harness.waitForFinder(tester, find.text('JM-1001'));
          expect(find.text('JM-2002'), findsNothing);
          expect(
            find.byKey(Key('sku_row_${skuWhiteM.sku.id}')),
            findsNothing,
          );
          expect(
            find.byKey(Key('sku_row_${skuBlackL.sku.id}')),
            findsOneWidget,
          );
          final restartedQtyField = tester.widget<TextField>(
            find.byKey(Key('sku_qty_input_${skuBlackL.sku.id}')),
          );
          expect(restartedQtyField.controller?.text, '11');

          // Verify append-only Stock Movements and tombstones on disk after restart.
          final persistedMovements = (await tester.runAsync(
            () => session2.database.select(session2.database.stockMovements).get(),
          ))!;
          final blackLMovements = persistedMovements
              .where((m) => m.skuId == skuBlackL.sku.id)
              .toList();
          expect(blackLMovements.length, greaterThanOrEqualTo(4));
          expect(
            blackLMovements.fold<int>(0, (sum, m) => sum + m.delta),
            11,
          );

          await harness.captureScreenshot(tester, 'after_restart_persisted');
        } finally {
          report = await harness.finalize(tester);
        }

        expect(report, isNotNull);
        expect(report!.screenshots, hasLength(5));
        final summaryJson =
            jsonDecode(
                  (await tester.runAsync(
                    () => File(report!.errorSummaryJsonPath).readAsString(),
                  ))!,
                )
                as Map<String, Object?>;
        expect(summaryJson['p0Passed'], isTrue);
        expect(summaryJson['totalErrors'], 0);
        expect(summaryJson['overflowCount'], 0);
      },
      skip: !_kForceAllPlatforms && (Platform.isAndroid || Platform.isIOS),
    );

    testWidgets(
      'Mobile (Android/iOS): create Style/SKU, adjust On-Hand Quantity, Soft Delete, and persist across real restart',
      (tester) async {
        final harness = E2eAppHarness(
          runName: 'journey_1_inventory_persistence',
          targetPlatform: resolveMobileE2eTargetPlatform(),
        );
        final session1 = await harness.launch(tester);
        final dbFile = File(session1.storageLayout!.databasePath);
        expect(await tester.runAsync(dbFile.exists), isTrue);
        expect(await tester.runAsync(dbFile.length), greaterThan(0));

        E2eArtifactReport? report;
        try {
          await harness.captureScreenshot(tester, 'initial_empty');

          // 1. Register Style JM-1001 with two SKUs
          await tester.tap(find.byKey(const Key('mobile_register_button')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('mobile_register_item_code_field')),
          );

          await tester.enterText(
            find.byKey(const Key('mobile_register_item_code_field')),
            'JM-1001',
          );
          await tester.enterText(
            find.byKey(const Key('mobile_register_color_field')),
            '黑色',
          );
          await tester.enterText(
            find.byKey(const Key('mobile_register_size_field')),
            'L',
          );
          await tester.enterText(
            find.byKey(const Key('mobile_register_qty_field')),
            '10',
          );
          await tester.enterText(
            find.byKey(const Key('mobile_register_note_field')),
            '杭州四季青 B档',
          );
          await tester.tap(
            find.byKey(const Key('mobile_register_save_continue')),
          );
          await harness.waitUntil(
            tester,
            () {
              final sizeField = tester.widget<TextField>(
                find.byKey(const Key('mobile_register_size_field')),
              );
              return (sizeField.controller?.text ?? '').isEmpty;
            },
            reason:
                'Expected mobile_register_size_field to clear after Save & Continue.',
          );

          // Second SKU under JM-1001
          await tester.enterText(
            find.byKey(const Key('mobile_register_color_field')),
            '白色',
          );
          await tester.enterText(
            find.byKey(const Key('mobile_register_size_field')),
            'M',
          );
          await tester.enterText(
            find.byKey(const Key('mobile_register_qty_field')),
            '5',
          );
          await tester.tap(
            find.byKey(const Key('mobile_register_save_return')),
          );
          await harness.waitUntilGone(
            tester,
            find.byKey(const Key('mobile_register_item_code_field')),
          );
          await harness.waitForFinder(tester, find.text('JM-1001'));

          // 2. Register Style JM-2002
          await tester.tap(find.byKey(const Key('mobile_register_button')));
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('mobile_register_item_code_field')),
          );
          await tester.enterText(
            find.byKey(const Key('mobile_register_item_code_field')),
            'JM-2002',
          );
          await tester.enterText(
            find.byKey(const Key('mobile_register_color_field')),
            '米色',
          );
          await tester.enterText(
            find.byKey(const Key('mobile_register_size_field')),
            'XL',
          );
          await tester.enterText(
            find.byKey(const Key('mobile_register_qty_field')),
            '3',
          );
          await tester.tap(
            find.byKey(const Key('mobile_register_save_return')),
          );
          await harness.waitUntilGone(
            tester,
            find.byKey(const Key('mobile_register_item_code_field')),
          );
          await harness.waitForFinder(tester, find.text('JM-2002'));
          await harness.pumpFor(tester, const Duration(milliseconds: 120));

          await harness.captureScreenshot(tester, 'styles_and_skus_created');

          final service1 = InventoryService(
            db: session1.database,
            deviceId: session1.deviceId,
          );
          final createdStyles = (await tester.runAsync(
            () => service1.listWarehouseInventory(
              warehouseId: WarehouseIds.warehouseA,
            ),
          ))!;
          final style1001 = createdStyles.firstWhere(
            (s) => s.style.itemCode == 'JM-1001',
          );
          final style2002 = createdStyles.firstWhere(
            (s) => s.style.itemCode == 'JM-2002',
          );
          final skuBlackL = style1001.skus.firstWhere(
            (s) => s.sku.color == '黑色' && s.sku.size == 'L',
          );
          final skuWhiteM = style1001.skus.firstWhere(
            (s) => s.sku.color == '白色' && s.sku.size == 'M',
          );

          // 3. Adjust On-Hand Quantity (+1, +1, -1 => 10 -> 11)
          await tester.ensureVisible(
            find.byKey(Key('mobile_sku_inc_${skuBlackL.sku.id}')),
          );
          await tester.pump();
          await tester.tap(
            find.byKey(Key('mobile_sku_inc_${skuBlackL.sku.id}')),
          );
          await harness.pumpFor(tester, const Duration(milliseconds: 100));
          await tester.tap(
            find.byKey(Key('mobile_sku_inc_${skuBlackL.sku.id}')),
          );
          await harness.pumpFor(tester, const Duration(milliseconds: 100));
          await tester.tap(
            find.byKey(Key('mobile_sku_dec_${skuBlackL.sku.id}')),
          );
          await harness.waitUntil(
            tester,
            () {
              final field = tester.widget<TextField>(
                find.byKey(Key('mobile_sku_qty_input_${skuBlackL.sku.id}')),
              );
              return field.controller?.text == '11';
            },
            reason: 'Expected mobile JM-1001 黑色/L quantity to update to 11.',
          );
          await harness.captureScreenshot(tester, 'quantity_adjusted');

          // 4. Enter Manage Mode, Soft Delete SKU (白色/M) & Style (JM-2002)
          await tester.tap(find.byKey(const Key('mobile_manage_mode_button')));
          await harness.waitForFinder(
            tester,
            find.byKey(Key('mobile_sku_delete_mode_btn_${skuWhiteM.sku.id}')),
          );
          await tester.ensureVisible(
            find.byKey(Key('mobile_sku_delete_mode_btn_${skuWhiteM.sku.id}')),
          );
          await tester.pump();
          await tester.tap(
            find.byKey(Key('mobile_sku_delete_mode_btn_${skuWhiteM.sku.id}')),
          );
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('confirm_delete_button')),
          );
          await tester.tap(find.byKey(const Key('confirm_delete_button')));
          await harness.waitUntilGone(
            tester,
            find.byKey(Key('mobile_sku_row_${skuWhiteM.sku.id}')),
          );
          await harness.waitUntilGone(
            tester,
            find.byKey(const Key('confirm_delete_button')),
          );

          await tester.ensureVisible(
            find.byKey(
              Key('mobile_style_delete_mode_btn_${style2002.style.id}'),
            ),
          );
          await tester.pump();
          await tester.tap(
            find.byKey(
              Key('mobile_style_delete_mode_btn_${style2002.style.id}'),
            ),
          );
          await harness.waitForFinder(
            tester,
            find.byKey(const Key('confirm_delete_button')),
          );
          await tester.tap(find.byKey(const Key('confirm_delete_button')));
          await harness.waitUntilGone(
            tester,
            find.byKey(Key('mobile_style_card_${style2002.style.id}')),
          );

          // Exit manage mode
          await tester.tap(find.byKey(const Key('mobile_manage_mode_button')));
          await harness.pumpFor(tester, const Duration(milliseconds: 120));
          await harness.captureScreenshot(tester, 'after_soft_delete');

          // 5. Real App Restart against the exact same on-disk SQLite directory
          final session2 = await harness.restart(tester);
          await harness.waitForFinder(tester, find.text('JM-1001'));
          expect(find.text('JM-2002'), findsNothing);
          expect(
            find.byKey(Key('mobile_sku_row_${skuWhiteM.sku.id}')),
            findsNothing,
          );
          expect(
            find.byKey(Key('mobile_sku_row_${skuBlackL.sku.id}')),
            findsOneWidget,
          );
          final restartedQtyField = tester.widget<TextField>(
            find.byKey(Key('mobile_sku_qty_input_${skuBlackL.sku.id}')),
          );
          expect(restartedQtyField.controller?.text, '11');

          final persistedMovements = (await tester.runAsync(
            () => session2.database.select(session2.database.stockMovements).get(),
          ))!;
          final blackLMovements = persistedMovements
              .where((m) => m.skuId == skuBlackL.sku.id)
              .toList();
          expect(blackLMovements.length, greaterThanOrEqualTo(4));
          expect(
            blackLMovements.fold<int>(0, (sum, m) => sum + m.delta),
            11,
          );

          await harness.captureScreenshot(tester, 'after_restart_persisted');
        } finally {
          report = await harness.finalize(tester);
        }

        expect(report, isNotNull);
        expect(report!.screenshots, hasLength(5));
        final summaryJson =
            jsonDecode(
                  (await tester.runAsync(
                    () => File(report!.errorSummaryJsonPath).readAsString(),
                  ))!,
                )
                as Map<String, Object?>;
        expect(summaryJson['p0Passed'], isTrue);
        expect(summaryJson['totalErrors'], 0);
        expect(summaryJson['overflowCount'], 0);
      },
      skip: !_kForceAllPlatforms && Platform.isWindows,
    );
  });
}
