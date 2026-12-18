import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/bootstrap/migration_guard.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/services/backup/backup_archive_codec.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../../support/fake_clock.dart';
import '../../support/fake_platform_io.dart';
import '../../support/test_database.dart';

/// Helper that creates a real file-backed v1 database with one style/SKU and
/// closes it cleanly so `MigrationGuard` can inspect it from cold start.
Future<void> _seedFileDatabase(
  File dbFile, {
  required FakeClock clock,
  String itemCode = 'K100',
  int? overrideUserVersion,
}) async {
  final db = AppDatabase.forFile(dbFile, deviceId: kTestDeviceId, clock: clock);
  final service = InventoryService(
    db: db,
    deviceId: kTestDeviceId,
    clock: clock,
  );
  final warehouses = await service.listWarehouses();
  await service.registerStock(
    warehouseId: warehouses.first.id,
    itemCode: itemCode,
    color: '黑色',
    size: 'M',
    quantity: 12,
    note: '迁移前数据',
  );
  await db.close();

  if (overrideUserVersion != null) {
    final raw = sqlite.sqlite3.open(dbFile.path);
    try {
      raw.execute('PRAGMA user_version = $overrideUserVersion;');
    } finally {
      raw.close();
    }
  }
}

int _readUserVersion(String dbPath) {
  final raw = sqlite.sqlite3.open(dbPath, mode: sqlite.OpenMode.readOnly);
  try {
    return raw.select('PRAGMA user_version;').single.values.single as int;
  } finally {
    raw.close();
  }
}

class _FailingEnsureDirPlatformIO extends DartPlatformIO {
  @override
  Future<void> ensureDirectory(String path) async {
    throw FileSystemException('Permission denied', path);
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory tempRoot;
  late StorageLayout layout;
  late FakeClock clock;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('jiumi_mguard_test_');
    layout = StorageLayout.fromRoot(
      mode: StorageMode.windowsInstalled,
      rootDir: tempRoot.path,
    );
    await Directory(layout.dataDir).create(recursive: true);
    await Directory(layout.autoBackupsDir).create(recursive: true);
    await Directory(layout.preRestoreBackupsDir).create(recursive: true);
    await Directory(layout.preMigrationBackupsDir).create(recursive: true);
    clock = FakeClock(DateTime.utc(2026, 6, 1, 2, 0, 0));
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test(
    'fresh database bypasses pre-migration snapshot and opens normally',
    () async {
      final guard = MigrationGuard(
        layout: layout,
        platformIO: const DartPlatformIO(),
        clock: clock,
        targetSchemaVersion: AppDatabase.currentSchemaVersion,
      );

      final db = await guard.openProtectedDatabase(
        openDatabase: (file) async => AppDatabase.forFile(
          file,
          deviceId: kTestDeviceId,
          clock: clock,
        ),
      );
      addTearDown(db.close);

      final preMigrationFiles =
          Directory(layout.preMigrationBackupsDir).listSync();
      expect(preMigrationFiles, isEmpty);
      expect(await db.listWarehouses(), hasLength(2));
    },
  );

  test(
    'same schema version bypasses pre-migration snapshot and opens normally',
    () async {
      final dbFile = File(layout.databasePath);
      await _seedFileDatabase(dbFile, clock: clock);

      final guard = MigrationGuard(
        layout: layout,
        platformIO: const DartPlatformIO(),
        clock: clock,
        targetSchemaVersion: AppDatabase.currentSchemaVersion,
      );

      final db = await guard.openProtectedDatabase(
        openDatabase: (file) async => AppDatabase.forFile(
          file,
          deviceId: kTestDeviceId,
          clock: clock,
        ),
      );
      addTearDown(db.close);

      expect(Directory(layout.preMigrationBackupsDir).listSync(), isEmpty);
    },
  );

  test(
    'upgrade creates valid .jmbak in backups/pre-migration/, keeps latest 3, isolates auto/pre-restore, and passes integrity_check',
    () async {
      final dbFile = File(layout.databasePath);
      await _seedFileDatabase(dbFile, clock: clock);

      // Seed sentinel files in auto/ and pre-restore/ to verify isolation.
      final autoSentinel = File(
        p.join(layout.autoBackupsDir, 'auto_20260530_100000.jmbak'),
      )..writeAsStringSync('auto-sentinel');
      final preRestoreSentinel = File(
        p.join(layout.preRestoreBackupsDir, 'pre_restore_20260530_100000.jmbak'),
      )..writeAsStringSync('pre-restore-sentinel');

      // Seed 3 older pre-migration snapshots so the 4th triggers rolling prune to 3.
      for (var i = 1; i <= 3; i++) {
        final f = File(
          p.join(
            layout.preMigrationBackupsDir,
            'pre_migration_2026050${i}_100000.jmbak',
          ),
        );
        f.writeAsStringSync('old-$i');
      }

      const currentVersion = AppDatabase.currentSchemaVersion;
      const nextVersion = currentVersion + 1;
      final guard = MigrationGuard(
        layout: layout,
        platformIO: const DartPlatformIO(),
        clock: clock,
        targetSchemaVersion: nextVersion,
      );

      final db = await guard.openProtectedDatabase(
        openDatabase: (file) async => AppDatabase.forFile(
          file,
          deviceId: kTestDeviceId,
          clock: clock,
        ),
        initializeDatabase: (opened) async {
          await opened.customStatement('PRAGMA user_version = $nextVersion;');
          await opened.listWarehouses();
        },
      );
      addTearDown(db.close);

      final preMigrationFiles = Directory(layout.preMigrationBackupsDir)
          .listSync()
          .whereType<File>()
          .map((f) => p.basename(f.path))
          .toList()
        ..sort();

      expect(preMigrationFiles, hasLength(3));
      expect(
        preMigrationFiles.contains('pre_migration_20260501_100000.jmbak'),
        isFalse,
      );
      final newestName = preMigrationFiles.last;
      expect(newestName, startsWith('pre_migration_'));
      expect(newestName, endsWith('.jmbak'));

      // Verify the newly created snapshot is a valid .jmbak archive with currentVersion.
      final manifest = validateBackupArchiveSync(
        archivePath: p.join(layout.preMigrationBackupsDir, newestName),
        appSchemaVersion: currentVersion,
      );
      expect(manifest.schemaVersion, currentVersion);
      expect(manifest.styleCount, 1);
      expect(manifest.skuCount, 1);

      // Verify auto/ and pre-restore/ were untouched.
      expect(autoSentinel.existsSync(), isTrue);
      expect(preRestoreSentinel.existsSync(), isTrue);
    },
  );

  test(
    'snapshot creation failure aborts migration before opening drift',
    () async {
      final dbFile = File(layout.databasePath);
      await _seedFileDatabase(dbFile, clock: clock);

      var openerCalled = false;
      final guard = MigrationGuard(
        layout: layout,
        platformIO: _FailingEnsureDirPlatformIO(),
        clock: clock,
        targetSchemaVersion: AppDatabase.currentSchemaVersion + 1,
      );

      MigrationBlockedException? caught;
      try {
        await guard.openProtectedDatabase(
          openDatabase: (file) async {
            openerCalled = true;
            return AppDatabase.forFile(
              file,
              deviceId: kTestDeviceId,
              clock: clock,
            );
          },
        );
      } on MigrationBlockedException catch (e) {
        caught = e;
      }

      expect(openerCalled, isFalse);
      expect(caught, isNotNull);
      expect(caught!.reason, MigrationBlockReason.preMigrationSnapshotFailed);
      expect(_readUserVersion(dbFile.path), AppDatabase.currentSchemaVersion);
    },
  );

  test(
    'migration exception closes DB handle, restores original database, and throws MigrationBlockedException with snapshot path',
    () async {
      final dbFile = File(layout.databasePath);
      await _seedFileDatabase(dbFile, clock: clock, itemCode: 'KEEP-ME');

      const currentVersion = AppDatabase.currentSchemaVersion;
      const nextVersion = currentVersion + 1;
      final guard = MigrationGuard(
        layout: layout,
        platformIO: const DartPlatformIO(),
        clock: clock,
        targetSchemaVersion: nextVersion,
      );

      MigrationBlockedException? caught;
      try {
        await guard.openProtectedDatabase(
          openDatabase: (file) async => AppDatabase.forFile(
            file,
            deviceId: kTestDeviceId,
            clock: clock,
          ),
          initializeDatabase: (opened) async {
            // Mutate DB as if a partial migration changed schema/version, then throw.
            await opened.customStatement('PRAGMA user_version = $nextVersion;');
            await opened.customStatement(
              "UPDATE styles SET note = 'corrupted-mid-migration';",
            );
            throw StateError('Simulated SQLite migration failure');
          },
        );
      } on MigrationBlockedException catch (e) {
        caught = e;
      }

      expect(caught, isNotNull);
      expect(caught!.reason, MigrationBlockReason.migrationExecutionFailed);
      expect(caught.databaseSchemaVersion, currentVersion);
      expect(caught.appSchemaVersion, nextVersion);
      expect(caught.databaseRestored, isTrue);
      expect(caught.preMigrationSnapshotPath, isNotNull);
      expect(File(caught.preMigrationSnapshotPath!).existsSync(), isTrue);

      // Verify original DB was restored to currentVersion with original data intact.
      expect(_readUserVersion(dbFile.path), currentVersion);
      final verifyDb = AppDatabase.forFile(
        dbFile,
        deviceId: kTestDeviceId,
        clock: clock,
      );
      addTearDown(verifyDb.close);
      final service = InventoryService(
        db: verifyDb,
        deviceId: kTestDeviceId,
        clock: clock,
      );
      final warehouses = await service.listWarehouses();
      final styles = await service.listWarehouseInventory(
        warehouseId: warehouses.first.id,
      );
      expect(styles, hasLength(1));
      expect(styles.first.style.itemCode, 'KEEP-ME');
      expect(styles.first.style.note, '迁移前数据');
    },
  );

  test(
    'post-migration integrity_check failure closes DB, restores original database, and blocks entry',
    () async {
      final dbFile = File(layout.databasePath);
      await _seedFileDatabase(dbFile, clock: clock, itemCode: 'INTEGRITY-OK');

      const currentVersion = AppDatabase.currentSchemaVersion;
      const nextVersion = currentVersion + 1;
      final guard = MigrationGuard(
        layout: layout,
        platformIO: const DartPlatformIO(),
        clock: clock,
        targetSchemaVersion: nextVersion,
        verifyIntegrity: (_) async => false,
      );

      MigrationBlockedException? caught;
      try {
        await guard.openProtectedDatabase(
          openDatabase: (file) async => AppDatabase.forFile(
            file,
            deviceId: kTestDeviceId,
            clock: clock,
          ),
          initializeDatabase: (opened) async {
            await opened.customStatement('PRAGMA user_version = $nextVersion;');
            await opened.listWarehouses();
          },
        );
      } on MigrationBlockedException catch (e) {
        caught = e;
      }

      expect(caught, isNotNull);
      expect(caught!.reason, MigrationBlockReason.integrityCheckFailed);
      expect(caught.databaseRestored, isTrue);
      expect(caught.preMigrationSnapshotPath, isNotNull);
      expect(File(caught.preMigrationSnapshotPath!).existsSync(), isTrue);

      // Restored back to currentVersion cleanly.
      expect(_readUserVersion(dbFile.path), currentVersion);
    },
  );

  test(
    'downgrade blocks without modifying database bytes or user_version',
    () async {
      final dbFile = File(layout.databasePath);
      await _seedFileDatabase(dbFile, clock: clock, overrideUserVersion: 5);
      final originalBytes = dbFile.readAsBytesSync();

      var openerCalled = false;
      final guard = MigrationGuard(
        layout: layout,
        platformIO: const DartPlatformIO(),
        clock: clock,
        targetSchemaVersion: AppDatabase.currentSchemaVersion,
      );

      MigrationBlockedException? caught;
      try {
        await guard.openProtectedDatabase(
          openDatabase: (file) async {
            openerCalled = true;
            return AppDatabase.forFile(
              file,
              deviceId: kTestDeviceId,
              clock: clock,
            );
          },
        );
      } on MigrationBlockedException catch (e) {
        caught = e;
      }

      expect(openerCalled, isFalse);
      expect(caught, isNotNull);
      expect(caught!.reason, MigrationBlockReason.downgradeUnsupported);
      expect(caught.databaseSchemaVersion, 5);
      expect(caught.appSchemaVersion, AppDatabase.currentSchemaVersion);
      expect(caught.preMigrationSnapshotPath, isNull);

      // Byte-for-byte identical and user_version untouched.
      expect(dbFile.readAsBytesSync(), orderedEquals(originalBytes));
      expect(_readUserVersion(dbFile.path), 5);
      expect(Directory(layout.preMigrationBackupsDir).listSync(), isEmpty);
    },
  );

  test(
    'exportPreMigrationSnapshot delivers via saveFileWithDialog on Windows and shareFile on Android',
    () async {
      final snapshotFile = File(
        p.join(
          layout.preMigrationBackupsDir,
          'pre_migration_20260601_100000.jmbak',
        ),
      )..writeAsBytesSync([1, 2, 3, 4]);

      final fakeIo = FakePlatformIO(
        onSaveFileWithDialog: (suggested, bytes, initialDir) async {
          final dest = p.join(tempRoot.path, 'exported_$suggested');
          await File(dest).writeAsBytes(bytes, flush: true);
          return dest;
        },
      );
      final winPath = await MigrationGuard.exportPreMigrationSnapshot(
        snapshotPath: snapshotFile.path,
        platformIO: fakeIo,
        isAndroid: false,
        dialogTitle: '导出迁移前快照',
        shareSubject: '迁移前快照',
      );
      expect(winPath, isNotNull);
      expect(File(winPath!).existsSync(), isTrue);
      expect(fakeIo.saveDialogCalls, hasLength(1));
      expect(
        fakeIo.saveDialogCalls.single.suggestedFileName,
        'pre_migration_20260601_100000.jmbak',
      );

      final androidPath = await MigrationGuard.exportPreMigrationSnapshot(
        snapshotPath: snapshotFile.path,
        platformIO: fakeIo,
        isAndroid: true,
        dialogTitle: '导出迁移前快照',
        shareSubject: '迁移前快照',
      );
      expect(androidPath, snapshotFile.path);
      expect(fakeIo.shareFileCalls.map((c) => c.path), [snapshotFile.path]);
    },
  );
}
