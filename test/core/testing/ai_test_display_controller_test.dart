import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/testing/ai_test_display_controller.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('AiTestDisplayController', () {
    test('initializes with defaults and notifies on update and reset', () {
      final controller = AiTestDisplayController();
      addTearDown(controller.dispose);

      expect(controller.themeMode, ThemeMode.system);
      expect(controller.textScaleFactor, 1.0);

      var notifications = 0;
      controller.addListener(() => notifications++);

      controller.update(themeMode: ThemeMode.dark, textScaleFactor: 1.3);
      expect(controller.themeMode, ThemeMode.dark);
      expect(controller.textScaleFactor, 1.3);
      expect(notifications, 1);

      // No-op update does not notify redundantly.
      controller.update(themeMode: ThemeMode.dark, textScaleFactor: 1.3);
      expect(notifications, 1);

      controller.reset();
      expect(controller.themeMode, ThemeMode.system);
      expect(controller.textScaleFactor, 1.0);
      expect(notifications, 2);
    });

    test('rejects out-of-range textScaleFactor values', () {
      final controller = AiTestDisplayController();
      addTearDown(controller.dispose);

      expect(
        () => controller.update(textScaleFactor: 0.0),
        throwsArgumentError,
      );
      expect(
        () => controller.update(textScaleFactor: -1.0),
        throwsArgumentError,
      );
      expect(
        () => controller.update(textScaleFactor: 5.0),
        throwsArgumentError,
      );
      expect(
        () => controller.update(textScaleFactor: double.nan),
        throwsArgumentError,
      );
    });
  });
}
