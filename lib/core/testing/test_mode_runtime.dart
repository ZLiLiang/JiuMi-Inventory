import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/platform/storage_environment.dart';
import 'package:jiumi_inventory/core/testing/isolated_test_bootstrap.dart';
import 'package:jiumi_inventory/core/testing/test_error_collector.dart';
import 'package:jiumi_inventory/core/testing/test_mode_config.dart';
import 'package:jiumi_inventory/core/testing/test_mode_platform_io.dart';
import 'package:jiumi_inventory/core/testing/test_qr_payload_injector.dart';
import 'package:path/path.dart' as p;

/// Holds Test Mode runtime state (error collector, isolated temp directory,
/// real-file-backed [TestModePlatformIO], and [TestQrPayloadInjector])
/// only when activated via compile-time [kAiTestModeEnabled].
class TestModeRuntime {
  TestModeRuntime({TestErrorCollector? errorCollector})
      : errorCollector = errorCollector ?? TestErrorCollector();

  static final TestModeRuntime instance = TestModeRuntime();

  final TestErrorCollector errorCollector;
  final TestQrPayloadInjector qrPayloadInjector = TestQrPayloadInjector();
  bool _active = false;
  Directory? _ownedTempDir;
  String? _activeDataDir;
  TestModePlatformIO? _platformIO;

  bool get isActive => _active;
  String? get activeDataDir => _activeDataDir;
  TestModePlatformIO? get platformIO => _platformIO;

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
    final testPlatformIO = TestModePlatformIO(
      defaultOutputDir: p.join(resolvedRootDir, 'test_io'),
    );
    _platformIO = testPlatformIO;

    final targetOs = config.targetPlatformOverride != null
        ? targetOsForPlatform(config.targetPlatformOverride!)
        : (fallbackTargetOs ?? targetOsForPlatform(defaultTargetPlatform));

    return bootstrapIsolatedTestSession(
      rootDir: resolvedRootDir,
      targetOs: targetOs,
      platformIO: testPlatformIO,
      disableAutoUpdateCheck: true,
      lanSyncQrScannerOverride: qrPayloadInjector.scanQr,
    );
  }

  Future<void> dispose() async {
    errorCollector.detach();
    qrPayloadInjector.clear();
    _platformIO = null;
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
