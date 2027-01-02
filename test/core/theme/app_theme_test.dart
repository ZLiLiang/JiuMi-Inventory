import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/theme/app_theme.dart';
import 'package:jiumi_inventory/features/mobile_inventory/mobile_inventory_screen.dart';
import 'package:jiumi_inventory/features/windows_inventory/windows_inventory_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_database.dart';

/// Independent W3C WCAG 2.1 relative luminance calculation.
/// https://www.w3.org/TR/WCAG21/#dfn-relative-luminance
double _relativeLuminance(Color color) {
  double linearize(double channel) {
    return channel <= 0.04045
        ? channel / 12.92
        : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  }

  final r = linearize(color.r);
  final g = linearize(color.g);
  final b = linearize(color.b);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/// Independent W3C WCAG 2.1 contrast ratio calculation.
/// https://www.w3.org/TR/WCAG21/#dfn-contrast-ratio
double _contrastRatio(Color foreground, Color background) {
  final l1 = _relativeLuminance(foreground);
  final l2 = _relativeLuminance(background);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  group('WCAG 2.1 contrast calculation sanity checks', () {
    test('black on white is 21:1 and identical colors are 1:1', () {
      expect(_contrastRatio(Colors.black, Colors.white), closeTo(21.0, 0.01));
      expect(
        _contrastRatio(const Color(0xFF1F6F5F), const Color(0xFF1F6F5F)),
        closeTo(1.0, 0.001),
      );
      expect(
        _contrastRatio(Colors.white, const Color(0xFF1F6F5F)),
        closeTo(6.00, 0.05),
      );
    });
  });

  group('AppTokens WCAG 2.1 AA contrast compliance (>= 4.5:1)', () {
    test('every declared light foreground/background pair meets >= 4.5:1', () {
      const tokens = AppTokens.light;
      expect(tokens.contrastPairs, isNotEmpty);

      for (final pair in tokens.contrastPairs) {
        final ratio = _contrastRatio(pair.foreground, pair.background);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason:
              'Light pair "${pair.name}" (${pair.foreground} on '
              '${pair.background}) has contrast ${ratio.toStringAsFixed(2)}:1 '
              '(< 4.5:1)',
        );
      }
    });

    test('every declared dark foreground/background pair meets >= 4.5:1', () {
      const tokens = AppTokens.dark;
      expect(tokens.contrastPairs, isNotEmpty);

      for (final pair in tokens.contrastPairs) {
        final ratio = _contrastRatio(pair.foreground, pair.background);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason:
              'Dark pair "${pair.name}" (${pair.foreground} on '
              '${pair.background}) has contrast ${ratio.toStringAsFixed(2)}:1 '
              '(< 4.5:1)',
        );
      }
    });

    test('light and dark SnackBar actionTextColor meets >= 4.5:1 contrast', () {
      for (final entry in <(String, ThemeData)>[
        ('light', AppTheme.light()),
        ('dark', AppTheme.dark()),
      ]) {
        final (mode, theme) = entry;
        final snackBarTheme = theme.snackBarTheme;
        final background = snackBarTheme.backgroundColor;
        final actionTextColor = snackBarTheme.actionTextColor;

        expect(
          background,
          isNotNull,
          reason: '$mode SnackBarThemeData.backgroundColor must be explicit',
        );
        expect(
          actionTextColor,
          isNotNull,
          reason: '$mode SnackBarThemeData.actionTextColor must be explicit',
        );

        final ratio = _contrastRatio(actionTextColor!, background!);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason:
              '$mode SnackBar actionTextColor ($actionTextColor) on '
              'backgroundColor ($background) has contrast '
              '${ratio.toStringAsFixed(2)}:1 (< 4.5:1)',
        );
      }
    });
  });

  group('AppTokens, spacing, concentric radii, and tabular numerals', () {
    test('light and dark palettes expose spec-defined neutral canvases and surfaces', () {
      expect(AppTokens.light.canvas, const Color(0xFFF5F5F7));
      expect(AppTokens.light.surface, const Color(0xFFFFFFFF));
      expect(AppTokens.light.subtleFill, const Color(0xFFF0F1F4));
      expect(AppTokens.light.hairlineBorder, const Color(0xFFE2E4E9));
      expect(AppTokens.light.brandFill, const Color(0xFF1F6F5F));

      expect(AppTokens.dark.canvas, const Color(0xFF111214));
      expect(AppTokens.dark.surface, const Color(0xFF1C1D20));
      expect(AppTokens.dark.subtleFill, const Color(0xFF24262A));
      expect(AppTokens.dark.hairlineBorder, const Color(0xFF2E3138));
      expect(AppTokens.dark.brandFill, const Color(0xFF1F6F5F));
    });

    test('AppTokens supports copyWith and lerp', () {
      final copied = AppTokens.light.copyWith(canvas: const Color(0xFFFAFAFA));
      expect(copied.canvas, const Color(0xFFFAFAFA));
      expect(copied.surface, AppTokens.light.surface);

      final lerpedStart = AppTokens.light.lerp(AppTokens.dark, 0.0);
      expect(lerpedStart.canvas, AppTokens.light.canvas);

      final lerpedEnd = AppTokens.light.lerp(AppTokens.dark, 1.0);
      expect(lerpedEnd.canvas, AppTokens.dark.canvas);

      final lerpedMid = AppTokens.light.lerp(AppTokens.dark, 0.5);
      expect(lerpedMid.canvas, Color.lerp(AppTokens.light.canvas, AppTokens.dark.canvas, 0.5));
    });

    test('4px spacing scale and four concentric corner radii match spec', () {
      expect(AppSpacing.xs, 4.0);
      expect(AppSpacing.sm, 8.0);
      expect(AppSpacing.md, 12.0);
      expect(AppSpacing.lg, 16.0);
      expect(AppSpacing.xl, 20.0);
      expect(AppSpacing.xxl, 24.0);

      expect(AppRadius.card, 14.0);
      expect(AppRadius.control, 10.0);
      expect(AppRadius.chip, 6.0);
      expect(AppRadius.pill, 999.0);
    });

    test('tabular numeral helpers attach FontFeature.tabularFigures()', () {
      const base = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
      final tabular = AppTypography.tabular(base);

      expect(tabular.fontSize, 15);
      expect(tabular.fontWeight, FontWeight.w600);
      expect(
        tabular.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );

      final fromExtension = base.tabular;
      expect(
        fromExtension.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    });

    test('AppTheme.light and AppTheme.dark register AppTokens and neutral scaffolds', () {
      final lightTheme = AppTheme.light();
      final darkTheme = AppTheme.dark();

      expect(lightTheme.useMaterial3, isTrue);
      expect(lightTheme.brightness, Brightness.light);
      expect(lightTheme.scaffoldBackgroundColor, AppTokens.light.canvas);
      expect(lightTheme.extension<AppTokens>(), AppTokens.light);

      expect(darkTheme.useMaterial3, isTrue);
      expect(darkTheme.brightness, Brightness.dark);
      expect(darkTheme.scaffoldBackgroundColor, AppTokens.dark.canvas);
      expect(darkTheme.extension<AppTokens>(), AppTokens.dark);
    });
  });

  group('JiuMiInventoryApp theme wiring', () {
    testWidgets(
      'preserves ThemeMode.system by default and exposes AppTokens.light in light mode',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);

        await tester.pumpWidget(
          JiuMiInventoryApp(
            targetPlatformOverride: TargetPlatform.windows,
            sessionFuture: Future.value(
              AppSession(
                database: db,
                storageMode: StorageMode.windowsInstalled,
                deviceId: kTestDeviceId,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final materialApp = tester.widget<MaterialApp>(
          find.byType(MaterialApp),
        );
        expect(materialApp.themeMode, ThemeMode.system);
        expect(materialApp.theme?.extension<AppTokens>(), AppTokens.light);
        expect(materialApp.darkTheme?.extension<AppTokens>(), AppTokens.dark);

        final screenContext = tester.element(
          find.byType(WindowsInventoryScreen),
        );
        expect(
          Theme.of(screenContext).extension<AppTokens>(),
          AppTokens.light,
        );
        expect(
          Theme.of(screenContext).scaffoldBackgroundColor,
          AppTokens.light.canvas,
        );
      },
    );

    testWidgets(
      'exposes AppTokens.dark and dark neutral canvas when ThemeMode.dark is active',
      (tester) async {
        final db = createInMemoryTestDatabase();
        addTearDown(db.close);

        await tester.pumpWidget(
          JiuMiInventoryApp(
            targetPlatformOverride: TargetPlatform.android,
            themeMode: ThemeMode.dark,
            sessionFuture: Future.value(
              AppSession(
                database: db,
                storageMode: StorageMode.androidPrivate,
                deviceId: kTestDeviceId,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final screenContext = tester.element(
          find.byType(MobileInventoryScreen),
        );
        expect(Theme.of(screenContext).brightness, Brightness.dark);
        expect(Theme.of(screenContext).extension<AppTokens>(), AppTokens.dark);
        expect(
          Theme.of(screenContext).scaffoldBackgroundColor,
          AppTokens.dark.canvas,
        );
      },
    );
  });
}
