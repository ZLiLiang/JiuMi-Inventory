import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/theme/app_theme.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/features/mobile_inventory/widgets/mobile_style_card.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

const _kNow = 1700000000000;
const _kDeviceId = 'test-device-mobile';

const _kStyle = Style(
  id: 'style-1',
  warehouseId: WarehouseIds.warehouseA,
  itemCode: 'JM-1001',
  itemCodeNorm: 'jm-1001',
  sortOrder: 1,
  createdAt: _kNow,
  updatedAt: _kNow,
  updatedByDeviceId: _kDeviceId,
);

const _kSku = SkusData(
  id: 'sku-1',
  styleId: 'style-1',
  color: '黑色',
  colorNorm: '黑色',
  size: 'L',
  sizeNorm: 'l',
  createdAt: _kNow,
  updatedAt: _kNow,
  updatedByDeviceId: _kDeviceId,
);

Widget _buildMobileCardApp({
  required int onHandQuantity,
  Future<void> Function(SkuWithQuantity skuEntry, int step)? onStepSkuQuantity,
  Future<void> Function(SkuWithQuantity skuEntry, int targetQuantity)?
      onSetSkuQuantity,
}) {
  return MaterialApp(
    locale: const Locale('zh'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    theme: AppTheme.light(platform: TargetPlatform.android),
    home: Scaffold(
      body: MobileStyleCard(
        detail: StyleDetail(
          style: _kStyle,
          skus: [
            SkuWithQuantity(sku: _kSku, onHandQuantity: onHandQuantity),
          ],
          totalQuantity: onHandQuantity,
        ),
        onStepSkuQuantity: onStepSkuQuantity,
        onSetSkuQuantity: onSetSkuQuantity,
      ),
    ),
  );
}

void main() {
  group('MobileStyleCard optimistic SKU stepper queue', () {
    testWidgets(
      'rapid +1, +1, -1 taps update UI immediately, execute serially, and ignore mid-queue parent refreshes',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final startedSteps = <int>[];
        final completers = <Completer<void>>[];
        var inFlight = 0;
        var maxConcurrent = 0;

        Future<void> onStep(SkuWithQuantity entry, int step) {
          inFlight++;
          if (inFlight > maxConcurrent) maxConcurrent = inFlight;
          startedSteps.add(step);
          final completer = Completer<void>();
          completers.add(completer);
          return completer.future.whenComplete(() {
            inFlight--;
          });
        }

        await tester.pumpWidget(
          _buildMobileCardApp(onHandQuantity: 10, onStepSkuQuantity: onStep),
        );

        final incFinder = find.byKey(const Key('mobile_sku_inc_sku-1'));
        final decFinder = find.byKey(const Key('mobile_sku_dec_sku-1'));
        final qtyFinder = find.byKey(const Key('mobile_sku_qty_input_sku-1'));

        // Rapidly tap +1, +1, -1 while the first write is still in flight.
        await tester.tap(incFinder);
        await tester.pump();
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '11');

        await tester.tap(incFinder);
        await tester.pump();
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '12');

        await tester.tap(decFinder);
        await tester.pump();
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '11');

        // Only the first step should have started so far (strictly serial).
        expect(startedSteps, [1]);
        expect(maxConcurrent, 1);

        // Complete step 1 and simulate a mid-queue parent refresh with 11
        // while steps 2 (+1) and 3 (-1) are still pending.
        completers[0].complete();
        await tester.pump();
        await tester.pumpWidget(
          _buildMobileCardApp(onHandQuantity: 11, onStepSkuQuantity: onStep),
        );
        await tester.pump();

        // Step 2 should now be in flight; display remains optimistic '11'.
        expect(startedSteps, [1, 1]);
        expect(maxConcurrent, 1);
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '11');

        // Complete step 2 and simulate parent refresh with 12 mid-queue.
        completers[1].complete();
        await tester.pump();
        await tester.pumpWidget(
          _buildMobileCardApp(onHandQuantity: 12, onStepSkuQuantity: onStep),
        );
        await tester.pump();

        // Mid-queue refresh with 12 must NOT overwrite optimistic display '11'.
        expect(startedSteps, [1, 1, -1]);
        expect(maxConcurrent, 1);
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '11');

        // Complete step 3 and deliver final reconciled parent value 11.
        completers[2].complete();
        await tester.pump();
        await tester.pumpWidget(
          _buildMobileCardApp(onHandQuantity: 11, onStepSkuQuantity: onStep),
        );
        await tester.pump();

        expect(startedSteps, [1, 1, -1]);
        expect(maxConcurrent, 1);
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '11');
      },
    );

    testWidgets(
      'rapid -1 taps near zero clamp at 0, disable decrement immediately, and never enqueue negative steps past 0',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final startedSteps = <int>[];
        final completers = <Completer<void>>[];

        Future<void> onStep(SkuWithQuantity entry, int step) {
          startedSteps.add(step);
          final completer = Completer<void>();
          completers.add(completer);
          return completer.future;
        }

        await tester.pumpWidget(
          _buildMobileCardApp(onHandQuantity: 2, onStepSkuQuantity: onStep),
        );

        final decFinder = find.byKey(const Key('mobile_sku_dec_sku-1'));
        final qtyFinder = find.byKey(const Key('mobile_sku_qty_input_sku-1'));

        await tester.tap(decFinder);
        await tester.pump();
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '1');

        await tester.tap(decFinder);
        await tester.pump();
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '0');
        expect(
          find.byKey(const Key('mobile_sku_zero_stock_badge_sku-1')),
          findsOneWidget,
        );
        expect(tester.widget<IconButton>(decFinder).onPressed, isNull);

        // Extra taps at 0 must be ignored.
        await tester.tap(decFinder, warnIfMissed: false);
        await tester.pump();
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '0');

        // Drain the two queued -1 steps.
        completers[0].complete();
        await tester.pump();
        completers[1].complete();
        await tester.pump();

        expect(startedSteps, [-1, -1]);
      },
    );

    testWidgets(
      'queued write failure cancels remaining steps, rolls back to last confirmed quantity, and shows an error toast',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final startedSteps = <int>[];
        final completers = <Completer<void>>[];

        Future<void> onStep(SkuWithQuantity entry, int step) {
          startedSteps.add(step);
          final completer = Completer<void>();
          completers.add(completer);
          return completer.future;
        }

        await tester.pumpWidget(
          _buildMobileCardApp(onHandQuantity: 10, onStepSkuQuantity: onStep),
        );

        final incFinder = find.byKey(const Key('mobile_sku_inc_sku-1'));
        final qtyFinder = find.byKey(const Key('mobile_sku_qty_input_sku-1'));

        // Queue three +1 steps: 10 -> 11 -> 12 -> 13.
        await tester.tap(incFinder);
        await tester.pump();
        await tester.tap(incFinder);
        await tester.pump();
        await tester.tap(incFinder);
        await tester.pump();
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '13');

        // Step 1 succeeds (confirmed = 11); Step 2 fails.
        completers[0].complete();
        await tester.pump();
        expect(startedSteps, [1, 1]);

        completers[1].completeError(Exception('disk write failed'));
        await tester.pump();

        // Step 3 must be cancelled; UI rolls back to last confirmed value 11.
        expect(startedSteps, [1, 1]);
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '11');
        // Error toast is shown (top pill on mobile with error_outline icon).
        expect(find.byIcon(Icons.error_outline), findsOneWidget);

        // Drain toast auto-dismiss timer cleanly.
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'queued steps continue draining serially to persistence if widget unmounts mid-queue',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final startedSteps = <int>[];
        final completers = <Completer<void>>[];

        Future<void> onStep(SkuWithQuantity entry, int step) {
          startedSteps.add(step);
          final completer = Completer<void>();
          completers.add(completer);
          return completer.future;
        }

        await tester.pumpWidget(
          _buildMobileCardApp(onHandQuantity: 10, onStepSkuQuantity: onStep),
        );

        final incFinder = find.byKey(const Key('mobile_sku_inc_sku-1'));
        final decFinder = find.byKey(const Key('mobile_sku_dec_sku-1'));

        await tester.tap(incFinder);
        await tester.pump();
        await tester.tap(incFinder);
        await tester.pump();
        await tester.tap(decFinder);
        await tester.pump();
        expect(startedSteps, [1]);

        // Unmount the card while step 1 is still in flight.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        // Remaining queued steps must still flush serially without throwing.
        completers[0].complete();
        await tester.pump();
        expect(startedSteps, [1, 1]);

        completers[1].complete();
        await tester.pump();
        expect(startedSteps, [1, 1, -1]);

        completers[2].complete();
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
