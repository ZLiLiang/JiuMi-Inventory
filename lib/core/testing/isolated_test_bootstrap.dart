import 'dart:io';

import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/migration_guard.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/core/platform/storage_environment.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/services/backup/backup_restore_service.dart';
import 'package:jiumi_inventory/services/export/export_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:jiumi_inventory/services/update/update_platform_installer.dart';
import 'package:material_ui/material_ui.dart';

/// [StorageEnvironment] pointing to an isolated on-disk root directory so Test
/// Mode and E2E journeys exercise the real [StorageBootstrap] and
/// [MigrationGuard] pipeline without touching user production data.
class IsolatedStorageEnvironment implements StorageEnvironment {
  const IsolatedStorageEnvironment({
    required this.targetOs,
    required this.rootDir,
  });

  @override
  final TargetOs targetOs;

  final String rootDir;

  @override
  String? get executableDirPath => null;

  @override
  String? get localAppDataPath =>
      targetOs == TargetOs.windows ? rootDir : null;

  @override
  Future<String> resolveAndroidAppFilesDir() async => rootDir;

  @override
  Future<String> resolveIosAppFilesDir() async => rootDir;
}

/// Resolves the canonical [TargetOs] for a Flutter [TargetPlatform].
TargetOs targetOsForPlatform(TargetPlatform platform) {
  switch (platform) {
    case TargetPlatform.windows:
      return TargetOs.windows;
    case TargetPlatform.android:
      return TargetOs.android;
    case TargetPlatform.iOS:
      return TargetOs.ios;
    case TargetPlatform.linux:
    case TargetPlatform.macOS:
    case TargetPlatform.fuchsia:
      return TargetOs.windows;
  }
}

/// Bootstraps a real on-disk SQLite [AppSession] inside [rootDir] through
/// [StorageBootstrap], [MigrationGuard], and [AppDatabase.forFile].
///
/// In-memory databases are intentionally NOT used here so E2E journeys verify
/// genuine file writes, WAL persistence, migration guard checks, and restart
/// durability.
Future<AppSession> bootstrapIsolatedTestSession({
  required String rootDir,
  required TargetOs targetOs,
  PlatformIO platformIO = const DartPlatformIO(),
  Clock clock = const SystemClock(),
  bool disableAutoUpdateCheck = true,
  bool disableBackgroundLanSyncHost = false,
  LanSyncService? lanSyncService,
  ExportService? exportService,
  BackupRestoreService? backupRestoreService,
  UpdateController? updateController,
  UpdatePlatformInstaller? updatePlatformInstaller,
  Future<AppDatabase> Function(File dbFile)? databaseOpener,
  AppBuildInfo appBuildInfo = AppBuildInfo.current,
  Future<String?> Function(BuildContext context)? lanSyncQrScannerOverride,
}) async {
  final rootDirectory = Directory(rootDir);
  if (!await rootDirectory.exists()) {
    await rootDirectory.create(recursive: true);
  }

  final bootstrap = StorageBootstrap(
    environment: IsolatedStorageEnvironment(
      targetOs: targetOs,
      rootDir: rootDir,
    ),
    platformIO: platformIO,
    clock: clock,
  );
  final result = await bootstrap.initialize();
  final migrationGuard = MigrationGuard(
    layout: result.layout,
    platformIO: platformIO,
    clock: clock,
    targetSchemaVersion: AppDatabase.currentSchemaVersion,
    appVersion: appBuildInfo.semver,
  );
  final openDb = databaseOpener ??
      (file) async => AppDatabase.forFile(
            file,
            deviceId: result.deviceId,
            clock: clock,
          );
  final database = await migrationGuard.openProtectedDatabase(
    openDatabase: openDb,
  );

  return AppSession(
    database: database,
    storageMode: result.layout.mode,
    deviceId: result.deviceId,
    clock: clock,
    storageLayout: result.layout,
    syncPeersJsonPath: result.layout.syncPeersJsonPath,
    exportPrefsJsonPath: result.layout.exportPrefsJsonPath,
    exportCacheDir: result.layout.exportCacheDir,
    platformIO: platformIO,
    lanSyncService: lanSyncService,
    exportService: exportService,
    backupRestoreService: backupRestoreService,
    updateController: updateController,
    updatePlatformInstaller: updatePlatformInstaller,
    databaseOpener: databaseOpener,
    appBuildInfo: appBuildInfo,
    disableAutoUpdateCheck: disableAutoUpdateCheck,
    disableBackgroundLanSyncHost: disableBackgroundLanSyncHost,
    lanSyncQrScannerOverride: lanSyncQrScannerOverride,
  );
}
