import 'package:material_ui/material_ui.dart';

/// Lightweight runtime display override controller used in Test Mode, E2E
/// visual matrix tests, and the Loopback AI Test Bridge to dynamically switch
/// [ThemeMode] and `textScaleFactor` without restarting the application.
class AiTestDisplayController extends ChangeNotifier {
  AiTestDisplayController({
    ThemeMode initialThemeMode = ThemeMode.system,
    double initialTextScaleFactor = 1.0,
  })  : _initialThemeMode = initialThemeMode,
        _initialTextScaleFactor = _validateTextScaleFactor(
          initialTextScaleFactor,
        ),
        _themeMode = initialThemeMode,
        _textScaleFactor = _validateTextScaleFactor(initialTextScaleFactor);

  static const double minTextScaleFactor = 0.5;
  static const double maxTextScaleFactor = 3.0;

  final ThemeMode _initialThemeMode;
  final double _initialTextScaleFactor;
  ThemeMode _themeMode;
  double _textScaleFactor;

  ThemeMode get themeMode => _themeMode;
  double get textScaleFactor => _textScaleFactor;

  void setThemeMode(ThemeMode mode) {
    update(themeMode: mode);
  }

  void setTextScaleFactor(double factor) {
    update(textScaleFactor: factor);
  }

  void update({
    ThemeMode? themeMode,
    double? textScaleFactor,
  }) {
    final nextTheme = themeMode ?? _themeMode;
    final nextScale = textScaleFactor == null
        ? _textScaleFactor
        : _validateTextScaleFactor(textScaleFactor);
    if (nextTheme == _themeMode && nextScale == _textScaleFactor) {
      return;
    }
    _themeMode = nextTheme;
    _textScaleFactor = nextScale;
    notifyListeners();
  }

  void reset() {
    update(
      themeMode: _initialThemeMode,
      textScaleFactor: _initialTextScaleFactor,
    );
  }

  Map<String, Object?> toJson() => {
        'themeMode': _themeMode.name,
        'textScaleFactor': _textScaleFactor,
      };

  static double _validateTextScaleFactor(double value) {
    if (value.isNaN ||
        value.isInfinite ||
        value < minTextScaleFactor ||
        value > maxTextScaleFactor) {
      throw ArgumentError.value(
        value,
        'textScaleFactor',
        'Must be between $minTextScaleFactor and $maxTextScaleFactor.',
      );
    }
    return value;
  }
}
