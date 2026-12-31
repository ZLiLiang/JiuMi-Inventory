import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/platform/storage_environment.dart';
import 'package:jiumi_inventory/core/testing/isolated_test_bootstrap.dart';
import 'package:jiumi_inventory/core/testing/test_display_controller.dart';
import 'package:jiumi_inventory/core/testing/test_error_collector.dart';
import 'package:jiumi_inventory/core/testing/test_mode_config.dart';

/// Holds Test Mode runtime state (error collector, display overrides, and
/// isolated temp directory) only when activated via compile-time
/// [kAiTestModeEnabled].
class TestModeRuntime {
  TestModeRuntime({
    TestErrorCollector? errorCollector,
    TestDisplayController? displayController,
  })  : errorCollector = errorCollector ?? TestErrorCollector(),
        displayController = displayController ?? TestDisplayController();

  static final TestModeRuntime instance = TestModeRuntime();

  final TestErrorCollector errorCollector;
  final TestDisplayController displayController;
  bool _active = false;
  Directory? _ownedTempDir;
  String? _activeDataDir;

  bool get isActive => _active;
  String? get activeDataDir => _activeDataDir;

  Future<AppSession> activateAndBootstrap({
    required TestModeConfig config,
    TargetOs? fallbackTargetOs,
    bool forwardErrorsToPreviousHandlers = true,
  }) async {
    if (!config.enabled) {
      throw StateError('TestModeRuntime cannot be activated when TestModeConfig.enabled is false.');
    }
    errorCollector.attach(
      forwardToPreviousHandlers: forwardErrorsToPreviousHandlers,
    );
    displayController.update(
      themeMode: config.themeModeOverride,
      textScaleFactor: config.textScaleFactorOverride,
      clearThemeMode: config.themeModeOverride == null,
      clearTextScaleFactor: config.textScaleFactorOverride == null,
    );
    _active = true;

    final String resolvedRootDir;
    if (config.dataDir != null && config.dataDir!.isNotEmpty) {
      resolvedRootDir = config.dataDir!;
    } else {
      final created = await Directory.systemTemp.createTemp('jiumi_test_mode_');
      _ownedTempDir = created;
      resolvedRootDir = created.path;
    }
    _activeDataDir = resolvedRootDir;

    final targetOs = config.targetPlatformOverride != null
        ? targetOsForPlatform(config.targetPlatformOverride!)
        : (fallbackTargetOs ?? targetOsForPlatform(defaultTargetPlatform));

    return bootstrapIsolatedTestSession(
      rootDir: resolvedRootDir,
      targetOs: targetOs,
      disableAutoUpdateCheck: true,
    );
  }

  Future<void> dispose() async {
    errorCollector.detach();
    displayController.reset();
    _active = false;
    final tempDir = _ownedTempDir;
    _ownedTempDir = null;
    _activeDataDir = null;
    if (tempDir != null && await tempDir.exists()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {
        // Best-effort cleanup of temp directory.
      }
    }
  }
}
