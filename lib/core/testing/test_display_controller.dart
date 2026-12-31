import 'package:material_ui/material_ui.dart';

/// Lightweight runtime controller for Test Mode and E2E visual matrix tests to
/// override [ThemeMode] (light/dark) and [MediaQueryData.textScaler]
/// (`textScaleFactor`, e.g. `1.3`) without altering normal release-mode defaults.
class TestDisplayController extends ChangeNotifier {
  TestDisplayController({
    ThemeMode? themeMode,
    double? textScaleFactor,
  }) : _textScaleFactor = _validateTextScaleFactor(textScaleFactor) {
    _themeMode = themeMode;
  }

  ThemeMode? _themeMode;
  double? _textScaleFactor;

  ThemeMode? get themeMode => _themeMode;
  double? get textScaleFactor => _textScaleFactor;

  static double? _validateTextScaleFactor(double? factor) {
    if (factor == null) return null;
    if (!factor.isFinite || factor <= 0) {
      throw ArgumentError.value(
        factor,
        'textScaleFactor',
        'Must be a positive finite number.',
      );
    }
    return factor;
  }

  void setThemeMode(ThemeMode? mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
  }

  void setTextScaleFactor(double? factor) {
    final validated = _validateTextScaleFactor(factor);
    if (_textScaleFactor == validated) return;
    _textScaleFactor = validated;
    notifyListeners();
  }

  void update({
    ThemeMode? themeMode,
    double? textScaleFactor,
    bool clearThemeMode = false,
    bool clearTextScaleFactor = false,
  }) {
    final nextThemeMode =
        clearThemeMode ? null : (themeMode ?? _themeMode);
    final nextTextScaleFactor = clearTextScaleFactor
        ? null
        : (textScaleFactor != null
            ? _validateTextScaleFactor(textScaleFactor)
            : _textScaleFactor);

    if (_themeMode == nextThemeMode &&
        _textScaleFactor == nextTextScaleFactor) {
      return;
    }
    _themeMode = nextThemeMode;
    _textScaleFactor = nextTextScaleFactor;
    notifyListeners();
  }

  void reset() {
    if (_themeMode == null && _textScaleFactor == null) return;
    _themeMode = null;
    _textScaleFactor = null;
    notifyListeners();
  }
}
