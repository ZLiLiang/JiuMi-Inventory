import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/testing/ai_test_display_controller.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('AiTestDisplayController', () {
    test('initializes with defaults and notifies on update, setters, and reset', () {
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

      controller.setThemeMode(ThemeMode.light);
      expect(controller.themeMode, ThemeMode.light);
      expect(notifications, 2);

      controller.setTextScaleFactor(1.5);
      expect(controller.textScaleFactor, closeTo(1.5, 1e-6));
      expect(notifications, 3);

      controller.reset();
      expect(controller.themeMode, ThemeMode.system);
      expect(controller.textScaleFactor, 1.0);
      expect(notifications, 4);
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
      expect(
        () => controller.setTextScaleFactor(double.infinity),
        throwsArgumentError,
      );
    });
  });

  group('JiuMiInventoryApp runtime display overrides', () {
    testWidgets(
      'switches ThemeMode and textScaleFactor at runtime via AiTestDisplayController',
      (tester) async {
        final db = AppDatabase.inMemory(deviceId: 'test-device-display');
        addTearDown(() async => db.close());

        final session = AppSession(
          database: db,
          storageMode: StorageMode.windowsInstalled,
          deviceId: 'test-device-display',
          disableAutoUpdateCheck: true,
          disableBackgroundLanSyncHost: true,
        );
        final controller = AiTestDisplayController(
          initialThemeMode: ThemeMode.light,
          initialTextScaleFactor: 1.0,
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          JiuMiInventoryApp(
            targetPlatformOverride: TargetPlatform.windows,
            displayController: controller,
            sessionFuture: Future<AppSession>.value(session),
          ),
        );
        await tester.pumpAndSettle();

        BuildContext screenContext() => tester.element(find.text('仓库 A'));

        expect(Theme.of(screenContext()).brightness, Brightness.light);
        expect(
          MediaQuery.textScalerOf(screenContext()).scale(10.0),
          closeTo(10.0, 1e-6),
        );

        controller.setThemeMode(ThemeMode.dark);
        controller.setTextScaleFactor(1.3);
        await tester.pumpAndSettle();

        expect(Theme.of(screenContext()).brightness, Brightness.dark);
        expect(
          MediaQuery.textScalerOf(screenContext()).scale(10.0),
          closeTo(13.0, 1e-6),
        );

        controller.reset();
        await tester.pumpAndSettle();

        expect(Theme.of(screenContext()).brightness, Brightness.light);
        expect(
          MediaQuery.textScalerOf(screenContext()).scale(10.0),
          closeTo(10.0, 1e-6),
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'preserves default release-mode appearance when displayController is null',
      (tester) async {
        final db = AppDatabase.inMemory(deviceId: 'test-device-default');
        addTearDown(() async => db.close());

        final session = AppSession(
          database: db,
          storageMode: StorageMode.windowsInstalled,
          deviceId: 'test-device-default',
          disableAutoUpdateCheck: true,
          disableBackgroundLanSyncHost: true,
        );

        await tester.pumpWidget(
          JiuMiInventoryApp(
            targetPlatformOverride: TargetPlatform.windows,
            sessionFuture: Future<AppSession>.value(session),
          ),
        );
        await tester.pumpAndSettle();

        final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
        expect(materialApp.themeMode, ThemeMode.system);
        final ctx = tester.element(find.text('仓库 A'));
        expect(
          MediaQuery.textScalerOf(ctx).scale(10.0),
          closeTo(10.0, 1e-6),
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });
}
