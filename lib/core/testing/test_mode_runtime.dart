import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/platform/storage_environment.dart';
import 'package:jiumi_inventory/core/testing/ai_test_bridge_server.dart';
import 'package:jiumi_inventory/core/testing/ai_test_display_controller.dart';
import 'package:jiumi_inventory/core/testing/isolated_test_bootstrap.dart';
import 'package:jiumi_inventory/core/testing/test_error_collector.dart';
import 'package:jiumi_inventory/core/testing/test_mode_config.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:material_ui/material_ui.dart';

/// Holds Test Mode runtime state (error collector, isolated temp directory,
/// display override controller, and optional loopback AI Test Bridge) only
/// when activated via compile-time [kAiTestModeEnabled].
class TestModeRuntime {
  TestModeRuntime({
    TestErrorCollector? errorCollector,
    AiTestDisplayController? displayController,
  })  : errorCollector = errorCollector ?? TestErrorCollector(),
        displayController = displayController ?? AiTestDisplayController();

  static final TestModeRuntime instance = TestModeRuntime();

  final TestErrorCollector errorCollector;
  final AiTestDisplayController displayController;
  final GlobalKey screenshotBoundaryKey = GlobalKey();
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  bool _active = false;
  Directory? _ownedTempDir;
  String? _activeDataDir;
  AppDatabase? _activeDatabase;
  AiTestBridgeServer? _bridgeServer;

  bool get isActive => _active;
  String? get activeDataDir => _activeDataDir;
  AppDatabase? get activeDatabase => _activeDatabase;
  AiTestBridgeServer? get bridgeServer => _bridgeServer;

  void setActiveDatabase(AppDatabase database) {
    _activeDatabase = database;
  }

  Future<AppSession> activateAndBootstrap({
    required TestModeConfig config,
    TargetOs? fallbackTargetOs,
    bool forwardErrorsToPreviousHandlers = true,
    bool startBridge = false,
  }) async {
    if (!config.enabled) {
      throw StateError(
        'TestModeRuntime cannot be activated when TestModeConfig.enabled is false.',
      );
    }
    errorCollector.attach(
      forwardToPreviousHandlers: forwardErrorsToPreviousHandlers,
    );
    displayController.update(
      themeMode: config.themeModeOverride ?? ThemeMode.system,
      textScaleFactor: config.textScaleFactorOverride ?? 1.0,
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

    final session = await bootstrapIsolatedTestSession(
      rootDir: resolvedRootDir,
      targetOs: targetOs,
      disableAutoUpdateCheck: true,
    );
    _activeDatabase = session.database;

    if (startBridge) {
      await startBridgeServer(
        config: TestModeConfig(
          enabled: config.enabled,
          dataDir: resolvedRootDir,
          targetPlatformOverride: config.targetPlatformOverride,
          themeModeOverride: config.themeModeOverride,
          textScaleFactorOverride: config.textScaleFactorOverride,
          bridgePort: config.bridgePort,
        ),
      );
    }

    return session;
  }

  Future<AiTestBridgeServer> startBridgeServer({
    required TestModeConfig config,
  }) async {
    if (!config.enabled) {
      throw StateError(
        'AiTestBridgeServer cannot start when TestModeConfig.enabled is false.',
      );
    }
    final existing = _bridgeServer;
    if (existing != null && existing.isRunning) {
      return existing;
    }
    final server = AiTestBridgeServer(
      config: config,
      errorCollector: errorCollector,
      displayController: displayController,
      screenshotBoundaryKey: screenshotBoundaryKey,
      navigatorKey: navigatorKey,
      databaseProvider: () => _activeDatabase,
    );
    await server.start();
    _bridgeServer = server;
    return server;
  }

  Future<void> dispose() async {
    final server = _bridgeServer;
    _bridgeServer = null;
    if (server != null) {
      await server.stop();
    }
    errorCollector.detach();
    displayController.reset();
    _active = false;
    _activeDatabase = null;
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
