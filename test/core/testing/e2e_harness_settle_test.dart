import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

import '../../../integration_test/support/e2e_harness.dart';

void main() {
  group('E2eAppHarness animation settling', () {
    testWidgets(
      'setDisplayOverrides settles AnimatedTheme to final dark surface color',
      (tester) async {
        final harness = E2eAppHarness(
          runName: 'settle_theme_test',
          targetPlatform: TargetPlatform.windows,
          themeMode: ThemeMode.light,
        );
        addTearDown(harness.displayController.dispose);

        final lightTheme = AppTheme.light(platform: TargetPlatform.windows);
        final darkTheme = AppTheme.dark(platform: TargetPlatform.windows);

        await tester.pumpWidget(
          ListenableBuilder(
            listenable: harness.displayController,
            builder: (context, _) => MaterialApp(
              theme: lightTheme,
              darkTheme: darkTheme,
              themeMode: harness.displayController.themeMode,
              home: const Scaffold(
                body: Center(child: Text('Theme Probe')),
              ),
            ),
          ),
        );

        final initialCtx = tester.element(find.text('Theme Probe'));
        expect(
          Theme.of(initialCtx).colorScheme.surface,
          lightTheme.colorScheme.surface,
        );

        await harness.setDisplayOverrides(tester, themeMode: ThemeMode.dark);

        final settledCtx = tester.element(find.text('Theme Probe'));
        expect(
          Theme.of(settledCtx).brightness,
          Brightness.dark,
        );
        expect(
          Theme.of(settledCtx).colorScheme.surface,
          darkTheme.colorScheme.surface,
        );
        expect(
          Theme.of(settledCtx).scaffoldBackgroundColor,
          darkTheme.scaffoldBackgroundColor,
        );
      },
    );

    testWidgets(
      'settleAnimations settles dialog fade transition to full opacity',
      (tester) async {
        final harness = E2eAppHarness(
          runName: 'settle_dialog_test',
          targetPlatform: TargetPlatform.windows,
        );
        addTearDown(harness.displayController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () {
                      showDialog<void>(
                        context: context,
                        builder: (_) => const AlertDialog(
                          key: Key('probe_dialog'),
                          title: Text('Dialog Probe'),
                        ),
                      );
                    },
                    child: const Text('Open Dialog'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Dialog'));
        await tester.pump();
        expect(find.byKey(const Key('probe_dialog')), findsOneWidget);

        await harness.settleAnimations(tester);

        // Verify all FadeTransition ancestors of the dialog have settled at 1.0.
        final fades = tester.widgetList<FadeTransition>(
          find.ancestor(
            of: find.byKey(const Key('probe_dialog')),
            matching: find.byType(FadeTransition),
          ),
        );
        for (final fade in fades) {
          expect(fade.opacity.value, closeTo(1.0, 1e-6));
        }
      },
    );

    testWidgets(
      'settleAnimations continues past minDuration until a 450ms animation completes',
      (tester) async {
        final harness = E2eAppHarness(
          runName: 'settle_long_anim_test',
          targetPlatform: TargetPlatform.android,
        );
        addTearDown(harness.displayController.dispose);

        var targetOpacity = 0.0;
        late StateSetter triggerUpdate;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                triggerUpdate = setState;
                return Scaffold(
                  body: AnimatedOpacity(
                    key: const Key('long_fade'),
                    opacity: targetOpacity,
                    duration: const Duration(milliseconds: 450),
                    child: const Text('Long Fade Probe'),
                  ),
                );
              },
            ),
          ),
        );

        triggerUpdate(() => targetOpacity = 1.0);
        await harness.settleAnimations(
          tester,
          minDuration: const Duration(milliseconds: 300),
        );

        final fade = tester.widget<FadeTransition>(
          find.descendant(
            of: find.byKey(const Key('long_fade')),
            matching: find.byType(FadeTransition),
          ),
        );
        expect(fade.opacity.value, closeTo(1.0, 1e-6));
      },
    );

    testWidgets(
      'settleAnimations returns cleanly within timeout when a repeating animation is present',
      (tester) async {
        final harness = E2eAppHarness(
          runName: 'settle_repeating_test',
          targetPlatform: TargetPlatform.windows,
        );
        addTearDown(harness.displayController.dispose);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Center(child: CircularProgressIndicator()),
            ),
          ),
        );

        await harness.settleAnimations(
          tester,
          minDuration: const Duration(milliseconds: 100),
          timeout: const Duration(milliseconds: 250),
        );

        expect(find.byType(CircularProgressIndicator), findsOneWidget);
      },
    );
  });
}
