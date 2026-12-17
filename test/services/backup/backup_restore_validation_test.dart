import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/backup/backup_exceptions.dart';
import 'package:jiumi_inventory/domain/backup/backup_models.dart';
import 'package:jiumi_inventory/services/backup/backup_restore_service.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../../support/fake_clock.dart';
import '../../support/fake_platform_io.dart';

/// Test subclass simulating a future app release (`schemaVersion = 2`) to
/// verify forward-only `drift` migration when restoring an older v1 `.jmbak`.
class _UpgradedAppDatabase extends AppDatabase {
  _UpgradedAppDatabase(
    super.executor, {
    required super.deviceId,
    super.clock,
    required this.onUpgraded,
  });

  factory _UpgradedAppDatabase.forFile(
    File file, {
    required String deviceId,
    required FakeClock clock,
    required void Function(int from, int to) onUpgraded,
  }) {
    final executor = NativeDatabase.createInBackground(
      file,
      setup: AppDatabase.configureFileConnection,
    );
    return _UpgradedAppDatabase(
      executor,
      deviceId: deviceId,
      clock: clock,
      onUpgraded: onUpgraded,
    );
  }

  final void Function(int from, int to) onUpgraded;

  @override
  int get schemaVersion => AppDatabase.currentSchemaVersion + 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: super.migration.onCreate,
        onUpgrade: (m, from, to) async {
          onUpgraded(from, to);
        },
        beforeOpen: super.migration.beforeOpen,
      );
}

void main() {
  late Directory tempRoot;
  late StorageLayout layout;
  late FakeClock clock;
  late FakePlatformIO platformIO;
  late AppDatabase db;
  late BackupRestoreService backupService;

  const deviceId = '22222222-2222-4222-8222-222222222222';

  Future<void> writeZip(String path, Map<String, List<int>> entries) async {
    final archive = Archive();
    for (final entry in entries.entries) {
      archive.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
    }
    final bytes = ZipEncoder().encode(archive)!;
    await File(path).writeAsBytes(bytes, flush: true);
  }

  Future<String> createValidBackupArchive(
    String name, {
    String itemCode = 'BAK-100',
    int qty = 10,
  }) async {
    final inv = InventoryService(db: db, deviceId: deviceId, clock: clock);
    await inv.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: itemCode,
      color: '黑色',
      size: 'M',
      quantity: qty,
    );
    final archivePath = p.join(tempRoot.path, name);
    await backupService.createBackupArchiveToPath(archivePath);
    return archivePath;
  }

  Future<String> rewriteManifest(
    String sourceArchivePath,
    String targetName,
    Map<String, Object?> Function(Map<String, dynamic> original) mutate,
  ) async {
    final archive =
        ZipDecoder().decodeBytes(await File(sourceArchivePath).readAsBytes());
    final dbBytes =
        archive.findFile('database.sqlite')!.content as List<int>;
    final manifestMap = jsonDecode(
      utf8.decode(archive.findFile('manifest.json')!.content as List<int>),
    ) as Map<String, dynamic>;
    final updated = mutate(manifestMap);
    final targetPath = p.join(tempRoot.path, targetName);
    await writeZip(targetPath, {
      'database.sqlite': dbBytes,
      'manifest.json': utf8.encode(jsonEncode(updated)),
    });
    return targetPath;
  }

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('jiumi_restore_test_');
    layout = StorageLayout.fromRoot(
      mode: StorageMode.windowsInstalled,
      rootDir: p.join(tempRoot.path, 'app_root'),
    );
    for (final dir in [
      layout.rootDir,
      layout.dataDir,
      layout.exportCacheDir,
      layout.backupCacheDir,
      layout.backupsDir,
      layout.autoBackupsDir,
      layout.preRestoreBackupsDir,
      layout.preMigrationBackupsDir,
    ]) {
      await Directory(dir).create(recursive: true);
    }

    clock = FakeClock(DateTime.utc(2026, 12, 16, 10, 0, 0));
    platformIO = FakePlatformIO();
    db = AppDatabase.forFile(
      File(layout.databasePath),
      deviceId: deviceId,
      clock: clock,
    );
    await db.listWarehouses();

    backupService = BackupRestoreService(
      layout: layout,
      platformIO: platformIO,
      clock: clock,
      getDatabase: () => db,
      openDatabase: (file) async {
        final reopened = AppDatabase.forFile(
          file,
          deviceId: deviceId,
          clock: clock,
        );
        await reopened.listWarehouses();
        return reopened;
      },
      onDatabaseReplaced: (newDb) async {
        db = newDb;
      },
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  group('Five-step pre-restore validation', () {
    test('rejects corrupted ZIP, encrypted backup, wrong app_id, bad sha256, corrupted SQLite, missing trigger, and higher schema_version', () async {
      final goodArchive = await createValidBackupArchive('good.jmbak');

      // 1a. Corrupted / non-ZIP file.
      final badZip = p.join(tempRoot.path, 'not_a_zip.jmbak');
      await File(badZip).writeAsString('definitely not a zip');
      await expectLater(
        backupService.validateBackupForRestore(badZip),
        throwsA(
          isA<BackupException>().having(
            (e) => e.code,
            'code',
            BackupErrorCode.invalidZipArchive,
          ),
        ),
      );

      // 1b. Missing manifest.json.
      final noManifest = p.join(tempRoot.path, 'no_manifest.jmbak');
      await writeZip(noManifest, {'database.sqlite': [1, 2, 3]});
      await expectLater(
        backupService.validateBackupForRestore(noManifest),
        throwsA(
          isA<BackupException>().having(
            (e) => e.code,
            'code',
            BackupErrorCode.missingOrInvalidManifest,
          ),
        ),
      );

      // 1c. encrypted: true.
      final encryptedArchive = await rewriteManifest(
        goodArchive,
        'encrypted.jmbak',
        (m) => {...m, 'encrypted': true},
      );
      await expectLater(
        backupService.validateBackupForRestore(encryptedArchive),
        throwsA(
          isA<BackupException>().having(
            (e) => e.code,
            'code',
            BackupErrorCode.encryptedBackupNotSupported,
          ),
        ),
      );

      // 2. Wrong app_id.
      final wrongAppId = await rewriteManifest(
        goodArchive,
        'wrong_app_id.jmbak',
        (m) => {...m, 'app_id': 'com.other.app'},
      );
      await expectLater(
        backupService.validateBackupForRestore(wrongAppId),
        throwsA(
          isA<BackupException>().having(
            (e) => e.code,
            'code',
            BackupErrorCode.appIdMismatch,
          ),
        ),
      );

      // 3. Tampered database_sha256.
      final tamperedSha = await rewriteManifest(
        goodArchive,
        'tampered_sha.jmbak',
        (m) => {...m, 'database_sha256': '0' * 64},
      );
      await expectLater(
        backupService.validateBackupForRestore(tamperedSha),
        throwsA(
          isA<BackupException>().having(
            (e) => e.code,
            'code',
            BackupErrorCode.checksumMismatch,
          ),
        ),
      );

      // 4a. Corrupted SQLite bytes with matching SHA-256.
      final corruptDbBytes = utf8.encode('not a valid sqlite database payload');
      final corruptDbArchive = p.join(tempRoot.path, 'corrupt_db.jmbak');
      await writeZip(corruptDbArchive, {
        'database.sqlite': corruptDbBytes,
        'manifest.json': utf8.encode(
          BackupManifest(
            appId: BackupConstants.appId,
            formatVersion: 1,
            schemaVersion: 1,
            appVersion: '1.0.0',
            createdAtUtc: clock.nowUtc(),
            encrypted: false,
            databaseSha256: sha256.convert(corruptDbBytes).toString(),
            styleCount: 0,
            skuCount: 0,
            movementCount: 0,
          ).toPrettyJson(),
        ),
      });
      await expectLater(
        backupService.validateBackupForRestore(corruptDbArchive),
        throwsA(
          isA<BackupException>().having(
            (e) => e.code,
            'code',
            BackupErrorCode.corruptedDatabase,
          ),
        ),
      );

      // 4b. Valid SQLite missing append-only trigger.
      final origArchive =
          ZipDecoder().decodeBytes(await File(goodArchive).readAsBytes());
      final strippedDbPath = p.join(tempRoot.path, 'stripped.sqlite');
      await File(strippedDbPath).writeAsBytes(
        origArchive.findFile('database.sqlite')!.content as List<int>,
        flush: true,
      );
      final rawDb = sqlite.sqlite3.open(strippedDbPath);
      try {
        rawDb.execute('DROP TRIGGER trg_stock_movements_no_delete;');
      } finally {
        rawDb.close();
      }
      final strippedBytes = await File(strippedDbPath).readAsBytes();
      final missingTriggerArchive =
          p.join(tempRoot.path, 'missing_trigger.jmbak');
      await writeZip(missingTriggerArchive, {
        'database.sqlite': strippedBytes,
        'manifest.json': utf8.encode(
          BackupManifest(
            appId: BackupConstants.appId,
            formatVersion: 1,
            schemaVersion: 1,
            appVersion: '1.0.0',
            createdAtUtc: clock.nowUtc(),
            encrypted: false,
            databaseSha256: sha256.convert(strippedBytes).toString(),
            styleCount: 1,
            skuCount: 1,
            movementCount: 1,
          ).toPrettyJson(),
        ),
      });
      await expectLater(
        backupService.validateBackupForRestore(missingTriggerArchive),
        throwsA(
          isA<BackupException>().having(
            (e) => e.code,
            'code',
            BackupErrorCode.missingSchemaOrTriggers,
          ),
        ),
      );

      // 5. Higher schema_version rejected with upgrade hint payload.
      final newerSchema = await rewriteManifest(
        goodArchive,
        'newer_schema.jmbak',
        (m) => {...m, 'schema_version': 99},
      );
      await expectLater(
        backupService.validateBackupForRestore(newerSchema),
        throwsA(
          isA<BackupException>()
              .having(
                (e) => e.code,
                'code',
                BackupErrorCode.newerSchemaVersionUnsupported,
              )
              .having((e) => e.backupSchemaVersion, 'backupSchemaVersion', 99)
              .having(
                (e) => e.appSchemaVersion,
                'appSchemaVersion',
                AppDatabase.currentSchemaVersion,
              ),
        ),
      );
    });

    test('accepts older schema_version backup and triggers drift forward migration on reopen', () async {
      final v1Archive = await createValidBackupArchive(
        'v1_backup.jmbak',
        itemCode: 'OLD-V1',
        qty: 7,
      );

      // Switch live app database to a v2 schema database.
      await db.close();
      final upgrades = <(int, int)>[];
      db = _UpgradedAppDatabase.forFile(
        File(layout.databasePath),
        deviceId: deviceId,
        clock: clock,
        onUpgraded: (from, to) => upgrades.add((from, to)),
      );
      await db.listWarehouses();

      final v2BackupService = BackupRestoreService(
        layout: layout,
        platformIO: platformIO,
        clock: clock,
        getDatabase: () => db,
        openDatabase: (file) async {
          final reopened = _UpgradedAppDatabase.forFile(
            file,
            deviceId: deviceId,
            clock: clock,
            onUpgraded: (from, to) => upgrades.add((from, to)),
          );
          await reopened.listWarehouses();
          return reopened;
        },
        onDatabaseReplaced: (newDb) async {
          db = newDb;
        },
      );

      final result = await v2BackupService.restoreFromBackup(v1Archive);
      expect(
        result.restoredManifest.schemaVersion,
        AppDatabase.currentSchemaVersion,
      );
      expect(
        upgrades,
        contains((
          AppDatabase.currentSchemaVersion,
          AppDatabase.currentSchemaVersion + 1,
        )),
      );

      final inv = InventoryService(db: db, deviceId: deviceId, clock: clock);
      final styles = await inv.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );
      expect(styles.single.style.itemCode, 'OLD-V1');
      expect(styles.single.skus.single.onHandQuantity, 7);
    });
  });

  group('Pre-restore safety snapshot, rollback & device identity isolation', () {
    test('skips pre-restore snapshot on empty DB, creates & retains 3 on non-empty DB, and preserves device.json & sync_peers.json', () async {
      // Seed external identity files that MUST NOT be touched by restore.
      const deviceJsonContent = '{"device_id":"$deviceId","created_at":123}\n';
      const syncPeersContent = '{"peers":[{"device_id":"peer-1"}]}\n';
      await File(layout.deviceJsonPath).writeAsString(deviceJsonContent);
      await File(layout.syncPeersJsonPath).writeAsString(syncPeersContent);

      // Build a source backup from a separate temporary database so our live DB stays empty.
      final sourceDbFile = File(p.join(tempRoot.path, 'source.sqlite'));
      final sourceDb = AppDatabase.forFile(
        sourceDbFile,
        deviceId: '99999999-9999-4999-8999-999999999999',
        clock: clock,
      );
      await sourceDb.listWarehouses();
      final sourceInv = InventoryService(
        db: sourceDb,
        deviceId: '99999999-9999-4999-8999-999999999999',
        clock: clock,
      );
      await sourceInv.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: 'FROM-BAK',
        color: '蓝色',
        size: 'XL',
        quantity: 25,
      );
      final sourceBackupService = BackupRestoreService(
        layout: layout,
        platformIO: platformIO,
        clock: clock,
        getDatabase: () => sourceDb,
        openDatabase: (_) async => sourceDb,
        onDatabaseReplaced: (_) async {},
      );
      final sourceArchive = p.join(tempRoot.path, 'from_source.jmbak');
      await sourceBackupService.createBackupArchiveToPath(sourceArchive);
      await sourceDb.close();

      // 1. Restore onto empty DB -> skips pre-restore snapshot.
      final firstRestore = await backupService.restoreFromBackup(sourceArchive);
      expect(firstRestore.preRestoreBackupPath, isNull);
      expect(await Directory(layout.preRestoreBackupsDir).list().length, 0);

      // Verify restored data is live and external identity files are unchanged.
      final invAfterFirst = InventoryService(db: db, deviceId: deviceId, clock: clock);
      final stylesAfterFirst = await invAfterFirst.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );
      expect(stylesAfterFirst.single.style.itemCode, 'FROM-BAK');
      expect(stylesAfterFirst.single.skus.single.onHandQuantity, 25);
      expect(await File(layout.deviceJsonPath).readAsString(), deviceJsonContent);
      expect(await File(layout.syncPeersJsonPath).readAsString(), syncPeersContent);

      // 2. Perform 4 restores onto non-empty DB -> retains newest 3 pre-restore snapshots.
      for (var i = 1; i <= 4; i++) {
        clock.advance(const Duration(minutes: 5));
        final result = await backupService.restoreFromBackup(sourceArchive);
        expect(result.preRestoreBackupPath, isNotNull);
        expect(await File(result.preRestoreBackupPath!).exists(), isTrue);
      }

      final preRestoreFiles = (await Directory(layout.preRestoreBackupsDir)
              .list()
              .where((e) => e is File && e.path.endsWith('.jmbak'))
              .map((e) => p.basename(e.path))
              .toList())
        ..sort();
      expect(preRestoreFiles.length, 3);

      // 3. listLocalSnapshots reads manifest.json summaries cleanly.
      final listed = await backupService.listLocalSnapshots();
      expect(listed.length, 3);
      expect(listed.every((s) => s.kind == BackupSnapshotKind.preRestore), isTrue);
      expect(listed.first.manifest.styleCount, 1);
    });

    test('aborts restore immediately if pre-restore snapshot creation fails', () async {
      final goodArchive = await createValidBackupArchive(
        'abort_source.jmbak',
        itemCode: 'KEEP-ME',
        qty: 4,
      );

      final failingPlatformIO = FakePlatformIO(
        failEnsureDirPaths: {layout.preRestoreBackupsDir: 'Disk full'},
      );
      final failingService = BackupRestoreService(
        layout: layout,
        platformIO: failingPlatformIO,
        clock: clock,
        getDatabase: () => db,
        openDatabase: (file) async => AppDatabase.forFile(
          file,
          deviceId: deviceId,
          clock: clock,
        ),
        onDatabaseReplaced: (newDb) async => db = newDb,
      );

      await expectLater(
        failingService.restoreFromBackup(goodArchive),
        throwsA(
          isA<BackupException>().having(
            (e) => e.code,
            'code',
            BackupErrorCode.preRestoreSnapshotFailed,
          ),
        ),
      );

      // Original database remains open and untouched.
      final inv = InventoryService(db: db, deviceId: deviceId, clock: clock);
      final styles = await inv.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );
      expect(styles.single.style.itemCode, 'KEEP-ME');
    });

    test('automatically rolls back live DB from pre-restore snapshot when reopen/migration fails', () async {
      // Create a valid backup with "BACKUP-ONLY".
      final backupArchive = await createValidBackupArchive(
        'rollback_target.jmbak',
        itemCode: 'BACKUP-ONLY',
        qty: 99,
      );

      // Add a distinct live record "LIVE-ORIGINAL" after the backup.
      final inv = InventoryService(db: db, deviceId: deviceId, clock: clock);
      await inv.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: 'LIVE-ORIGINAL',
        color: '红色',
        size: 'S',
        quantity: 42,
      );

      // Simulate an actual Drift onUpgrade failure on a real opened file-backed
      // AppDatabase so we also verify the failed handle is closed before
      // Windows deletes & replaces database.sqlite during rollback.
      var openAttempt = 0;
      final flakyService = BackupRestoreService(
        layout: layout,
        platformIO: platformIO,
        clock: clock,
        getDatabase: () => db,
        openDatabase: (file) async {
          openAttempt++;
          if (openAttempt == 1) {
            return _UpgradedAppDatabase.forFile(
              file,
              deviceId: deviceId,
              clock: clock,
              onUpgraded: (from, to) {
                throw StateError('Simulated forward migration failure');
              },
            );
          }
          return AppDatabase.forFile(
            file,
            deviceId: deviceId,
            clock: clock,
          );
        },
        onDatabaseReplaced: (newDb) async {
          db = newDb;
        },
      );

      await expectLater(
        flakyService.restoreFromBackup(backupArchive),
        throwsA(
          isA<BackupException>().having(
            (e) => e.code,
            'code',
            BackupErrorCode.restoreFailedRolledBack,
          ),
        ),
      );

      // Live DB must have been rolled back with LIVE-ORIGINAL intact!
      final invAfterRollback =
          InventoryService(db: db, deviceId: deviceId, clock: clock);
      final styles = await invAfterRollback.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );
      final codes = styles.map((s) => s.style.itemCode).toSet();
      expect(codes, contains('LIVE-ORIGINAL'));
    });
  });
}
