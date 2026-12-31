import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../integration_test/support/e2e_harness.dart';

void main() {
  group('resolveMobileE2eTargetPlatform', () {
    test('defaults to iOS when running on an iOS host without override', () {
      expect(
        resolveMobileE2eTargetPlatform(
          platformOverride: '',
          isIosHost: true,
        ),
        TargetPlatform.iOS,
      );
    });

    test(
      'defaults to Android when running on a non-iOS host without override',
      () {
        expect(
          resolveMobileE2eTargetPlatform(
            platformOverride: '',
            isIosHost: false,
          ),
          TargetPlatform.android,
        );
      },
    );

    test('respects explicit ios and android overrides regardless of host', () {
      expect(
        resolveMobileE2eTargetPlatform(
          platformOverride: ' iOS ',
          isIosHost: false,
        ),
        TargetPlatform.iOS,
      );
      expect(
        resolveMobileE2eTargetPlatform(
          platformOverride: 'ANDROID',
          isIosHost: true,
        ),
        TargetPlatform.android,
      );
    });

    test('maps iOS target platform to canonical ios artifact tag', () {
      expect(platformTagForTarget(TargetPlatform.iOS), 'ios');
      expect(platformTagForTarget(TargetPlatform.android), 'android');
      expect(platformTagForTarget(TargetPlatform.windows), 'windows');
    });
  });
}
