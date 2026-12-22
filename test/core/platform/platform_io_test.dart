import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';

void main() {
  group('DartPlatformIO.shouldUseCustomExtensionFilter', () {
    test('uses custom filter on desktop when extensions are provided', () {
      expect(
        DartPlatformIO.shouldUseCustomExtensionFilter(
          allowedExtensions: const ['jmbak'],
          isAndroid: false,
          isIOS: false,
        ),
        isTrue,
      );
    });

    test('bypasses custom filter on Android and iOS so .jmbak files stay selectable', () {
      expect(
        DartPlatformIO.shouldUseCustomExtensionFilter(
          allowedExtensions: const ['jmbak'],
          isAndroid: true,
          isIOS: false,
        ),
        isFalse,
      );
      expect(
        DartPlatformIO.shouldUseCustomExtensionFilter(
          allowedExtensions: const ['jmbak'],
          isAndroid: false,
          isIOS: true,
        ),
        isFalse,
      );
    });

    test('returns false when no extensions are specified', () {
      expect(
        DartPlatformIO.shouldUseCustomExtensionFilter(
          allowedExtensions: const [],
          isAndroid: false,
          isIOS: false,
        ),
        isFalse,
      );
    });
  });
}
