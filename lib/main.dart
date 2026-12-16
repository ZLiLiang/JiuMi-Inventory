import 'package:flutter/widgets.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/migration_guard.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/core/platform/storage_environment.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';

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
  runApp(JiuMiInventoryApp(sessionFuture: _bootstrapSession()));
}
