import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/migration_guard.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/core/platform/storage_environment.dart';
import 'package:jiumi_inventory/core/testing/test_mode_config.dart';
import 'package:jiumi_inventory/core/testing/test_mode_runtime.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:material_ui/material_ui.dart';

Future<AppSession> _bootstrapSession() async {
  const clock = SystemClock();
  const platformIO = DartPlatformIO();
  final bootstrap = StorageBootstrap(
    environment: const DefaultStorageEnvironment(),
    platformIO: platformIO,
    clock: clock,
  );
  final result = await bootstrap.initialize();
  final migrationGuard = MigrationGuard(
    layout: result.layout,
    platformIO: platformIO,
    clock: clock,
    targetSchemaVersion: AppDatabase.currentSchemaVersion,
    appVersion: AppBuildInfo.currentSemver,
  );
  final database = await migrationGuard.openProtectedDatabase(
    openDatabase: (file) async => AppDatabase.forFile(
      file,
      deviceId: result.deviceId,
      clock: clock,
    ),
  );
  return AppSession(
    database: database,
    storageMode: result.layout.mode,
    deviceId: result.deviceId,
    storageLayout: result.layout,
    syncPeersJsonPath: result.layout.syncPeersJsonPath,
    exportPrefsJsonPath: result.layout.exportPrefsJsonPath,
    exportCacheDir: result.layout.exportCacheDir,
    platformIO: platformIO,
    appBuildInfo: AppBuildInfo.current,
  );
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (kAiTestModeEnabled) {
    final config = TestModeConfig.current;
    final runtime = TestModeRuntime.instance;
    if (config.themeModeOverride != null ||
        config.textScaleFactorOverride != null) {
      runtime.displayController.update(
        themeMode: config.themeModeOverride,
        textScaleFactor: config.textScaleFactorOverride,
      );
    }
    runApp(
      JiuMiInventoryApp(
        targetPlatformOverride: config.targetPlatformOverride,
        themeMode: config.themeModeOverride ?? ThemeMode.system,
        screenshotBoundaryKey: runtime.screenshotBoundaryKey,
        displayController: runtime.displayController,
        navigatorKey: runtime.navigatorKey,
        onActiveDatabaseChanged: runtime.setActiveDatabase,
        sessionFuture: runtime.activateAndBootstrap(
          config: config,
          startBridge: true,
        ),
      ),
    );
    return;
  }
  runApp(JiuMiInventoryApp(sessionFuture: _bootstrapSession()));
}
