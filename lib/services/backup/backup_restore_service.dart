import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/backup/backup_exceptions.dart';
import 'package:jiumi_inventory/domain/backup/backup_models.dart';
import 'package:jiumi_inventory/services/backup/backup_archive_codec.dart';
import 'package:path/path.dart' as p;

/// Application service implementing ADR 0002:
/// - `.jmbak` ZIP container creation via SQLite `VACUUM INTO`
/// - Daily first-write automatic snapshots (`backups/auto/`, keep 7)
/// - Pre-restore safety snapshots (`backups/pre-restore/`, keep 3)
/// - Five-step pre-restore validation
/// - Background atomic replacement, failure auto-rollback, and in-app reload.
class BackupRestoreService {
  BackupRestoreService({
    required this.layout,
    required this._platformIO,
    Clock? clock,
    required this._getDatabase,
    required this._openDatabase,
    required this._onDatabaseReplaced,
    this._onBeforeDatabaseClose,
    this._onRestoreCompleted,
    this.appVersion = BackupConstants.defaultAppVersion,
  }) : _clock = clock ?? const SystemClock();

  final StorageLayout layout;
  final PlatformIO _platformIO;
  final Clock _clock;
  final AppDatabase Function() _getDatabase;
  final Future<AppDatabase> Function(File dbFile) _openDatabase;
  final Future<void> Function(AppDatabase newDb) _onDatabaseReplaced;
  final Future<void> Function()? _onBeforeDatabaseClose;
  final Future<void> Function()? _onRestoreCompleted;
  final String appVersion;

  bool _isRestoring = false;
  String? _lastAutoBackupLocalDate;
  Future<String?>? _inFlightAutoBackup;

  /// Formats the canonical manual backup filename:
  /// `JiuMi-Inventory_备份_YYYYMMDD_HHmm.jmbak` (with optional `_2`, `_3` suffix).
  static String formatManualFileName(DateTime localTime, {int collisionIndex = 1}) {
    final yyyy = localTime.year.toString().padLeft(4, '0');
    final mm = localTime.month.toString().padLeft(2, '0');
    final dd = localTime.day.toString().padLeft(2, '0');
    final hh = localTime.hour.toString().padLeft(2, '0');
    final min = localTime.minute.toString().padLeft(2, '0');
    final suffix = collisionIndex > 1 ? '_$collisionIndex' : '';
    return 'JiuMi-Inventory_备份_$yyyy$mm${dd}_$hh$min$suffix.${BackupConstants.fileExtension}';
  }

  /// Formats an automatic snapshot filename: `auto_YYYYMMDD_HHmmss.jmbak`.
  static String formatAutoFileName(DateTime localTime) {
    return 'auto_${_formatDateTimeSeconds(localTime)}.${BackupConstants.fileExtension}';
  }

  /// Formats a pre-restore safety snapshot filename: `pre_restore_YYYYMMDD_HHmmss.jmbak`.
  static String formatPreRestoreFileName(DateTime localTime) {
    return 'pre_restore_${_formatDateTimeSeconds(localTime)}.${BackupConstants.fileExtension}';
  }

  static String _formatLocalDateKey(DateTime localTime) {
    final yyyy = localTime.year.toString().padLeft(4, '0');
    final mm = localTime.month.toString().padLeft(2, '0');
    final dd = localTime.day.toString().padLeft(2, '0');
    return '$yyyy$mm$dd';
  }

  static String _formatDateTimeSeconds(DateTime localTime) {
    final date = _formatLocalDateKey(localTime);
    final hh = localTime.hour.toString().padLeft(2, '0');
    final min = localTime.minute.toString().padLeft(2, '0');
    final ss = localTime.second.toString().padLeft(2, '0');
    return '${date}_$hh$min$ss';
  }

  /// Resolves a collision-free manual backup filename inside [directoryPath]
  /// by appending `_2`, `_3`, ... when a same-minute file already exists.
  Future<String> resolveUniqueManualFileName({
    required String directoryPath,
    DateTime? localTime,
  }) async {
    final nowLocal = localTime ?? _clock.nowLocal();
    var index = 1;
    while (true) {
      final candidate = formatManualFileName(nowLocal, collisionIndex: index);
      final candidatePath = p.join(directoryPath, candidate);
      if (!await _platformIO.fileExists(candidatePath)) {
        return candidate;
      }
      index++;
    }
  }

  /// Queries lightweight summary counts of the currently active database.
  Future<DatabaseSummary> getCurrentDatabaseSummary() async {
    final db = _getDatabase();
    final styleCount = await _queryLiveInt(
      db,
      'SELECT COUNT(*) AS c FROM styles WHERE deleted_at IS NULL;',
    );
    final totalStyleRows = await _queryLiveInt(
      db,
      'SELECT COUNT(*) AS c FROM styles;',
    );
    final skuCount = await _queryLiveInt(
      db,
      'SELECT COUNT(*) AS c FROM skus WHERE deleted_at IS NULL;',
    );
    final movementCount = await _queryLiveInt(
      db,
      'SELECT COUNT(*) AS c FROM stock_movements;',
    );
    return DatabaseSummary(
      styleCount: styleCount,
      skuCount: skuCount,
      movementCount: movementCount,
      totalStyleRows: totalStyleRows,
      schemaVersion: db.schemaVersion,
      appVersion: appVersion,
    );
  }

  /// Creates a self-contained `.jmbak` archive from the live database using
  /// SQLite `VACUUM INTO` and packs it in a background `Isolate`.
  Future<BackupManifest> createBackupArchiveToPath(String outputArchivePath) async {
    final db = _getDatabase();
    final tempDir = await Directory.systemTemp.createTemp('jiumi_vacuum_');
    try {
      final snapshotDbPath = p.join(tempDir.path, BackupConstants.databaseEntryName);
      final escapedPath = snapshotDbPath.replaceAll("'", "''");
      await db.customStatement("VACUUM INTO '$escapedPath';");

      final schemaVersion = db.schemaVersion;
      final createdAtUtc = _clock.nowUtc();
      final currentAppVersion = appVersion;

      return await Isolate.run(
        () => packBackupArchiveSync(
          snapshotDbPath: snapshotDbPath,
          outputArchivePath: outputArchivePath,
          schemaVersion: schemaVersion,
          appVersion: currentAppVersion,
          createdAtUtc: createdAtUtc,
        ),
      );
    } on BackupException {
      rethrow;
    } catch (e) {
      throw BackupException(
        BackupErrorCode.backupCreateFailed,
        detail: e.toString(),
      );
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }

  /// Saves a manual `.jmbak` backup via the platform "Save As" dialog
  /// (Windows primary Save As, Android SAF secondary).
  /// Returns `null` if the user cancels the dialog.
  Future<ManualBackupDeliveryResult?> exportManualBackupWithSaveDialog({
    required String dialogTitle,
  }) async {
    final tempDir = await Directory.systemTemp.createTemp('jiumi_manual_bak_');
    try {
      final suggestedName = formatManualFileName(_clock.nowLocal());
      final tempArchivePath = p.join(tempDir.path, suggestedName);
      final manifest = await createBackupArchiveToPath(tempArchivePath);
      final bytes = await File(tempArchivePath).readAsBytes();

      final savedPath = await _platformIO.saveFileWithDialog(
        suggestedFileName: suggestedName,
        bytes: bytes,
        dialogTitle: dialogTitle,
        allowedExtensions: const [BackupConstants.fileExtension],
        mimeType: BackupConstants.mimeType,
      );
      if (savedPath == null) return null;

      return ManualBackupDeliveryResult(
        filePath: savedPath,
        fileName: p.basename(savedPath),
        manifest: manifest,
      );
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }

  /// Android manual backup (primary): writes `.jmbak` to `backup_cache` and
  /// invokes the OS share sheet.
  Future<ManualBackupDeliveryResult> exportManualBackupAndroidShare({
    required String subject,
  }) async {
    final cacheDir = layout.backupCacheDir;
    if (cacheDir.trim().isEmpty) {
      throw const BackupException(BackupErrorCode.backupCacheDirUnavailable);
    }
    await _platformIO.ensureDirectory(cacheDir);
    final fileName = await resolveUniqueManualFileName(directoryPath: cacheDir);
    final cachePath = p.join(cacheDir, fileName);
    final manifest = await createBackupArchiveToPath(cachePath);

    await _platformIO.shareFile(
      path: cachePath,
      mimeType: BackupConstants.mimeType,
      subject: subject,
    );

    return ManualBackupDeliveryResult(
      filePath: cachePath,
      fileName: fileName,
      manifest: manifest,
    );
  }

  /// Exports or shares an existing local snapshot file (e.g. from `backups/auto/`
  /// or `backups/pre-restore/`).
  Future<String?> exportExistingSnapshot({
    required String snapshotPath,
    required bool isAndroid,
    required String dialogTitle,
    required String shareSubject,
  }) async {
    final fileName = p.basename(snapshotPath);
    if (isAndroid) {
      await _platformIO.shareFile(
        path: snapshotPath,
        mimeType: BackupConstants.mimeType,
        subject: shareSubject,
      );
      return snapshotPath;
    }
    final bytes = await File(snapshotPath).readAsBytes();
    return _platformIO.saveFileWithDialog(
      suggestedFileName: fileName,
      bytes: bytes,
      dialogTitle: dialogTitle,
      allowedExtensions: const [BackupConstants.fileExtension],
      mimeType: BackupConstants.mimeType,
    );
  }

  /// Opens the folder containing [filePath] in Windows Explorer.
  Future<bool> openContainingFolder(String filePath) =>
      _platformIO.openContainingFolder(filePath);

  /// Opens the OS file picker to select an external `.jmbak` file for restore.
  Future<String?> pickExternalBackupFile({required String dialogTitle}) {
    return _platformIO.pickFile(
      dialogTitle: dialogTitle,
      allowedExtensions: const [BackupConstants.fileExtension],
    );
  }

  /// Deletes `.jmbak` files in `backup_cache` older than 24 hours.
  Future<int> cleanupExpiredBackupCache({
    Duration maxAge = BackupConstants.backupCacheMaxAge,
  }) async {
    final cacheDir = layout.backupCacheDir;
    if (cacheDir.trim().isEmpty) return 0;
    final entries = await _platformIO.listFiles(cacheDir);
    final cutoffUtc = _clock.nowUtc().subtract(maxAge);
    var deleted = 0;
    for (final entry in entries) {
      if (entry.modifiedAtUtc.isBefore(cutoffUtc)) {
        await _platformIO.deleteFile(entry.path);
        deleted++;
      }
    }
    return deleted;
  }

  /// Fire-and-forget notification invoked after any data mutation (stock
  /// register/adjust/edit/delete, warehouse update, or LAN sync apply).
  void notifyDataMutated() {
    if (_isRestoring) return;
    unawaited(triggerDailyAutoBackupIfNeeded().catchError((_) => null));
  }

  /// Awaits any currently running daily auto-backup (useful in tests & restore).
  Future<void> waitForPendingAutoBackup() async {
    final pending = _inFlightAutoBackup;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {
        // Ignore background auto-backup errors here.
      }
    }
  }

  /// Triggers at most one automatic local snapshot per calendar day in
  /// `backups/auto/auto_YYYYMMDD_HHmmss.jmbak` and enforces rolling retention (7).
  Future<String?> triggerDailyAutoBackupIfNeeded() {
    if (_isRestoring) return Future.value(null);

    final existing = _inFlightAutoBackup;
    if (existing != null) return existing;

    final future = _runDailyAutoBackupIfNeeded();
    _inFlightAutoBackup = future;
    future.whenComplete(() {
      if (identical(_inFlightAutoBackup, future)) {
        _inFlightAutoBackup = null;
      }
    });
    return future;
  }

  Future<String?> _runDailyAutoBackupIfNeeded() async {
    if (_isRestoring) return null;
    final nowLocal = _clock.nowLocal();
    final todayKey = _formatLocalDateKey(nowLocal);
    if (_lastAutoBackupLocalDate == todayKey) {
      return null;
    }

    await _platformIO.ensureDirectory(layout.autoBackupsDir);
    final existingFiles = await _platformIO.listFiles(layout.autoBackupsDir);
    final todayPrefix = 'auto_${todayKey}_';
    final alreadyHasToday = existingFiles.any(
      (entry) =>
          p.basename(entry.path).startsWith(todayPrefix) &&
          entry.path.toLowerCase().endsWith('.${BackupConstants.fileExtension}'),
    );
    if (alreadyHasToday) {
      _lastAutoBackupLocalDate = todayKey;
      return null;
    }

    final fileName = formatAutoFileName(nowLocal);
    final targetPath = p.join(layout.autoBackupsDir, fileName);
    await createBackupArchiveToPath(targetPath);
    _lastAutoBackupLocalDate = todayKey;

    await _pruneRollingSnapshots(
      dirPath: layout.autoBackupsDir,
      maxKeep: BackupConstants.autoSnapshotRetention,
    );
    return targetPath;
  }

  /// Lists local automatic (`backups/auto/`) and pre-restore (`backups/pre-restore/`)
  /// snapshots by reading ONLY `manifest.json` from each `.jmbak` ZIP.
  Future<List<BackupSnapshotEntry>> listLocalSnapshots() async {
    final autoSnapshots = await _listSnapshotsInDir(
      layout.autoBackupsDir,
      BackupSnapshotKind.auto,
    );
    final preRestoreSnapshots = await _listSnapshotsInDir(
      layout.preRestoreBackupsDir,
      BackupSnapshotKind.preRestore,
    );
    final combined = [...autoSnapshots, ...preRestoreSnapshots];
    combined.sort(
      (a, b) => b.manifest.createdAtUtc.compareTo(a.manifest.createdAtUtc),
    );
    return combined;
  }

  Future<List<BackupSnapshotEntry>> _listSnapshotsInDir(
    String dirPath,
    BackupSnapshotKind kind,
  ) async {
    final files = await _platformIO.listFiles(dirPath);
    final jmbakPaths = files
        .map((e) => e.path)
        .where((path) => path.toLowerCase().endsWith('.${BackupConstants.fileExtension}'))
        .toList();

    final entries = <BackupSnapshotEntry>[];
    for (final path in jmbakPaths) {
      try {
        final manifest = await Isolate.run(() => readManifestOnlySync(path));
        final stat = await File(path).stat();
        entries.add(
          BackupSnapshotEntry(
            filePath: path,
            fileName: p.basename(path),
            kind: kind,
            fileSizeBytes: stat.size,
            manifest: manifest,
          ),
        );
      } catch (_) {
        // Skip unreadable or non-.jmbak artifacts silently when listing.
      }
    }
    return entries;
  }

  /// Executes ADR 0002's five-step pre-restore validation in a background
  /// `Isolate` without touching the live database, and returns both the backup
  /// manifest and current live database summary for side-by-side comparison.
  Future<BackupValidationResult> validateBackupForRestore(String archivePath) async {
    final currentSummary = await getCurrentDatabaseSummary();
    final appSchemaVersion = currentSummary.schemaVersion;

    final manifest = await Isolate.run(
      () => validateBackupArchiveSync(
        archivePath: archivePath,
        appSchemaVersion: appSchemaVersion,
      ),
    );

    return BackupValidationResult(
      sourcePath: archivePath,
      manifest: manifest,
      currentSummary: currentSummary,
    );
  }

  /// Executes the full ADR 0002 restore sequence:
  /// 1. Re-validates the backup archive (five-step check)
  /// 2. Creates a `pre-restore` safety snapshot if current DB is non-empty
  ///    (rolling retention: 3; aborts immediately if safety snapshot fails)
  /// 3. Pauses background writes / auto-snapshots & closes active SQLite DB
  /// 4. Atomically swaps `database.sqlite` (clearing `-wal`/`-shm`) in Isolate
  /// 5. Reopens `AppDatabase` (running `drift` forward migrations if needed)
  /// 6. Automatically rolls back from `pre-restore` if swap or reopen fails
  /// 7. Notifies app host via `onDatabaseReplaced` for in-app hot reload.
  Future<BackupRestoreResult> restoreFromBackup(
    String archivePath, {
    Future<void> Function()? onRestoreCompletedOverride,
  }) async {
    final validation = await validateBackupForRestore(archivePath);
    await waitForPendingAutoBackup();

    _isRestoring = true;
    String? preRestorePath;

    try {
      // Step A: Mandatory pre-restore safety snapshot for non-empty databases.
      if (validation.currentSummary.isNonEmpty) {
        try {
          await _platformIO.ensureDirectory(layout.preRestoreBackupsDir);
          final fileName = formatPreRestoreFileName(_clock.nowLocal());
          preRestorePath = p.join(layout.preRestoreBackupsDir, fileName);
          await createBackupArchiveToPath(preRestorePath);
          await _pruneRollingSnapshots(
            dirPath: layout.preRestoreBackupsDir,
            maxKeep: BackupConstants.preRestoreSnapshotRetention,
          );
        } catch (e) {
          throw BackupException(
            BackupErrorCode.preRestoreSnapshotFailed,
            detail: e.toString(),
          );
        }
      }

      // Step B: Pause external writers (e.g. LAN Sync host) and close live DB.
      if (_onBeforeDatabaseClose != null) {
        await _onBeforeDatabaseClose();
      }
      final previousDb = _getDatabase();
      await previousDb.close();

      // Step C: Atomic swap + reopen (with automatic rollback on any failure).
      AppDatabase? reopenedDb;
      try {
        final targetDbPath = layout.databasePath;
        await Isolate.run(
          () => replaceDatabaseFromArchiveSync(
            archivePath: archivePath,
            targetDbPath: targetDbPath,
          ),
        );
        reopenedDb = await _openDatabase(File(targetDbPath));
        // Verify the reopened database is readable (also triggers drift beforeOpen/onUpgrade).
        await reopenedDb.listWarehouses();
      } catch (restoreError) {
        if (reopenedDb != null) {
          try {
            await reopenedDb.close();
          } catch (_) {}
        }

        // Rollback from pre-restore snapshot (or reopen clean DB if originally empty).
        try {
          final targetDbPath = layout.databasePath;
          if (preRestorePath != null) {
            final rollbackArchive = preRestorePath;
            await Isolate.run(
              () => replaceDatabaseFromArchiveSync(
                archivePath: rollbackArchive,
                targetDbPath: targetDbPath,
              ),
            );
          } else {
            for (final suffix in const ['', '-wal', '-shm']) {
              final f = File('$targetDbPath$suffix');
              if (await f.exists()) {
                await f.delete();
              }
            }
          }
          final recoveredDb = await _openDatabase(File(targetDbPath));
          await recoveredDb.listWarehouses();
          await _onDatabaseReplaced(recoveredDb);
        } catch (rollbackError) {
          throw BackupException(
            BackupErrorCode.restoreFailedRollbackError,
            detail: 'restore=$restoreError; rollback=$rollbackError',
          );
        }

        throw BackupException(
          BackupErrorCode.restoreFailedRolledBack,
          detail: restoreError.toString(),
        );
      }

      // Step D: Record successful restore side effects (e.g. hostSyncEpoch
      // rotation / Android local restore guard / remote overwrite alignment)
      // before hot-reloading services.
      final onRestoreCompleted =
          onRestoreCompletedOverride ?? _onRestoreCompleted;
      if (onRestoreCompleted != null) {
        await onRestoreCompleted();
      }

      // Step E: Notify app host to hot-reload services and UI.
      await _onDatabaseReplaced(reopenedDb);

      return BackupRestoreResult(
        restoredManifest: validation.manifest,
        preRestoreBackupPath: preRestorePath,
      );
    } finally {
      _isRestoring = false;
    }
  }

  Future<void> _pruneRollingSnapshots({
    required String dirPath,
    required int maxKeep,
  }) async {
    final files = await _platformIO.listFiles(dirPath);
    final jmbakFiles = files
        .where(
          (e) => e.path.toLowerCase().endsWith('.${BackupConstants.fileExtension}'),
        )
        .toList()
      ..sort((a, b) => p.basename(b.path).compareTo(p.basename(a.path)));

    if (jmbakFiles.length <= maxKeep) return;
    for (final stale in jmbakFiles.sublist(maxKeep)) {
      await _platformIO.deleteFile(stale.path);
    }
  }

  Future<int> _queryLiveInt(AppDatabase db, String sql) async {
    final row = await db.customSelect(sql).getSingle();
    final value = row.data.values.first;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}
