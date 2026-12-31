import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/testing/test_mode_config.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('TestModeConfig', () {
    test('defaults to disabled when compile-time defines are not set', () {
      expect(kAiTestModeEnabled, isFalse);
      expect(TestModeConfig.current.enabled, isFalse);
      expect(TestModeConfig.current.dataDir, isNull);
      expect(TestModeConfig.current.targetPlatformOverride, isNull);
      expect(TestModeConfig.current.themeModeOverride, isNull);
    });

    test('parses target platform override names cleanly', () {
      expect(
        TestModeConfig.parseTargetPlatform('windows'),
        TargetPlatform.windows,
      );
      expect(
        TestModeConfig.parseTargetPlatform('ANDROID'),
        TargetPlatform.android,
      );
      expect(
        TestModeConfig.parseTargetPlatform(' ios '),
        TargetPlatform.iOS,
      );
      expect(TestModeConfig.parseTargetPlatform(''), isNull);
      expect(TestModeConfig.parseTargetPlatform('unknown'), isNull);
    });

    test('parses theme mode override names cleanly', () {
      expect(TestModeConfig.parseThemeMode('light'), ThemeMode.light);
      expect(TestModeConfig.parseThemeMode('DARK'), ThemeMode.dark);
      expect(TestModeConfig.parseThemeMode(' system '), ThemeMode.system);
      expect(TestModeConfig.parseThemeMode(''), isNull);
      expect(TestModeConfig.parseThemeMode('invalid'), isNull);
    });

    test('normalizes blank dataDir to null', () {
      final config = TestModeConfig.fromRaw(
        enabled: true,
        rawDataDir: '   ',
        rawTargetPlatform: 'windows',
        rawThemeMode: 'dark',
      );
      expect(config.enabled, isTrue);
      expect(config.dataDir, isNull);
      expect(config.targetPlatformOverride, TargetPlatform.windows);
      expect(config.themeModeOverride, ThemeMode.dark);
    });
  });
}
