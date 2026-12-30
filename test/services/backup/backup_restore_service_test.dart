import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/backup/backup_models.dart';
import 'package:jiumi_inventory/services/backup/backup_restore_service.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../../support/fake_clock.dart';
import '../../support/fake_platform_io.dart';

void main() {
  late Directory tempRoot;
  late StorageLayout layout;
  late FakeClock clock;
  late FakePlatformIO platformIO;
  late AppDatabase db;
  late InventoryService inventoryService;
  late BackupRestoreService backupService;

  const deviceId = '11111111-1111-4111-8111-111111111111';

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('jiumi_backup_test_');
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

    clock = FakeClock(DateTime.utc(2026, 12, 16, 9, 30, 0));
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

    inventoryService = InventoryService(
      db: db,
      deviceId: deviceId,
      clock: clock,
      onDataMutated: () => backupService.notifyDataMutated(),
    );
  });

  tearDown(() async {
    await db.close();
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  group('Manual .jmbak creation & delivery', () {
    test(
      'creates valid .jmbak ZIP with self-contained VACUUM INTO database.sqlite, exact sha256, and accurate manifest counts',
      () async {
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A100',
          color: '黑色',
          size: 'L',
          quantity: 12,
          note: '十三行',
        );
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A100',
          color: '黑色',
          size: 'XL',
          quantity: 8,
        );
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: 'B200',
          color: '白色',
          size: 'M',
          quantity: 5,
        );
        // Soft-deleted style should not inflate active style_count / sku_count.
        final deleted = await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: 'DEL-1',
          color: '灰色',
          size: 'S',
          quantity: 3,
        );
        await inventoryService.softDeleteStyle(deleted.styleId);

        final targetPath = p.join(tempRoot.path, 'manual_export.jmbak');
        final manifest = await backupService.createBackupArchiveToPath(
          targetPath,
        );

        final file = File(targetPath);
        expect(await file.exists(), isTrue);

        final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
        final entryNames = archive.files.map((f) => f.name).toSet();
        expect(entryNames, {'database.sqlite', 'manifest.json'});
        expect(entryNames.any((n) => n.endsWith('-wal')), isFalse);
        expect(entryNames.any((n) => n.endsWith('-shm')), isFalse);

        final dbEntry = archive.findFile('database.sqlite')!;
        final dbBytes = dbEntry.content as List<int>;
        final actualSha256 = sha256.convert(dbBytes).toString();

        final manifestEntry = archive.findFile('manifest.json')!;
        final manifestMap =
            jsonDecode(utf8.decode(manifestEntry.content as List<int>))
                as Map<String, dynamic>;

        expect(manifestMap['app_id'], BackupConstants.appId);
        expect(manifestMap['format_version'], BackupConstants.formatVersion);
        expect(manifestMap['schema_version'], db.schemaVersion);
        expect(manifestMap['app_version'], BackupConstants.defaultAppVersion);
        expect(manifestMap['encrypted'], isFalse);
        expect(manifestMap['database_sha256'], actualSha256);
        expect(manifestMap['style_count'], 2);
        expect(manifestMap['sku_count'], 3);
        expect(manifestMap['movement_count'], 4);
        expect(manifest.databaseSha256, actualSha256);

        // Verify extracted SQLite is valid and self-contained.
        final extractedDbPath = p.join(tempRoot.path, 'verify.sqlite');
        await File(extractedDbPath).writeAsBytes(dbBytes, flush: true);
        final rawDb = sqlite.sqlite3.open(
          extractedDbPath,
          mode: sqlite.OpenMode.readOnly,
        );
        try {
          final integrity = rawDb.select('PRAGMA integrity_check;');
          expect(integrity.single.values.single, 'ok');
          final movCount = rawDb
              .select('SELECT COUNT(*) AS c FROM stock_movements;')
              .single['c'];
          expect(movCount, 4);
        } finally {
          rawDb.close();
        }
      },
    );

    test(
      'formats manual filename with same-minute collision suffix (_2, _3) and supports Windows Save As / Android share + 24h cache cleanup',
      () async {
        final localNow = DateTime.utc(2026, 12, 16, 14, 5, 22);
        clock.setUtc(localNow);

        expect(
          BackupRestoreService.formatManualFileName(localNow),
          'JiuMi-Inventory_备份_20261216_1405.jmbak',
        );

        // Collision resolution in a directory.
        final first = await backupService.resolveUniqueManualFileName(
          directoryPath: layout.backupCacheDir,
          localTime: localNow,
        );
        expect(first, 'JiuMi-Inventory_备份_20261216_1405.jmbak');

        await File(p.join(layout.backupCacheDir, first)).writeAsString('x');
        final second = await backupService.resolveUniqueManualFileName(
          directoryPath: layout.backupCacheDir,
          localTime: localNow,
        );
        expect(second, 'JiuMi-Inventory_备份_20261216_1405_2.jmbak');

        await File(p.join(layout.backupCacheDir, second)).writeAsString('y');
        final third = await backupService.resolveUniqueManualFileName(
          directoryPath: layout.backupCacheDir,
          localTime: localNow,
        );
        expect(third, 'JiuMi-Inventory_备份_20261216_1405_3.jmbak');

        // Windows Save As delivery.
        final windowsSaveTarget = p.join(
          tempRoot.path,
          'saved',
          'JiuMi-Inventory_备份_20261216_1405.jmbak',
        );
        platformIO.onSaveFileWithDialog = (_, _, _) async => windowsSaveTarget;
        final winResult = await backupService.exportManualBackupWithSaveDialog(
          dialogTitle: '保存备份',
        );
        expect(winResult, isNotNull);
        expect(winResult!.filePath, windowsSaveTarget);
        expect(await File(windowsSaveTarget).exists(), isTrue);

        // Android share delivery writes to backupCacheDir and shares.
        final androidResult = await backupService.exportManualBackupAndroidShare(
          subject: '备份文件',
        );
        expect(await File(androidResult.filePath).exists(), isTrue);
        expect(platformIO.shareFileCalls.length, 1);
        expect(platformIO.shareFileCalls.single.path, androidResult.filePath);

        // Startup cleanup prunes backup cache files older than 24 hours only.
        final staleFile = p.join(layout.backupCacheDir, 'stale.jmbak');
        await File(staleFile).writeAsString('old');
        platformIO.setFileModifiedAtUtc(
          staleFile,
          clock.nowUtc().subtract(const Duration(hours: 25)),
        );
        platformIO.setFileModifiedAtUtc(
          androidResult.filePath,
          clock.nowUtc().subtract(const Duration(hours: 2)),
        );

        final deletedCount = await backupService.cleanupExpiredBackupCache();
        expect(deletedCount, greaterThanOrEqualTo(1));
        expect(await File(staleFile).exists(), isFalse);
        expect(await File(androidResult.filePath).exists(), isTrue);
      },
    );
  });

  group('Daily auto-snapshot & rolling retention', () {
    test(
      'triggers once on first data write per calendar day, skips subsequent same-day writes, retains newest 7 across 8+ days, and never touches other backup folders',
      () async {
        // Place sentinel files in pre-restore, pre-migration, and backups root
        // to prove auto retention never deletes them.
        final sentinelPreRestore =
            File(p.join(layout.preRestoreBackupsDir, 'pre_restore_20261201_080000.jmbak'));
        final sentinelPreMigration =
            File(p.join(layout.preMigrationBackupsDir, 'pre_migration_v1.jmbak'));
        final sentinelManual =
            File(p.join(layout.backupsDir, 'JiuMi-Inventory_备份_20261201_0800.jmbak'));
        await sentinelPreRestore.writeAsString('keep1');
        await sentinelPreMigration.writeAsString('keep2');
        await sentinelManual.writeAsString('keep3');

        // No writes yet -> 0 auto snapshots.
        expect(await Directory(layout.autoBackupsDir).list().length, 0);

        // Day 1: 3 writes -> only 1 auto snapshot.
        clock.setUtc(DateTime.utc(2026, 12, 1, 9, 0, 0));
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'D1',
          color: '黑',
          size: 'M',
          quantity: 5,
        );
        await backupService.waitForPendingAutoBackup();

        final day1Files = await Directory(layout.autoBackupsDir)
            .list()
            .where((e) => e is File && e.path.endsWith('.jmbak'))
            .toList();
        expect(day1Files.length, 1);
        expect(p.basename(day1Files.single.path), startsWith('auto_20261201_'));

        // Subsequent writes on the same calendar day do not trigger another snapshot.
        clock.advance(const Duration(hours: 2));
        await inventoryService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'D1-B',
          color: '白',
          size: 'L',
          quantity: 2,
        );
        await backupService.waitForPendingAutoBackup();
        expect(
          await Directory(layout.autoBackupsDir)
              .list()
              .where((e) => e is File && e.path.endsWith('.jmbak'))
              .length,
          1,
        );

        // Days 2..9 (total 9 distinct calendar days) -> keep only newest 7 (days 3..9).
        for (var day = 2; day <= 9; day++) {
          clock.setUtc(DateTime.utc(2026, 12, day, 10, 0, 0));
          await inventoryService.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'D$day',
            color: '黑',
            size: 'M',
            quantity: day,
          );
          await backupService.waitForPendingAutoBackup();
        }

        final remainingNames = (await Directory(layout.autoBackupsDir)
                .list()
                .where((e) => e is File && e.path.endsWith('.jmbak'))
                .map((e) => p.basename(e.path))
                .toList())
          ..sort();

        expect(remainingNames.length, 7);
        expect(remainingNames.first, startsWith('auto_20261203_'));
        expect(remainingNames.last, startsWith('auto_20261209_'));

        // Sentinel files in other directories must remain untouched.
        expect(await sentinelPreRestore.exists(), isTrue);
        expect(await sentinelPreMigration.exists(), isTrue);
        expect(await sentinelManual.exists(), isTrue);
      },
    );
  });

  group('onRestoreCompleted hook', () {
    test('fires before onDatabaseReplaced on success and does not fire on rollback',
        () async {
      await inventoryService.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: 'HOOK-01',
        color: '黑',
        size: 'M',
        quantity: 3,
      );
      final archivePath = p.join(tempRoot.path, 'hook_backup.jmbak');
      await backupService.createBackupArchiveToPath(archivePath);

      final callOrder = <String>[];
      var shouldFailReopen = false;
      final hookedService = BackupRestoreService(
        layout: layout,
        platformIO: platformIO,
        clock: clock,
        getDatabase: () => db,
        openDatabase: (file) async {
          if (shouldFailReopen) {
            shouldFailReopen = false;
            throw StateError('Simulated reopen failure');
          }
          final reopened = AppDatabase.forFile(
            file,
            deviceId: deviceId,
            clock: clock,
          );
          await reopened.listWarehouses();
          return reopened;
        },
        onRestoreCompleted: () async {
          callOrder.add('onRestoreCompleted');
        },
        onDatabaseReplaced: (newDb) async {
          callOrder.add('onDatabaseReplaced');
          db = newDb;
        },
      );

      // Success path: onRestoreCompleted fires before onDatabaseReplaced.
      await hookedService.restoreFromBackup(archivePath);
      expect(callOrder, ['onRestoreCompleted', 'onDatabaseReplaced']);

      // Rollback path: onRestoreCompleted MUST NOT fire.
      callOrder.clear();
      shouldFailReopen = true;
      await expectLater(
        () => hookedService.restoreFromBackup(archivePath),
        throwsA(isA<Exception>()),
      );
      expect(callOrder, ['onDatabaseReplaced']);
    });
  });
}
