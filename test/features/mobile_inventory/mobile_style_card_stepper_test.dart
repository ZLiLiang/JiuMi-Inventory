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

    testWidgets(
      'failed typed-quantity commit restores displayed quantity, shows error toast, and leaves no phantom stock for subsequent steps',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final startedSteps = <int>[];
        await tester.pumpWidget(
          _buildMobileCardApp(
            onHandQuantity: 10,
            onSetSkuQuantity: (_, _) async {
              throw Exception('disk write failed');
            },
            onStepSkuQuantity: (_, step) async {
              startedSteps.add(step);
            },
          ),
        );

        final qtyFinder = find.byKey(const Key('mobile_sku_qty_input_sku-1'));
        final incFinder = find.byKey(const Key('mobile_sku_inc_sku-1'));

        await tester.enterText(qtyFinder, '25');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();

        // Must restore to confirmed 10 and surface a single error toast.
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '10');
        expect(find.byIcon(Icons.error_outline), findsOneWidget);

        // Subsequent +1 tap must step from confirmed 10 -> 11, never from phantom 25.
        await tester.tap(incFinder);
        await tester.pump();
        expect(tester.widget<TextField>(qtyFinder).controller?.text, '11');
        expect(startedSteps, [1]);

        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
      },
    );
  });

  group('MobileStyleCard adaptive single-row SKU stepper width (#139)', () {
    Widget buildAdaptiveCardApp({
      required int onHandQuantity,
      required Brightness brightness,
      required double textScale,
      String color = '高级定制焦糖驼色拼深海藏青双面羊绒渐变色',
      String size = '加肥加大特体 4XL (190/116A 定制加长袖版)',
      Future<void> Function(SkuWithQuantity skuEntry, int step)?
          onStepSkuQuantity,
      Future<void> Function(SkuWithQuantity skuEntry, int targetQuantity)?
          onSetSkuQuantity,
    }) {
      final sku = SkusData(
        id: 'sku-stress',
        styleId: _kStyle.id,
        color: color,
        colorNorm: color,
        size: size,
        sizeNorm: size,
        createdAt: _kNow,
        updatedAt: _kNow,
        updatedByDeviceId: _kDeviceId,
      );
      return MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: brightness == Brightness.dark
            ? AppTheme.dark(platform: TargetPlatform.android)
            : AppTheme.light(platform: TargetPlatform.android),
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          );
        },
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: MobileStyleCard(
              detail: StyleDetail(
                style: _kStyle,
                skus: [
                  SkuWithQuantity(sku: sku, onHandQuantity: onHandQuantity),
                ],
                totalQuantity: onHandQuantity,
              ),
              onStepSkuQuantity: onStepSkuQuantity ?? (_, _) async {},
              onSetSkuQuantity: onSetSkuQuantity ?? (_, _) async {},
            ),
          ),
        ),
      );
    }

    testWidgets(
      '5-digit quantities (98765, 50000, 12345) render unclipped on 390x844 at 1.0x and 1.3x in light and dark themes with single-row layout and >= 44x48 targets',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        for (final brightness in [Brightness.light, Brightness.dark]) {
          for (final scale in [1.0, 1.3]) {
            for (final qty in [98765, 50000, 12345]) {
              await tester.pumpWidget(
                buildAdaptiveCardApp(
                  onHandQuantity: qty,
                  brightness: brightness,
                  textScale: scale,
                ),
              );
              await tester.pumpAndSettle();

              final labelFinder =
                  find.byKey(const Key('mobile_sku_label_sku-stress'));
              final decFinder =
                  find.byKey(const Key('mobile_sku_dec_sku-stress'));
              final qtyFinder =
                  find.byKey(const Key('mobile_sku_qty_input_sku-stress'));
              final incFinder =
                  find.byKey(const Key('mobile_sku_inc_sku-stress'));
              final rowFinder =
                  find.byKey(const Key('mobile_sku_row_sku-stress'));

              // Zero RenderFlex overflow or framework errors.
              expect(
                tester.takeException(),
                isNull,
                reason:
                    'Unexpected layout exception for qty=$qty scale=$scale brightness=$brightness',
              );

              // Exact text displayed with zero horizontal clipping/scroll.
              final editableState = tester.state<EditableTextState>(
                find.descendant(
                  of: qtyFinder,
                  matching: find.byType(EditableText),
                ),
              );
              expect(editableState.widget.controller.text, qty.toString());
              expect(
                editableState.renderEditable.maxScrollExtent,
                0.0,
                reason:
                    '5-digit qty=$qty clipped horizontally at scale=$scale brightness=$brightness',
              );

              // Touch targets >= 44x48 on - and + controls.
              final decRect = tester.getRect(decFinder);
              final incRect = tester.getRect(incFinder);
              final qtyRect = tester.getRect(qtyFinder);
              final labelRect = tester.getRect(labelFinder);
              final rowRect = tester.getRect(rowFinder);

              expect(decRect.width, greaterThanOrEqualTo(44));
              expect(decRect.height, greaterThanOrEqualTo(48));
              expect(incRect.width, greaterThanOrEqualTo(44));
              expect(incRect.height, greaterThanOrEqualTo(48));

              // Single horizontal row: label -> dec -> qty -> inc left-to-right, within row bounds.
              expect(labelRect.right, lessThanOrEqualTo(decRect.left));
              expect(decRect.right, lessThanOrEqualTo(qtyRect.left + 0.5));
              expect(qtyRect.right, lessThanOrEqualTo(incRect.left + 0.5));
              expect(incRect.right, lessThanOrEqualTo(rowRect.right));
              expect(
                (decRect.center.dy - incRect.center.dy).abs(),
                lessThanOrEqualTo(1.0),
              );

              // Long Color / Size label ellipsizes gracefully across up to 2 lines.
              final labelText = tester.widget<Text>(
                find.descendant(
                  of: labelFinder,
                  matching: find.byType(Text),
                ),
              );
              expect(labelText.maxLines, 2);
              expect(labelText.overflow, TextOverflow.ellipsis);
            }
          }
        }
      },
    );

    testWidgets(
      'stepper input expands live when typing 5 digits or stepping 9999 -> 10000 without clipping or overflow',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          buildAdaptiveCardApp(
            onHandQuantity: 5,
            brightness: Brightness.light,
            textScale: 1.3,
          ),
        );
        await tester.pumpAndSettle();

        final qtyFinder =
            find.byKey(const Key('mobile_sku_qty_input_sku-stress'));
        final initialWidth = tester.getSize(qtyFinder).width;

        await tester.enterText(qtyFinder, '98765');
        await tester.pump();

        expect(tester.takeException(), isNull);
        final expandedWidth = tester.getSize(qtyFinder).width;
        expect(expandedWidth, greaterThan(initialWidth));

        final editableState = tester.state<EditableTextState>(
          find.descendant(
            of: qtyFinder,
            matching: find.byType(EditableText),
          ),
        );
        expect(editableState.renderEditable.maxScrollExtent, 0.0);

        // Also verify stepping across the 4-digit -> 5-digit boundary (9999 -> 10000).
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          buildAdaptiveCardApp(
            onHandQuantity: 9999,
            brightness: Brightness.dark,
            textScale: 1.3,
          ),
        );
        await tester.pumpAndSettle();

        final incFinder = find.byKey(const Key('mobile_sku_inc_sku-stress'));
        await tester.tap(incFinder);
        await tester.pump();

        expect(tester.takeException(), isNull);
        final steppedEditable = tester.state<EditableTextState>(
          find.descendant(
            of: qtyFinder,
            matching: find.byType(EditableText),
          ),
        );
        expect(steppedEditable.widget.controller.text, '10000');
        expect(steppedEditable.renderEditable.maxScrollExtent, 0.0);
      },
    );

    testWidgets(
      'extreme 7-digit quantity at 1.3x scale on 390x844 stays single-row with zero overflow and >= 44x48 touch targets',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          buildAdaptiveCardApp(
            onHandQuantity: 1234567,
            brightness: Brightness.light,
            textScale: 1.3,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        final labelFinder =
            find.byKey(const Key('mobile_sku_label_sku-stress'));
        final decFinder = find.byKey(const Key('mobile_sku_dec_sku-stress'));
        final qtyFinder =
            find.byKey(const Key('mobile_sku_qty_input_sku-stress'));
        final incFinder = find.byKey(const Key('mobile_sku_inc_sku-stress'));

        expect(tester.getSize(decFinder).width, greaterThanOrEqualTo(44));
        expect(tester.getSize(decFinder).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(incFinder).width, greaterThanOrEqualTo(44));
        expect(tester.getSize(incFinder).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(labelFinder).width, greaterThan(80));

        final editableState = tester.state<EditableTextState>(
          find.descendant(
            of: qtyFinder,
            matching: find.byType(EditableText),
          ),
        );
        expect(editableState.widget.controller.text, '1234567');
        expect(editableState.renderEditable.maxScrollExtent, 0.0);
      },
    );
  });
}
