import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/core/platform/storage_environment.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';

Future<AppSession> _bootstrapSession() async {
  const clock = SystemClock();
  final bootstrap = StorageBootstrap(
    environment: const DefaultStorageEnvironment(),
    platformIO: const DartPlatformIO(),
    clock: clock,
  );
  final result = await bootstrap.initialize();
  final database = AppDatabase.forFile(
    File(result.layout.databasePath),
    deviceId: result.deviceId,
    clock: clock,
  );
  // Ensure schema creation and default warehouse seeding complete on startup.
  await database.listWarehouses();
  return AppSession(
    database: database,
    storageMode: result.layout.mode,
    deviceId: result.deviceId,
    storageLayout: result.layout,
    syncPeersJsonPath: result.layout.syncPeersJsonPath,
    exportPrefsJsonPath: result.layout.exportPrefsJsonPath,
    exportCacheDir: result.layout.exportCacheDir,
  );
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(JiuMiInventoryApp(sessionFuture: _bootstrapSession()));
}
