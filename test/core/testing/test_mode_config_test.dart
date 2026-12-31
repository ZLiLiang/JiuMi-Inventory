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
      expect(TestModeConfig.current.textScaleFactorOverride, isNull);
      expect(TestModeConfig.current.bridgePort, kDefaultAiTestBridgePort);
      expect(kDefaultAiTestBridgePort, 19317);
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

    test('parses bridge port with safe fallback to default 19317', () {
      expect(TestModeConfig.parseBridgePort('19317'), 19317);
      expect(TestModeConfig.parseBridgePort(' 20001 '), 20001);
      expect(TestModeConfig.parseBridgePort('0'), 0);
      expect(TestModeConfig.parseBridgePort(''), kDefaultAiTestBridgePort);
      expect(TestModeConfig.parseBridgePort('-1'), kDefaultAiTestBridgePort);
      expect(TestModeConfig.parseBridgePort('70000'), kDefaultAiTestBridgePort);
      expect(TestModeConfig.parseBridgePort('abc'), kDefaultAiTestBridgePort);
    });

    test('parses text scale factor overrides cleanly', () {
      expect(
        TestModeConfig.parseTextScaleFactor('1.3'),
        closeTo(1.3, 1e-6),
      );
      expect(
        TestModeConfig.parseTextScaleFactor(' 1.0 '),
        closeTo(1.0, 1e-6),
      );
      expect(TestModeConfig.parseTextScaleFactor(''), isNull);
      expect(TestModeConfig.parseTextScaleFactor('0'), isNull);
      expect(TestModeConfig.parseTextScaleFactor('-1.2'), isNull);
      expect(TestModeConfig.parseTextScaleFactor('5.0'), isNull);
      expect(TestModeConfig.parseTextScaleFactor('NaN'), isNull);
      expect(TestModeConfig.parseTextScaleFactor('abc'), isNull);
    });

    test('normalizes blank dataDir to null and parses bridgePort and textScaleFactor', () {
      final config = TestModeConfig.fromRaw(
        enabled: true,
        rawDataDir: '   ',
        rawTargetPlatform: 'windows',
        rawThemeMode: 'dark',
        rawTextScaleFactor: '1.3',
        rawBridgePort: '19400',
      );
      expect(config.enabled, isTrue);
      expect(config.dataDir, isNull);
      expect(config.targetPlatformOverride, TargetPlatform.windows);
      expect(config.themeModeOverride, ThemeMode.dark);
      expect(config.textScaleFactorOverride, closeTo(1.3, 1e-6));
      expect(config.bridgePort, 19400);
    });

    test('copyWith preserves unspecified fields and overrides provided ones', () {
      const base = TestModeConfig(
        enabled: true,
        dataDir: '/tmp/base',
        targetPlatformOverride: TargetPlatform.windows,
        themeModeOverride: ThemeMode.dark,
        textScaleFactorOverride: 1.3,
        bridgePort: 19401,
      );
      final updated = base.copyWith(dataDir: '/tmp/resolved', bridgePort: 0);
      expect(updated.enabled, isTrue);
      expect(updated.dataDir, '/tmp/resolved');
      expect(updated.targetPlatformOverride, TargetPlatform.windows);
      expect(updated.themeModeOverride, ThemeMode.dark);
      expect(updated.textScaleFactorOverride, closeTo(1.3, 1e-6));
      expect(updated.bridgePort, 0);
    });
  });
}
