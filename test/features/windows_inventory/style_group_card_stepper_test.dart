import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/theme/app_theme.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/style_group_card.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

const _kNow = 1700000000000;
const _kDeviceId = 'test-device-windows';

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

Widget _buildWindowsCardApp({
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
    theme: AppTheme.light(platform: TargetPlatform.windows),
    home: Scaffold(
      body: StyleGroupCard(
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
  group('StyleGroupCard optimistic SKU stepper queue', () {
    testWidgets(
      'rapid +1, +1, -1 clicks update UI immediately, execute serially, and ignore mid-queue parent refreshes',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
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
          _buildWindowsCardApp(onHandQuantity: 10, onStepSkuQuantity: onStep),
        );

        final incFinder = find.byKey(const Key('sku_inc_sku-1'));
        final decFinder = find.byKey(const Key('sku_dec_sku-1'));
        final qtyFinder = find.byKey(const Key('sku_qty_input_sku-1'));

        await tester.tap(incFinder);
        await tester.pump();
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '11');

        await tester.tap(incFinder);
        await tester.pump();
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '12');

        await tester.tap(decFinder);
        await tester.pump();
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '11');

        expect(startedSteps, [1]);
        expect(maxConcurrent, 1);

        // Complete step 1 and deliver mid-queue parent refresh (11).
        completers[0].complete();
        await tester.pump();
        await tester.pumpWidget(
          _buildWindowsCardApp(onHandQuantity: 11, onStepSkuQuantity: onStep),
        );
        await tester.pump();

        expect(startedSteps, [1, 1]);
        expect(maxConcurrent, 1);
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '11');

        // Complete step 2 and deliver mid-queue parent refresh (12).
        completers[1].complete();
        await tester.pump();
        await tester.pumpWidget(
          _buildWindowsCardApp(onHandQuantity: 12, onStepSkuQuantity: onStep),
        );
        await tester.pump();

        // Optimistic display '11' must not be overwritten by mid-queue '12'.
        expect(startedSteps, [1, 1, -1]);
        expect(maxConcurrent, 1);
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '11');

        // Complete step 3 and deliver reconciled parent value (11).
        completers[2].complete();
        await tester.pump();
        await tester.pumpWidget(
          _buildWindowsCardApp(onHandQuantity: 11, onStepSkuQuantity: onStep),
        );
        await tester.pump();

        expect(startedSteps, [1, 1, -1]);
        expect(maxConcurrent, 1);
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '11');
      },
    );

    testWidgets(
      'rapid -1 clicks near zero clamp at 0, disable decrement immediately, and never enqueue negative steps past 0',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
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
          _buildWindowsCardApp(onHandQuantity: 2, onStepSkuQuantity: onStep),
        );

        final decFinder = find.byKey(const Key('sku_dec_sku-1'));
        final qtyFinder = find.byKey(const Key('sku_qty_input_sku-1'));

        await tester.tap(decFinder);
        await tester.pump();
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '1');

        await tester.tap(decFinder);
        await tester.pump();
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '0');
        expect(tester.widget<IconButton>(decFinder).onPressed, isNull);

        await tester.tap(decFinder, warnIfMissed: false);
        await tester.pump();
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '0');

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
        tester.view.physicalSize = const Size(1280, 800);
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
          _buildWindowsCardApp(onHandQuantity: 10, onStepSkuQuantity: onStep),
        );

        final incFinder = find.byKey(const Key('sku_inc_sku-1'));
        final qtyFinder = find.byKey(const Key('sku_qty_input_sku-1'));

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

        expect(startedSteps, [1, 1]);
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '11');
        expect(find.byType(SnackBar), findsOneWidget);
      },
    );

    testWidgets(
      'queued steps continue draining serially to persistence if widget unmounts mid-queue',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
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
          _buildWindowsCardApp(onHandQuantity: 10, onStepSkuQuantity: onStep),
        );

        final incFinder = find.byKey(const Key('sku_inc_sku-1'));
        final decFinder = find.byKey(const Key('sku_dec_sku-1'));

        await tester.tap(incFinder);
        await tester.pump();
        await tester.tap(incFinder);
        await tester.pump();
        await tester.tap(decFinder);
        await tester.pump();
        expect(startedSteps, [1]);

        // Unmount card mid-drain.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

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

    testWidgets(
      'failed typed-quantity commit restores displayed quantity, shows error toast, and leaves no phantom stock for subsequent steps',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final startedSteps = <int>[];
        await tester.pumpWidget(
          _buildWindowsCardApp(
            onHandQuantity: 10,
            onSetSkuQuantity: (_, _) async {
              throw Exception('disk write failed');
            },
            onStepSkuQuantity: (_, step) async {
              startedSteps.add(step);
            },
          ),
        );

        final qtyFinder = find.byKey(const Key('sku_qty_input_sku-1'));
        final incFinder = find.byKey(const Key('sku_inc_sku-1'));

        await tester.enterText(qtyFinder, '25');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();

        // Must restore to confirmed 10 and surface a single error toast.
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '10');
        expect(find.byType(SnackBar), findsOneWidget);

        // Subsequent +1 click must step from confirmed 10 -> 11, never from phantom 25.
        await tester.tap(incFinder);
        await tester.pump();
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '11');
        expect(startedSteps, [1]);
      },
    );
  });
}
