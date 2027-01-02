import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/theme/app_theme.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/dialog_components.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('SuggestionChipStrip', () {
    testWidgets(
      'truncates long Item Code labels to a single line with ellipsis inside container bounds and exposes full text via Tooltip',
      (tester) async {
        const longItemCode =
            'JM-EXTREME-2026-AUTUMN-WINTER-HEAVY-WOOL-OVERCOAT-COLLECTION-99887766';
        String? selected;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(platform: TargetPlatform.windows),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  key: const Key('chip_strip_container'),
                  width: 320,
                  child: SuggestionChipStrip<String>(
                    items: const [longItemCode, 'SHORT-01'],
                    labelBuilder: (item) => item,
                    keyPrefix: 'register_item_code_suggestion_',
                    onSelected: (item) => selected = item,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        final containerRect = tester.getRect(
          find.byKey(const Key('chip_strip_container')),
        );
        final chipFinder = find.byKey(
          const Key('register_item_code_suggestion_$longItemCode'),
        );
        expect(chipFinder, findsOneWidget);

        final chipRect = tester.getRect(chipFinder);
        expect(
          chipRect.right,
          lessThanOrEqualTo(containerRect.right + 0.5),
          reason: 'Long chip must stay inside container bounds without clipping',
        );

        final labelFinder = find.descendant(
          of: chipFinder,
          matching: find.text(longItemCode),
        );
        expect(labelFinder, findsOneWidget);
        final labelWidget = tester.widget<Text>(labelFinder);
        expect(labelWidget.maxLines, 1);
        expect(labelWidget.overflow, TextOverflow.ellipsis);

        final tooltipFinder = find.byWidgetPredicate(
          (widget) => widget is Tooltip && widget.message == longItemCode,
        );
        expect(
          tooltipFinder,
          findsOneWidget,
          reason: 'Chip must expose full untruncated Item Code via Tooltip',
        );

        await tester.tap(chipFinder);
        await tester.pump();
        expect(selected, longItemCode);
      },
    );

    testWidgets(
      'handles ultra-narrow constraints (< 64px) safely without throwing clamp ArgumentError',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(platform: TargetPlatform.windows),
            home: Scaffold(
              body: SizedBox(
                width: 48,
                child: SuggestionChipStrip<String>(
                  items: const ['JM-001'],
                  labelBuilder: (item) => item,
                  keyPrefix: 'narrow_chip_',
                  onSelected: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('narrow_chip_JM-001')), findsOneWidget);
      },
    );
  });
}
