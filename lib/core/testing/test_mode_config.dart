import 'package:jiumi_inventory/core/testing/ai_test_display_controller.dart';
import 'package:material_ui/material_ui.dart';

/// Compile-time gate enabling Test Mode and test-only runtime hooks.
///
/// Defaults to `false` so standard/release builds tree-shake all test-mode
/// code paths completely. Supports `--dart-define=AI_TEST_BRIDGE=true`
/// (canonical) as well as `--dart-define=AI_TEST_MODE=true`.
const bool kAiTestBridgeEnabled = bool.fromEnvironment(
  'AI_TEST_BRIDGE',
  defaultValue: false,
);

const bool kAiTestModeFlagEnabled = bool.fromEnvironment(
  'AI_TEST_MODE',
  defaultValue: false,
);

const bool kAiTestModeEnabled = kAiTestBridgeEnabled || kAiTestModeFlagEnabled;

const int kDefaultAiTestBridgePort = 19317;

const String _kRawTestDataDir = String.fromEnvironment(
  'AI_TEST_DATA_DIR',
  defaultValue: '',
);

const String _kRawTestTargetPlatform = String.fromEnvironment(
  'AI_TEST_TARGET_PLATFORM',
  defaultValue: '',
);

const String _kRawTestThemeMode = String.fromEnvironment(
  'AI_TEST_THEME_MODE',
  defaultValue: '',
);

const String _kRawBridgePort = String.fromEnvironment(
  'AI_TEST_BRIDGE_PORT',
  defaultValue: '',
);

const String _kRawTestTextScale = String.fromEnvironment(
  'AI_TEST_TEXT_SCALE',
  defaultValue: '',
);

/// Immutable configuration resolved from compile-time `--dart-define` flags
/// when [kAiTestModeEnabled] is true.
@immutable
class TestModeConfig {
  const TestModeConfig({
    required this.enabled,
    this.dataDir,
    this.targetPlatformOverride,
    this.themeModeOverride,
    this.textScaleFactorOverride,
    this.bridgePort = kDefaultAiTestBridgePort,
  });

  factory TestModeConfig.fromRaw({
    required bool enabled,
    String rawDataDir = '',
    String rawTargetPlatform = '',
    String rawThemeMode = '',
    String rawTextScaleFactor = '',
    String rawBridgePort = '',
  }) {
    final trimmedDataDir = rawDataDir.trim();
    return TestModeConfig(
      enabled: enabled,
      dataDir: trimmedDataDir.isEmpty ? null : trimmedDataDir,
      targetPlatformOverride: parseTargetPlatform(rawTargetPlatform),
      themeModeOverride: parseThemeMode(rawThemeMode),
      textScaleFactorOverride: parseTextScaleFactor(rawTextScaleFactor),
      bridgePort: parseBridgePort(rawBridgePort),
    );
  }

  static final TestModeConfig current = kAiTestModeEnabled
      ? TestModeConfig.fromRaw(
          enabled: true,
          rawDataDir: _kRawTestDataDir,
          rawTargetPlatform: _kRawTestTargetPlatform,
          rawThemeMode: _kRawTestThemeMode,
          rawTextScaleFactor: _kRawTestTextScale,
          rawBridgePort: _kRawBridgePort,
        )
      : const TestModeConfig(enabled: false);

  final bool enabled;
  final String? dataDir;
  final TargetPlatform? targetPlatformOverride;
  final ThemeMode? themeModeOverride;
  final double? textScaleFactorOverride;
  final int bridgePort;

  TestModeConfig copyWith({
    bool? enabled,
    String? dataDir,
    TargetPlatform? targetPlatformOverride,
    ThemeMode? themeModeOverride,
    double? textScaleFactorOverride,
    int? bridgePort,
  }) {
    return TestModeConfig(
      enabled: enabled ?? this.enabled,
      dataDir: dataDir ?? this.dataDir,
      targetPlatformOverride:
          targetPlatformOverride ?? this.targetPlatformOverride,
      themeModeOverride: themeModeOverride ?? this.themeModeOverride,
      textScaleFactorOverride:
          textScaleFactorOverride ?? this.textScaleFactorOverride,
      bridgePort: bridgePort ?? this.bridgePort,
    );
  }

  static TargetPlatform? parseTargetPlatform(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'windows':
        return TargetPlatform.windows;
      case 'android':
        return TargetPlatform.android;
      case 'ios':
        return TargetPlatform.iOS;
      default:
        return null;
    }
  }

  static ThemeMode? parseThemeMode(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      case 'system':
        return ThemeMode.system;
      default:
        return null;
    }
  }

  static int parseBridgePort(String raw) {
    final parsed = int.tryParse(raw.trim());
    if (parsed == null || parsed < 0 || parsed > 65535) {
      return kDefaultAiTestBridgePort;
    }
    return parsed;
  }

  static double? parseTextScaleFactor(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parsed = double.tryParse(trimmed);
    if (parsed == null ||
        !parsed.isFinite ||
        parsed < AiTestDisplayController.minTextScaleFactor ||
        parsed > AiTestDisplayController.maxTextScaleFactor) {
      return null;
    }
    return parsed;
  }
}
