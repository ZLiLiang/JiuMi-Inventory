import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/platform/storage_environment.dart';
import 'package:jiumi_inventory/core/testing/test_mode_config.dart';
import 'package:jiumi_inventory/core/testing/test_mode_runtime.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('TestModeRuntime', () {
    test('remains inactive and rejects activation when TestModeConfig.enabled is false', () async {
      final runtime = TestModeRuntime();
      expect(runtime.isActive, isFalse);
      expect(runtime.errorCollector.isAttached, isFalse);

      await expectLater(
        () => runtime.activateAndBootstrap(
          config: const TestModeConfig(enabled: false),
        ),
        throwsA(isA<StateError>()),
      );
      expect(runtime.isActive, isFalse);
      expect(runtime.errorCollector.isAttached, isFalse);

      await runtime.dispose();
      expect(runtime.isActive, isFalse);
    });

    test(
      'attaches error collector and creates isolated on-disk session when activated',
      () async {
        final runtime = TestModeRuntime();
        final tempDir = await Directory.systemTemp.createTemp(
          'jiumi_test_runtime_',
        );
        try {
          final config = TestModeConfig(
            enabled: true,
            dataDir: tempDir.path,
            targetPlatformOverride: TargetPlatform.windows,
            themeModeOverride: ThemeMode.dark,
          );
          final session = await runtime.activateAndBootstrap(
            config: config,
            fallbackTargetOs: TargetOs.windows,
            forwardErrorsToPreviousHandlers: false,
          );
          try {
            expect(runtime.isActive, isTrue);
            expect(runtime.errorCollector.isAttached, isTrue);
            expect(session.disableAutoUpdateCheck, isTrue);
            expect(
              await File(session.storageLayout!.databasePath).exists(),
              isTrue,
            );
          } finally {
            await session.database.close();
          }
        } finally {
          await runtime.dispose();
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        }

        expect(runtime.isActive, isFalse);
        expect(runtime.errorCollector.isAttached, isFalse);
      },
    );
  });
}
