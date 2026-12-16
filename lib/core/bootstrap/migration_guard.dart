import 'dart:io';
import 'dart:isolate';

import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/backup/backup_models.dart';
import 'package:jiumi_inventory/services/backup/backup_archive_codec.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

/// Reason why startup database opening was blocked by [MigrationGuard].
enum MigrationBlockReason {
  /// Local database `PRAGMA user_version` is newer than the current client.
  downgradeUnsupported,

  /// Creating the automatic pre-migration `.jmbak` snapshot failed; migration
  /// was aborted before opening `drift`.
  preMigrationSnapshotFailed,

  /// Opening/migrating via `drift` threw an exception.
  migrationExecutionFailed,

  /// Post-migration `PRAGMA integrity_check` did not return `ok`.
  integrityCheckFailed,
}

/// Typed startup-blocking exception raised by [MigrationGuard] when entering
/// the main inventory UI is unsafe.
class MigrationBlockedException implements Exception {
  const MigrationBlockedException({
    required this.reason,
    required this.databaseSchemaVersion,
    required this.appSchemaVersion,
    this.preMigrationSnapshotPath,
    this.databaseRestored = false,
    this.detail,
    this.rollbackDetail,
  });

  final MigrationBlockReason reason;
  final int databaseSchemaVersion;
  final int appSchemaVersion;
  final String? preMigrationSnapshotPath;
  final bool databaseRestored;
  final String? detail;
  final String? rollbackDetail;

  bool get isDowngrade => reason == MigrationBlockReason.downgradeUnsupported;

  @override
  String toString() {
    return 'MigrationBlockedException('
        'reason=${reason.name}, '
        'dbVersion=$databaseSchemaVersion, '
        'appVersion=$appSchemaVersion, '
        'restored=$databaseRestored'
        '${preMigrationSnapshotPath != null ? ', snapshot=$preMigrationSnapshotPath' : ''}'
        '${detail != null ? ', detail=$detail' : ''}'
        ')';
  }
}

/// Pre-flight SQLite schema version guard & migration safety net (ADR 0003).
///
/// Runs before `drift` opens the local SQLite database:
/// - Fresh DB (missing, empty, or `user_version == 0`): pass through to `drift` `onCreate`.
/// - Same version (`user_version == target`): pass through normally.
/// - Downgrade (`user_version > target`): strictly refuse without modifying the DB file.
/// - Upgrade (`0 < user_version < target`):
///   1. Generate a self-contained `.jmbak` snapshot via `VACUUM INTO` inside
///      `backups/pre-migration/` (rolling retention: latest 3, isolated from
///      `backups/auto/` and `backups/pre-restore/`). Abort if snapshot fails.
///   2. Allow `drift` to open and run forward migration.
///   3. Verify `PRAGMA integrity_check == 'ok'`.
///   4. On migration error or integrity failure, close the DB handle, restore
///      the original DB from the pre-migration `.jmbak`, and throw
///      [MigrationBlockedException] so the UI blocks on the Chinese recovery screen.
class MigrationGuard {
  MigrationGuard({
    required this.layout,
    required this.platformIO,
    Clock? clock,
    this.targetSchemaVersion = AppDatabase.currentSchemaVersion,
    this.appVersion = AppBuildInfo.currentSemver,
    this.verifyIntegrity,
  }) : _clock = clock ?? const SystemClock();

  static const int preMigrationSnapshotRetention = 3;
  static const String _filePrefix = 'pre_migration_';

  final StorageLayout layout;
  final PlatformIO platformIO;
  final Clock _clock;
  final int targetSchemaVersion;
  final String appVersion;
  final Future<bool> Function(AppDatabase db)? verifyIntegrity;

  /// Formats a pre-migration snapshot filename:
  /// `pre_migration_YYYYMMDD_HHmmss.jmbak` (with optional `_2`, `_3` suffix).
  static String formatPreMigrationFileName(
    DateTime localTime, {
    int collisionIndex = 1,
  }) {
    final yyyy = localTime.year.toString().padLeft(4, '0');
    final mm = localTime.month.toString().padLeft(2, '0');
    final dd = localTime.day.toString().padLeft(2, '0');
    final hh = localTime.hour.toString().padLeft(2, '0');
    final min = localTime.minute.toString().padLeft(2, '0');
    final ss = localTime.second.toString().padLeft(2, '0');
    final suffix = collisionIndex > 1 ? '_$collisionIndex' : '';
    return '$_filePrefix$yyyy$mm${dd}_$hh$min$ss$suffix.${BackupConstants.fileExtension}';
  }

  /// Exports an existing pre-migration `.jmbak` snapshot via [PlatformIO]
  /// (Save-As dialog on Windows, OS share sheet on Android).
  ///
  /// Returns the exported file path, or `null` if the user cancelled the Windows
  /// save dialog.
  static Future<String?> exportPreMigrationSnapshot({
    required String snapshotPath,
    required PlatformIO platformIO,
    required bool isAndroid,
    required String dialogTitle,
    required String shareSubject,
  }) async {
    final file = File(snapshotPath);
    if (!await file.exists()) {
      throw FileSystemException('Pre-migration snapshot not found', snapshotPath);
    }

    if (isAndroid) {
      await platformIO.shareFile(
        path: snapshotPath,
        mimeType: BackupConstants.mimeType,
        subject: shareSubject,
      );
      return snapshotPath;
    }

    final bytes = await file.readAsBytes();
    return platformIO.saveFileWithDialog(
      suggestedFileName: p.basename(snapshotPath),
      bytes: bytes,
      dialogTitle: dialogTitle,
      allowedExtensions: const [BackupConstants.fileExtension],
      mimeType: BackupConstants.mimeType,
    );
  }

  /// Inspects the target database before handing it to `drift`, creating a
  /// pre-migration `.jmbak` snapshot on upgrades and enforcing rollback /
  /// downgrade blocking semantics.
  ///
  /// [openDatabase] constructs the `AppDatabase` handle for [dbFile], while
  /// [initializeDatabase] triggers `drift`'s `onCreate` / `onUpgrade` (defaults
  /// to `db.listWarehouses()`). Splitting the two ensures [MigrationGuard]
  /// always closes the `AppDatabase` handle before rolling back the SQLite file
  /// on Windows if migration throws.
  Future<AppDatabase> openProtectedDatabase({
    required Future<AppDatabase> Function(File dbFile) openDatabase,
    Future<void> Function(AppDatabase db)? initializeDatabase,
  }) async {
    final init = initializeDatabase ?? (db) async => db.listWarehouses();
    final dbFile = File(layout.databasePath);
    final existingVersion = await _inspectUserVersionReadOnly(dbFile);

    // Fresh DB (missing, empty, or user_version == 0) or same schema version.
    if (existingVersion == null ||
        existingVersion == 0 ||
        existingVersion == targetSchemaVersion) {
      final db = await openDatabase(dbFile);
      try {
        await init(db);
        return db;
      } catch (_) {
        try {
          await db.close();
        } catch (_) {}
        rethrow;
      }
    }

    // Invalid negative user_version (e.g. corrupted header): refuse to open.
    if (existingVersion < 0) {
      throw MigrationBlockedException(
        reason: MigrationBlockReason.preMigrationSnapshotFailed,
        databaseSchemaVersion: existingVersion,
        appSchemaVersion: targetSchemaVersion,
        detail: 'Invalid negative PRAGMA user_version: $existingVersion',
      );
    }

    // Downgrade: strictly block without touching or opening the DB in drift.
    if (existingVersion > targetSchemaVersion) {
      throw MigrationBlockedException(
        reason: MigrationBlockReason.downgradeUnsupported,
        databaseSchemaVersion: existingVersion,
        appSchemaVersion: targetSchemaVersion,
      );
    }

    // Upgrade (0 < existingVersion < targetSchemaVersion):
    // Step 1: Create pre-migration `.jmbak` snapshot via VACUUM INTO.
    late final String snapshotPath;
    try {
      snapshotPath = await _createPreMigrationSnapshot(
        dbFile: dbFile,
        sourceSchemaVersion: existingVersion,
      );
      await _prunePreMigrationSnapshots();
    } catch (error) {
      throw MigrationBlockedException(
        reason: MigrationBlockReason.preMigrationSnapshotFailed,
        databaseSchemaVersion: existingVersion,
        appSchemaVersion: targetSchemaVersion,
        detail: error.toString(),
      );
    }

    // Step 2: Run forward migration via drift.
    AppDatabase? openedDb;
    try {
      openedDb = await openDatabase(dbFile);
      await init(openedDb);
    } catch (error) {
      await _closeRollbackAndThrow(
        openedDb: openedDb,
        snapshotPath: snapshotPath,
        targetDbPath: dbFile.path,
        reason: MigrationBlockReason.migrationExecutionFailed,
        sourceSchemaVersion: existingVersion,
        detail: error.toString(),
      );
    }

    // Step 3: Post-migration PRAGMA integrity_check.
    var integrityOk = false;
    String? integrityDetail;
    try {
      integrityOk = await _checkIntegrity(openedDb);
    } catch (error) {
      integrityOk = false;
      integrityDetail = error.toString();
    }

    if (!integrityOk) {
      await _closeRollbackAndThrow(
        openedDb: openedDb,
        snapshotPath: snapshotPath,
        targetDbPath: dbFile.path,
        reason: MigrationBlockReason.integrityCheckFailed,
        sourceSchemaVersion: existingVersion,
        detail: integrityDetail,
      );
    }

    return openedDb;
  }

  Future<Never> _closeRollbackAndThrow({
    required AppDatabase? openedDb,
    required String snapshotPath,
    required String targetDbPath,
    required MigrationBlockReason reason,
    required int sourceSchemaVersion,
    String? detail,
  }) async {
    if (openedDb != null) {
      try {
        await openedDb.close();
      } catch (_) {
        // Best-effort close before replacing the file on Windows.
      }
    }
    final rollback = await _restoreFromSnapshot(
      snapshotPath: snapshotPath,
      targetDbPath: targetDbPath,
    );
    throw MigrationBlockedException(
      reason: reason,
      databaseSchemaVersion: sourceSchemaVersion,
      appSchemaVersion: targetSchemaVersion,
      preMigrationSnapshotPath: snapshotPath,
      databaseRestored: rollback.restored,
      detail: detail,
      rollbackDetail: rollback.errorDetail,
    );
  }

  /// Opens [dbFile] in strict read-only mode to read `PRAGMA user_version`.
  /// Returns `null` if the file does not exist or is 0 bytes.
  Future<int?> _inspectUserVersionReadOnly(File dbFile) async {
    if (!await dbFile.exists()) return null;
    if (await dbFile.length() == 0) return null;

    final rawDb = sqlite.sqlite3.open(
      dbFile.path,
      mode: sqlite.OpenMode.readOnly,
    );
    try {
      final rows = rawDb.select('PRAGMA user_version;');
      if (rows.isEmpty || rows.first.values.isEmpty) return 0;
      final value = rows.first.values.first;
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? 0;
    } finally {
      rawDb.close();
    }
  }

  Future<String> _createPreMigrationSnapshot({
    required File dbFile,
    required int sourceSchemaVersion,
  }) async {
    await platformIO.ensureDirectory(layout.preMigrationBackupsDir);
    final fileName = await _resolveUniquePreMigrationFileName();
    final outputArchivePath = p.join(layout.preMigrationBackupsDir, fileName);

    final tempDir = await Directory.systemTemp.createTemp('jiumi_premig_');
    try {
      final snapshotDbPath =
          p.join(tempDir.path, BackupConstants.databaseEntryName);
      final escapedSnapshotPath = snapshotDbPath.replaceAll("'", "''");

      _vacuumIntoSync(
        sourceDbPath: dbFile.path,
        escapedSnapshotPath: escapedSnapshotPath,
      );

      final createdAtUtc = _clock.nowUtc();
      final currentAppVersion = appVersion;
      await Isolate.run(
        () => packBackupArchiveSync(
          snapshotDbPath: snapshotDbPath,
          outputArchivePath: outputArchivePath,
          schemaVersion: sourceSchemaVersion,
          appVersion: currentAppVersion,
          createdAtUtc: createdAtUtc,
        ),
      );

      return outputArchivePath;
    } catch (_) {
      await platformIO.deleteFile(outputArchivePath);
      await platformIO.deleteFile('$outputArchivePath.tmp');
      rethrow;
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }

  void _vacuumIntoSync({
    required String sourceDbPath,
    required String escapedSnapshotPath,
  }) {
    // Prefer read-only connection first; fall back to read-write only if an
    // uncheckpointed WAL file prevents read-only open.
    sqlite.Database? rawDb;
    try {
      rawDb = sqlite.sqlite3.open(
        sourceDbPath,
        mode: sqlite.OpenMode.readOnly,
      );
      rawDb.execute("VACUUM INTO '$escapedSnapshotPath';");
    } on sqlite.SqliteException {
      rawDb?.close();
      rawDb = sqlite.sqlite3.open(
        sourceDbPath,
        mode: sqlite.OpenMode.readWrite,
      );
      rawDb.execute("VACUUM INTO '$escapedSnapshotPath';");
    } finally {
      rawDb?.close();
    }
  }

  Future<String> _resolveUniquePreMigrationFileName() async {
    final nowLocal = _clock.nowLocal();
    var index = 1;
    while (true) {
      final candidate = formatPreMigrationFileName(
        nowLocal,
        collisionIndex: index,
      );
      final candidatePath = p.join(layout.preMigrationBackupsDir, candidate);
      if (!await platformIO.fileExists(candidatePath)) {
        return candidate;
      }
      index++;
    }
  }

  Future<void> _prunePreMigrationSnapshots() async {
    final files = await platformIO.listFiles(layout.preMigrationBackupsDir);
    final candidates = files
        .where((f) {
          final name = p.basename(f.path).toLowerCase();
          return name.startsWith(_filePrefix) &&
              name.endsWith('.${BackupConstants.fileExtension}');
        })
        .toList()
      ..sort((a, b) {
        final nameCmp = p.basename(b.path).compareTo(p.basename(a.path));
        if (nameCmp != 0) return nameCmp;
        return b.modifiedAtUtc.compareTo(a.modifiedAtUtc);
      });

    if (candidates.length <= preMigrationSnapshotRetention) return;
    for (final stale in candidates.skip(preMigrationSnapshotRetention)) {
      await platformIO.deleteFile(stale.path);
    }
  }

  Future<bool> _checkIntegrity(AppDatabase db) async {
    if (verifyIntegrity != null) {
      return verifyIntegrity!(db);
    }
    final rows = await db.customSelect('PRAGMA integrity_check;').get();
    if (rows.length != 1) return false;
    final values = rows.single.data.values;
    if (values.length != 1) return false;
    return values.single?.toString().trim().toLowerCase() == 'ok';
  }

  Future<({bool restored, String? errorDetail})> _restoreFromSnapshot({
    required String snapshotPath,
    required String targetDbPath,
  }) async {
    try {
      await Isolate.run(
        () => replaceDatabaseFromArchiveSync(
          archivePath: snapshotPath,
          targetDbPath: targetDbPath,
        ),
      );
      return (restored: true, errorDetail: null);
    } catch (rollbackError) {
      return (restored: false, errorDetail: rollbackError.toString());
    }
  }
}
