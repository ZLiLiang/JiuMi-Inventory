import 'package:jiumi_inventory/core/theme/app_tokens.dart';
import 'package:material_ui/material_ui.dart';

export 'package:jiumi_inventory/core/theme/app_tokens.dart';

/// Centralized light and dark [ThemeData] builders aligned with Apple HIG
/// design discipline translated to Material 3.
abstract final class AppTheme {
  /// Builds the light-mode [ThemeData] backed by [AppTokens.light].
  static ThemeData light({TargetPlatform? platform}) {
    return _buildTheme(
      brightness: Brightness.light,
      tokens: AppTokens.light,
      platform: platform,
    );
  }

  /// Builds the dark-mode [ThemeData] backed by [AppTokens.dark].
  static ThemeData dark({TargetPlatform? platform}) {
    return _buildTheme(
      brightness: Brightness.dark,
      tokens: AppTokens.dark,
      platform: platform,
    );
  }

  static ThemeData _buildTheme({
    required Brightness brightness,
    required AppTokens tokens,
    TargetPlatform? platform,
  }) {
    final isDark = brightness == Brightness.dark;
    final inverseSurface = isDark
        ? const Color(0xFFF5F5F7)
        : const Color(0xFF1D1D1F);
    final onInverseSurface = isDark
        ? const Color(0xFF111214)
        : const Color(0xFFFFFFFF);
    final inversePrimary = isDark
        ? const Color(0xFF1F6F5F)
        : const Color(0xFF4EC4AB);

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: tokens.brandFill,
      onPrimary: tokens.onBrandFill,
      primaryContainer: tokens.brandTint,
      onPrimaryContainer: tokens.onBrandTint,
      secondary: tokens.brandText,
      onSecondary: isDark ? tokens.canvas : tokens.onBrandFill,
      secondaryContainer: tokens.subtleFill,
      onSecondaryContainer: tokens.primaryLabel,
      tertiary: tokens.onWarningTint,
      onTertiary: tokens.surface,
      tertiaryContainer: tokens.warningTint,
      onTertiaryContainer: tokens.onWarningTint,
      error: tokens.destructiveFill,
      onError: tokens.onDestructiveFill,
      errorContainer: tokens.destructiveTint,
      onErrorContainer: tokens.onDestructiveTint,
      surface: tokens.surface,
      onSurface: tokens.primaryLabel,
      onSurfaceVariant: tokens.secondaryLabel,
      surfaceContainerLowest: tokens.surface,
      surfaceContainerLow: tokens.canvas,
      surfaceContainer: tokens.subtleFill,
      surfaceContainerHigh: tokens.subtleFill,
      surfaceContainerHighest: tokens.subtleFill,
      outline: tokens.hairlineBorder,
      outlineVariant: tokens.hairlineBorder,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: inverseSurface,
      onInverseSurface: onInverseSurface,
      inversePrimary: inversePrimary,
      surfaceTint: Colors.transparent,
    );

    final inputBorder = OutlineInputBorder(
      borderRadius: AppRadius.controlBorder,
      borderSide: BorderSide(color: tokens.hairlineBorder),
    );
    final focusedInputBorder = OutlineInputBorder(
      borderRadius: AppRadius.controlBorder,
      borderSide: BorderSide(color: tokens.brandFill, width: 1.5),
    );
    final errorInputBorder = OutlineInputBorder(
      borderRadius: AppRadius.controlBorder,
      borderSide: BorderSide(color: tokens.destructiveFill),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      platform: platform,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: tokens.canvas,
      canvasColor: tokens.canvas,
      dividerColor: tokens.hairlineBorder,
      dividerTheme: DividerThemeData(
        color: tokens.hairlineBorder,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: tokens.surface,
        foregroundColor: tokens.primaryLabel,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: tokens.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardBorder,
          side: BorderSide(color: tokens.hairlineBorder),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: tokens.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.cardBorder),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: tokens.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.card),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.subtleFill,
        hintStyle: TextStyle(color: tokens.secondaryLabel),
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: focusedInputBorder,
        errorBorder: errorInputBorder,
        focusedErrorBorder: errorInputBorder,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: const RoundedRectangleBorder(
            borderRadius: AppRadius.controlBorder,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: tokens.hairlineBorder),
          shape: const RoundedRectangleBorder(
            borderRadius: AppRadius.controlBorder,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: const RoundedRectangleBorder(
            borderRadius: AppRadius.controlBorder,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: inverseSurface,
        contentTextStyle: TextStyle(color: onInverseSurface),
        actionTextColor: isDark
            ? AppTokens.light.brandText
            : AppTokens.dark.brandText,
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(
          borderRadius: AppRadius.controlBorder,
        ),
      ),
      extensions: <ThemeExtension<dynamic>>[tokens],
    );
  }
}
