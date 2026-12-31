import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:jiumi_inventory/core/testing/test_fixture_seeder.dart';
import 'package:material_ui/material_ui.dart';

import 'support/e2e_artifacts.dart';
import 'support/e2e_harness.dart';

const bool _kForceAllPlatforms = bool.fromEnvironment(
  'AI_E2E_ALL_PLATFORMS',
  defaultValue: false,
);

String _presetSlug(TestFixturePreset preset) {
  switch (preset) {
    case TestFixturePreset.empty:
      return 'empty';
    case TestFixturePreset.standardSeed:
      return 'standard_seed';
    case TestFixturePreset.extremeStress:
      return 'extreme_stress';
  }
}

String _themeSlug(ThemeMode mode) => mode == ThemeMode.dark ? 'dark' : 'light';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Journey 2: UI Visual Matrix Inspection E2E', () {
    testWidgets(
      'Windows desktop matrix: 1280x800 & 960x640 x light/dark x empty/standard/extreme + key dialogs',
      (tester) async {
        const viewports = <({String tag, Size size})>[
          (tag: '1280x800', size: Size(1280, 800)),
          (tag: '960x640', size: Size(960, 640)),
        ];
        const themes = <ThemeMode>[ThemeMode.light, ThemeMode.dark];
        const presets = <TestFixturePreset>[
          TestFixturePreset.empty,
          TestFixturePreset.standardSeed,
          TestFixturePreset.extremeStress,
        ];

        final harness = E2eAppHarness(
          runName: 'journey_2_ui_matrix',
          targetPlatform: TargetPlatform.windows,
          viewportSize: viewports.first.size,
          themeMode: ThemeMode.light,
          initialPreset: TestFixturePreset.empty,
        );
        await harness.launch(tester);

        E2eArtifactReport? report;
        final matrixCases = <String>[];
        try {
          for (var i = 0; i < presets.length; i++) {
            final preset = presets[i];
            if (i > 0) {
              await harness.resetWithPreset(tester, preset);
            }
            if (preset == TestFixturePreset.standardSeed) {
              await harness.waitForFinder(tester, find.text('JM-2026-01'));
            } else if (preset == TestFixturePreset.extremeStress) {
              await harness.waitForFinder(
                tester,
                find.textContaining('JM-EXTREME-2026'),
              );
            }

            final pSlug = _presetSlug(preset);
            for (final vp in viewports) {
              await harness.setViewportSize(tester, vp.size);
              for (final theme in themes) {
                await harness.setDisplayOverrides(tester, themeMode: theme);
                final ctx = tester.element(find.text('仓库 A'));
                expect(
                  Theme.of(ctx).brightness,
                  theme == ThemeMode.dark ? Brightness.dark : Brightness.light,
                );

                final step = '${pSlug}_${vp.tag}_${_themeSlug(theme)}_main';
                matrixCases.add(step);
                await harness.captureScreenshot(tester, step);
              }
            }

            // Capture key Windows dialogs on standard & extreme states across
            // both viewports and themes.
            if (preset != TestFixturePreset.empty) {
              final dialogViewport = preset == TestFixturePreset.standardSeed
                  ? viewports[0]
                  : viewports[1];
              final dialogTheme = preset == TestFixturePreset.standardSeed
                  ? ThemeMode.light
                  : ThemeMode.dark;
              await harness.setViewportSize(tester, dialogViewport.size);
              await harness.setDisplayOverrides(tester, themeMode: dialogTheme);

              // Register Stock Dialog
              await tester.tap(find.byKey(const Key('top_register_button')));
              await harness.waitForFinder(
                tester,
                find.byKey(const Key('register_item_code_field')),
              );
              await harness.pumpFor(tester, const Duration(milliseconds: 100));
              final regStep =
                  '${pSlug}_${dialogViewport.tag}_${_themeSlug(dialogTheme)}_register_dialog';
              matrixCases.add(regStep);
              await harness.captureScreenshot(tester, regStep);
              Navigator.of(
                tester.element(find.byKey(const Key('register_item_code_field'))),
              ).pop();
              await harness.waitUntilGone(
                tester,
                find.byKey(const Key('register_item_code_field')),
              );

              // Warehouse Settings Dialog
              await tester.tap(find.byKey(const Key('top_settings_button')));
              await harness.waitForFinder(
                tester,
                find.byKey(const Key('settings_close_button')),
              );
              await harness.pumpFor(tester, const Duration(milliseconds: 100));
              final settingsStep =
                  '${pSlug}_${dialogViewport.tag}_${_themeSlug(dialogTheme)}_settings_dialog';
              matrixCases.add(settingsStep);
              await harness.captureScreenshot(tester, settingsStep);
              await tester.tap(find.byKey(const Key('settings_close_button')));
              await harness.waitUntilGone(
                tester,
                find.byKey(const Key('settings_close_button')),
              );
            }
          }
        } finally {
          report = await harness.finalize(
            tester,
            extraMetadata: <String, Object?>{
              'matrix': 'windows_desktop',
              'viewports': viewports.map((v) => v.tag).toList(),
              'themes': themes.map(_themeSlug).toList(),
              'presets': presets.map(_presetSlug).toList(),
              'capturedSteps': matrixCases,
            },
          );
        }

        expect(report, isNotNull);
        expect(report!.screenshots.length, matrixCases.length);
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
      'Mobile portrait matrix: 390x844 x 1.0x/1.3x font scale x light/dark x empty/standard/extreme + key sheets/pages',
      (tester) async {
        const mobileViewport = Size(390, 844);
        const textScales = <({String tag, double factor})>[
          (tag: 'scale1_0', factor: 1.0),
          (tag: 'scale1_3', factor: 1.3),
        ];
        const themes = <ThemeMode>[ThemeMode.light, ThemeMode.dark];
        const presets = <TestFixturePreset>[
          TestFixturePreset.empty,
          TestFixturePreset.standardSeed,
          TestFixturePreset.extremeStress,
        ];

        final harness = E2eAppHarness(
          runName: 'journey_2_ui_matrix',
          targetPlatform: resolveMobileE2eTargetPlatform(),
          viewportSize: mobileViewport,
          themeMode: ThemeMode.light,
          textScaleFactor: 1.0,
          initialPreset: TestFixturePreset.empty,
        );
        await harness.launch(tester);

        E2eArtifactReport? report;
        final matrixCases = <String>[];
        try {
          for (var i = 0; i < presets.length; i++) {
            final preset = presets[i];
            if (i > 0) {
              await harness.resetWithPreset(tester, preset);
            }
            if (preset == TestFixturePreset.standardSeed) {
              await harness.waitForFinder(tester, find.text('JM-2026-01'));
            } else if (preset == TestFixturePreset.extremeStress) {
              await harness.waitForFinder(
                tester,
                find.textContaining('JM-EXTREME-2026'),
              );
            }

            final pSlug = _presetSlug(preset);
            for (final scale in textScales) {
              for (final theme in themes) {
                await harness.setDisplayOverrides(
                  tester,
                  themeMode: theme,
                  textScaleFactor: scale.factor,
                );
                final ctx = tester.element(find.text('仓库 A'));
                expect(
                  Theme.of(ctx).brightness,
                  theme == ThemeMode.dark ? Brightness.dark : Brightness.light,
                );
                expect(
                  MediaQuery.textScalerOf(ctx).scale(10.0),
                  closeTo(10.0 * scale.factor, 1e-3),
                );

                final step =
                    '${pSlug}_390x844_${scale.tag}_${_themeSlug(theme)}_main';
                matrixCases.add(step);
                await harness.captureScreenshot(tester, step);
              }
            }

            // Capture key mobile sheets & pages on standard (light 1.0x) and
            // extreme (dark 1.3x) states.
            if (preset != TestFixturePreset.empty) {
              final detailTheme = preset == TestFixturePreset.standardSeed
                  ? ThemeMode.light
                  : ThemeMode.dark;
              final detailScale = preset == TestFixturePreset.standardSeed
                  ? textScales[0]
                  : textScales[1];
              await harness.setDisplayOverrides(
                tester,
                themeMode: detailTheme,
                textScaleFactor: detailScale.factor,
              );

              // Warehouse Switcher Bottom Sheet
              await tester.tap(
                find.byKey(const Key('mobile_warehouse_switcher')),
              );
              await harness.waitForFinder(
                tester,
                find.byKey(const Key('warehouse_sheet_list')),
              );
              await harness.pumpFor(tester, const Duration(milliseconds: 100));
              final sheetStep =
                  '${pSlug}_390x844_${detailScale.tag}_${_themeSlug(detailTheme)}_warehouse_sheet';
              matrixCases.add(sheetStep);
              await harness.captureScreenshot(tester, sheetStep);
              Navigator.of(
                tester.element(find.byKey(const Key('warehouse_sheet_list'))),
              ).pop();
              await harness.waitUntilGone(
                tester,
                find.byKey(const Key('warehouse_sheet_list')),
              );

              // Register Stock Page
              await tester.tap(find.byKey(const Key('mobile_register_button')));
              await harness.waitForFinder(
                tester,
                find.byKey(const Key('mobile_register_item_code_field')),
              );
              await harness.pumpFor(tester, const Duration(milliseconds: 100));
              final regStep =
                  '${pSlug}_390x844_${detailScale.tag}_${_themeSlug(detailTheme)}_register_page';
              matrixCases.add(regStep);
              await harness.captureScreenshot(tester, regStep);
              Navigator.of(
                tester.element(
                  find.byKey(const Key('mobile_register_item_code_field')),
                ),
              ).pop();
              await harness.waitUntilGone(
                tester,
                find.byKey(const Key('mobile_register_item_code_field')),
              );

              // Mobile Settings Page
              await tester.tap(
                find.byKey(const Key('mobile_more_menu_button')),
              );
              await harness.waitForFinder(
                tester,
                find.byKey(const Key('mobile_menu_settings')),
              );
              await tester.pumpAndSettle();
              await tester.tap(find.byKey(const Key('mobile_menu_settings')));
              await harness.waitForFinder(
                tester,
                find.byKey(const Key('mobile_settings_back_button')),
              );
              await tester.pumpAndSettle();
              final settingsStep =
                  '${pSlug}_390x844_${detailScale.tag}_${_themeSlug(detailTheme)}_settings_page';
              matrixCases.add(settingsStep);
              await harness.captureScreenshot(tester, settingsStep);
              await tester.tap(
                find.byKey(const Key('mobile_settings_back_button')),
              );
              await harness.waitUntilGone(
                tester,
                find.byKey(const Key('mobile_settings_back_button')),
              );
            }
          }
        } finally {
          report = await harness.finalize(
            tester,
            extraMetadata: <String, Object?>{
              'matrix': 'mobile_portrait',
              'viewport': '390x844',
              'textScales': textScales.map((s) => s.factor).toList(),
              'themes': themes.map(_themeSlug).toList(),
              'presets': presets.map(_presetSlug).toList(),
              'capturedSteps': matrixCases,
            },
          );
        }

        expect(report, isNotNull);
        expect(report!.screenshots.length, matrixCases.length);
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
