import 'package:material_ui/material_ui.dart';

/// A foreground/background color pair declared by [AppTokens] for automated
/// WCAG 2.1 contrast verification.
@immutable
class TokenContrastPair {
  const TokenContrastPair({
    required this.name,
    required this.foreground,
    required this.background,
  });

  final String name;
  final Color foreground;
  final Color background;
}

/// Standardized 4px spacing scale used across Windows desktop and Android
/// mobile screens.
abstract final class AppSpacing {
  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double xl = 20.0;
  static const double xxl = 24.0;
}

/// Standardized concentric corner radii (`Card 14`, `Control/Input 10`,
/// `Chip/Badge 6`, `Pill 999`).
abstract final class AppRadius {
  static const double card = 14.0;
  static const double control = 10.0;
  static const double chip = 6.0;
  static const double pill = 999.0;

  static const BorderRadius cardBorder = BorderRadius.all(
    Radius.circular(card),
  );
  static const BorderRadius controlBorder = BorderRadius.all(
    Radius.circular(control),
  );
  static const BorderRadius chipBorder = BorderRadius.all(
    Radius.circular(chip),
  );
  static const BorderRadius pillBorder = BorderRadius.all(
    Radius.circular(pill),
  );
}

/// Typography helpers for native system fonts and aligned tabular numerals
/// (`FontFeature.tabularFigures()`) on On-Hand Quantity and summary displays.
abstract final class AppTypography {
  static const List<FontFeature> tabularFigures = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  /// Returns [style] (or an empty [TextStyle] when null) with tabular numerals
  /// enabled so numeric columns align vertically.
  static TextStyle tabular(TextStyle? style) {
    final base = style ?? const TextStyle();
    final existing = base.fontFeatures;
    if (existing == null || existing.isEmpty) {
      return base.copyWith(fontFeatures: tabularFigures);
    }
    if (existing.contains(const FontFeature.tabularFigures())) {
      return base;
    }
    return base.copyWith(
      fontFeatures: <FontFeature>[...existing, const FontFeature.tabularFigures()],
    );
  }
}

/// Convenience extension for enabling tabular numerals on any [TextStyle].
extension AppTextStyleX on TextStyle {
  /// Returns a copy of this style with [FontFeature.tabularFigures] enabled.
  TextStyle get tabular => AppTypography.tabular(this);
}

/// Semantic Design Token [ThemeExtension] for JiuMi-Inventory's Apple HIG-aligned
/// light and dark appearances.
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.canvas,
    required this.surface,
    required this.subtleFill,
    required this.hairlineBorder,
    required this.primaryLabel,
    required this.secondaryLabel,
    required this.brandFill,
    required this.onBrandFill,
    required this.brandText,
    required this.brandTint,
    required this.onBrandTint,
    required this.destructiveFill,
    required this.onDestructiveFill,
    required this.destructiveText,
    required this.destructiveTint,
    required this.onDestructiveTint,
    required this.warningTint,
    required this.onWarningTint,
    required this.successTint,
    required this.onSuccessTint,
  });

  /// Neutral page/scaffold background (`#F5F5F7` light / `#111214` dark).
  final Color canvas;

  /// Elevated card and primary container surface (`#FFFFFF` light / `#1C1D20` dark).
  final Color surface;

  /// Subtle control, input field, and hover fill (`#F0F1F4` light / `#24262A` dark).
  final Color subtleFill;

  /// Hairline divider and subtle border (`#E2E4E9` light / `#2E3138` dark).
  final Color hairlineBorder;

  /// Primary text and icon color (`#1D1D1F` light / `#F5F5F7` dark).
  final Color primaryLabel;

  /// Secondary metadata and helper text (`#515155` light / `#A1A1A6` dark).
  final Color secondaryLabel;

  /// Restrained deep-teal brand fill for primary CTAs (`#1F6F5F`).
  final Color brandFill;

  /// High-contrast foreground on [brandFill] (`#FFFFFF`).
  final Color onBrandFill;

  /// Brand-colored text on neutral surfaces (`#185B4E` light / `#4EC4AB` dark).
  final Color brandText;

  /// Soft brand tint for active badges/banners (`#E7F3F0` light / `#16332D` dark).
  final Color brandTint;

  /// High-contrast text on [brandTint] (`#185B4E` light / `#5CD0B7` dark).
  final Color onBrandTint;

  /// Destructive fill for critical confirmations (`#D92D20` light / `#D9382E` dark).
  final Color destructiveFill;

  /// High-contrast foreground on [destructiveFill] (`#FFFFFF`).
  final Color onDestructiveFill;

  /// Destructive text on neutral surfaces (`#C42419` light / `#FF6961` dark).
  final Color destructiveText;

  /// Soft destructive tint for error banners/toasts (`#FDECEC` light / `#3A1B1B` dark).
  final Color destructiveTint;

  /// High-contrast foreground on [destructiveTint] (`#B42318` light / `#FF827A` dark).
  final Color onDestructiveTint;

  /// Calm amber warning tint for zero-stock SKUs (`#FFF4E5` light / `#382A14` dark).
  final Color warningTint;

  /// High-contrast foreground on [warningTint] (`#9A5B00` light / `#FFB84D` dark).
  final Color onWarningTint;

  /// Soft success tint for confirmation banners (`#EAF7EE` light / `#143322` dark).
  final Color successTint;

  /// High-contrast foreground on [successTint] (`#166534` light / `#4ADE80` dark).
  final Color onSuccessTint;

  /// Light appearance tokens (WCAG 2.1 AA >= 4.5:1 verified).
  static const AppTokens light = AppTokens(
    canvas: Color(0xFFF5F5F7),
    surface: Color(0xFFFFFFFF),
    subtleFill: Color(0xFFF0F1F4),
    hairlineBorder: Color(0xFFE2E4E9),
    primaryLabel: Color(0xFF1D1D1F),
    secondaryLabel: Color(0xFF515155),
    brandFill: Color(0xFF1F6F5F),
    onBrandFill: Color(0xFFFFFFFF),
    brandText: Color(0xFF185B4E),
    brandTint: Color(0xFFE7F3F0),
    onBrandTint: Color(0xFF185B4E),
    destructiveFill: Color(0xFFD92D20),
    onDestructiveFill: Color(0xFFFFFFFF),
    destructiveText: Color(0xFFC42419),
    destructiveTint: Color(0xFFFDECEC),
    onDestructiveTint: Color(0xFFB42318),
    warningTint: Color(0xFFFFF4E5),
    onWarningTint: Color(0xFF9A5B00),
    successTint: Color(0xFFEAF7EE),
    onSuccessTint: Color(0xFF166534),
  );

  /// Dark appearance tokens (WCAG 2.1 AA >= 4.5:1 verified).
  static const AppTokens dark = AppTokens(
    canvas: Color(0xFF111214),
    surface: Color(0xFF1C1D20),
    subtleFill: Color(0xFF24262A),
    hairlineBorder: Color(0xFF2E3138),
    primaryLabel: Color(0xFFF5F5F7),
    secondaryLabel: Color(0xFFA1A1A6),
    brandFill: Color(0xFF1F6F5F),
    onBrandFill: Color(0xFFFFFFFF),
    brandText: Color(0xFF4EC4AB),
    brandTint: Color(0xFF16332D),
    onBrandTint: Color(0xFF5CD0B7),
    destructiveFill: Color(0xFFD9382E),
    onDestructiveFill: Color(0xFFFFFFFF),
    destructiveText: Color(0xFFFF6961),
    destructiveTint: Color(0xFF3A1B1B),
    onDestructiveTint: Color(0xFFFF827A),
    warningTint: Color(0xFF382A14),
    onWarningTint: Color(0xFFFFB84D),
    successTint: Color(0xFF143322),
    onSuccessTint: Color(0xFF4ADE80),
  );

  /// Resolves [AppTokens] from the nearest [Theme], falling back to
  /// [AppTokens.dark] or [AppTokens.light] based on [ThemeData.brightness] when
  /// a widget test uses a bare [MaterialApp] without [AppTheme].
  static AppTokens of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppTokens>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  /// All declared foreground/background pairs subject to WCAG 2.1 AA >= 4.5:1
  /// contrast verification.
  List<TokenContrastPair> get contrastPairs => <TokenContrastPair>[
    TokenContrastPair(
      name: 'primaryLabel on surface',
      foreground: primaryLabel,
      background: surface,
    ),
    TokenContrastPair(
      name: 'primaryLabel on canvas',
      foreground: primaryLabel,
      background: canvas,
    ),
    TokenContrastPair(
      name: 'primaryLabel on subtleFill',
      foreground: primaryLabel,
      background: subtleFill,
    ),
    TokenContrastPair(
      name: 'secondaryLabel on surface',
      foreground: secondaryLabel,
      background: surface,
    ),
    TokenContrastPair(
      name: 'secondaryLabel on canvas',
      foreground: secondaryLabel,
      background: canvas,
    ),
    TokenContrastPair(
      name: 'secondaryLabel on subtleFill',
      foreground: secondaryLabel,
      background: subtleFill,
    ),
    TokenContrastPair(
      name: 'onBrandFill on brandFill',
      foreground: onBrandFill,
      background: brandFill,
    ),
    TokenContrastPair(
      name: 'brandText on surface',
      foreground: brandText,
      background: surface,
    ),
    TokenContrastPair(
      name: 'brandText on canvas',
      foreground: brandText,
      background: canvas,
    ),
    TokenContrastPair(
      name: 'onBrandTint on brandTint',
      foreground: onBrandTint,
      background: brandTint,
    ),
    TokenContrastPair(
      name: 'onDestructiveFill on destructiveFill',
      foreground: onDestructiveFill,
      background: destructiveFill,
    ),
    TokenContrastPair(
      name: 'destructiveText on surface',
      foreground: destructiveText,
      background: surface,
    ),
    TokenContrastPair(
      name: 'destructiveText on canvas',
      foreground: destructiveText,
      background: canvas,
    ),
    TokenContrastPair(
      name: 'onDestructiveTint on destructiveTint',
      foreground: onDestructiveTint,
      background: destructiveTint,
    ),
    TokenContrastPair(
      name: 'onWarningTint on warningTint',
      foreground: onWarningTint,
      background: warningTint,
    ),
    TokenContrastPair(
      name: 'onSuccessTint on successTint',
      foreground: onSuccessTint,
      background: successTint,
    ),
  ];

  @override
  AppTokens copyWith({
    Color? canvas,
    Color? surface,
    Color? subtleFill,
    Color? hairlineBorder,
    Color? primaryLabel,
    Color? secondaryLabel,
    Color? brandFill,
    Color? onBrandFill,
    Color? brandText,
    Color? brandTint,
    Color? onBrandTint,
    Color? destructiveFill,
    Color? onDestructiveFill,
    Color? destructiveText,
    Color? destructiveTint,
    Color? onDestructiveTint,
    Color? warningTint,
    Color? onWarningTint,
    Color? successTint,
    Color? onSuccessTint,
  }) {
    return AppTokens(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      subtleFill: subtleFill ?? this.subtleFill,
      hairlineBorder: hairlineBorder ?? this.hairlineBorder,
      primaryLabel: primaryLabel ?? this.primaryLabel,
      secondaryLabel: secondaryLabel ?? this.secondaryLabel,
      brandFill: brandFill ?? this.brandFill,
      onBrandFill: onBrandFill ?? this.onBrandFill,
      brandText: brandText ?? this.brandText,
      brandTint: brandTint ?? this.brandTint,
      onBrandTint: onBrandTint ?? this.onBrandTint,
      destructiveFill: destructiveFill ?? this.destructiveFill,
      onDestructiveFill: onDestructiveFill ?? this.onDestructiveFill,
      destructiveText: destructiveText ?? this.destructiveText,
      destructiveTint: destructiveTint ?? this.destructiveTint,
      onDestructiveTint: onDestructiveTint ?? this.onDestructiveTint,
      warningTint: warningTint ?? this.warningTint,
      onWarningTint: onWarningTint ?? this.onWarningTint,
      successTint: successTint ?? this.successTint,
      onSuccessTint: onSuccessTint ?? this.onSuccessTint,
    );
  }

  @override
  AppTokens lerp(ThemeExtension<AppTokens>? other, double t) {
    if (other is! AppTokens) return this;
    return AppTokens(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      subtleFill: Color.lerp(subtleFill, other.subtleFill, t)!,
      hairlineBorder: Color.lerp(hairlineBorder, other.hairlineBorder, t)!,
      primaryLabel: Color.lerp(primaryLabel, other.primaryLabel, t)!,
      secondaryLabel: Color.lerp(secondaryLabel, other.secondaryLabel, t)!,
      brandFill: Color.lerp(brandFill, other.brandFill, t)!,
      onBrandFill: Color.lerp(onBrandFill, other.onBrandFill, t)!,
      brandText: Color.lerp(brandText, other.brandText, t)!,
      brandTint: Color.lerp(brandTint, other.brandTint, t)!,
      onBrandTint: Color.lerp(onBrandTint, other.onBrandTint, t)!,
      destructiveFill: Color.lerp(destructiveFill, other.destructiveFill, t)!,
      onDestructiveFill: Color.lerp(
        onDestructiveFill,
        other.onDestructiveFill,
        t,
      )!,
      destructiveText: Color.lerp(destructiveText, other.destructiveText, t)!,
      destructiveTint: Color.lerp(destructiveTint, other.destructiveTint, t)!,
      onDestructiveTint: Color.lerp(
        onDestructiveTint,
        other.onDestructiveTint,
        t,
      )!,
      warningTint: Color.lerp(warningTint, other.warningTint, t)!,
      onWarningTint: Color.lerp(onWarningTint, other.onWarningTint, t)!,
      successTint: Color.lerp(successTint, other.successTint, t)!,
      onSuccessTint: Color.lerp(onSuccessTint, other.onSuccessTint, t)!,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppTokens &&
        other.canvas == canvas &&
        other.surface == surface &&
        other.subtleFill == subtleFill &&
        other.hairlineBorder == hairlineBorder &&
        other.primaryLabel == primaryLabel &&
        other.secondaryLabel == secondaryLabel &&
        other.brandFill == brandFill &&
        other.onBrandFill == onBrandFill &&
        other.brandText == brandText &&
        other.brandTint == brandTint &&
        other.onBrandTint == onBrandTint &&
        other.destructiveFill == destructiveFill &&
        other.onDestructiveFill == onDestructiveFill &&
        other.destructiveText == destructiveText &&
        other.destructiveTint == destructiveTint &&
        other.onDestructiveTint == onDestructiveTint &&
        other.warningTint == warningTint &&
        other.onWarningTint == onWarningTint &&
        other.successTint == successTint &&
        other.onSuccessTint == onSuccessTint;
  }

  @override
  int get hashCode => Object.hash(
    canvas,
    surface,
    subtleFill,
    hairlineBorder,
    primaryLabel,
    secondaryLabel,
    brandFill,
    onBrandFill,
    brandText,
    brandTint,
    onBrandTint,
    destructiveFill,
    onDestructiveFill,
    destructiveText,
    destructiveTint,
    onDestructiveTint,
    warningTint,
    onWarningTint,
    successTint,
    onSuccessTint,
  );
}

/// Convenience [BuildContext] accessor for [AppTokens].
extension AppTokensContext on BuildContext {
  AppTokens get appTokens => AppTokens.of(this);
}
