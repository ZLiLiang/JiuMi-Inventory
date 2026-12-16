import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:jiumi_inventory/domain/backup/backup_exceptions.dart';
import 'package:jiumi_inventory/domain/backup/backup_models.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

const Set<String> _requiredCoreTables = {
  'warehouses',
  'styles',
  'skus',
  'stock_movements',
};

const Set<String> _requiredAppendOnlyTriggers = {
  'trg_stock_movements_no_update',
  'trg_stock_movements_no_delete',
};

/// Top-level isolate-safe function that computes SHA-256 and summary counts
/// from a `VACUUM INTO` snapshot file, builds `manifest.json`, and writes a
/// `.jmbak` ZIP archive atomically to [outputArchivePath].
Map<String, Object?> packBackupArchiveSync({
  required String snapshotDbPath,
  required String outputArchivePath,
  required int schemaVersion,
  required String appVersion,
  required String createdAtUtcIso,
}) {
  final dbFile = File(snapshotDbPath);
  if (!dbFile.existsSync()) {
    throw const BackupException(BackupErrorCode.backupCreateFailed);
  }

  final dbBytes = dbFile.readAsBytesSync();
  final digestHex = sha256.convert(dbBytes).toString().toLowerCase();

  late final int styleCount;
  late final int skuCount;
  late final int movementCount;

  final rawDb = sqlite.sqlite3.open(
    snapshotDbPath,
    mode: sqlite.OpenMode.readOnly,
  );
  try {
    styleCount = _querySingleInt(
      rawDb,
      'SELECT COUNT(*) FROM styles WHERE deleted_at IS NULL;',
    );
    skuCount = _querySingleInt(
      rawDb,
      'SELECT COUNT(*) FROM skus WHERE deleted_at IS NULL;',
    );
    movementCount = _querySingleInt(
      rawDb,
      'SELECT COUNT(*) FROM stock_movements;',
    );
  } finally {
    rawDb.close();
  }

  final manifest = BackupManifest(
    appId: BackupConstants.appId,
    formatVersion: BackupConstants.formatVersion,
    schemaVersion: schemaVersion,
    appVersion: appVersion,
    createdAtUtc: DateTime.parse(createdAtUtcIso).toUtc(),
    encrypted: false,
    databaseSha256: digestHex,
    styleCount: styleCount,
    skuCount: skuCount,
    movementCount: movementCount,
  );

  final manifestBytes = utf8.encode(manifest.toPrettyJson());
  final archive = Archive()
    ..addFile(
      ArchiveFile(
        BackupConstants.databaseEntryName,
        dbBytes.length,
        dbBytes,
      ),
    )
    ..addFile(
      ArchiveFile(
        BackupConstants.manifestEntryName,
        manifestBytes.length,
        manifestBytes,
      ),
    );

  final zipBytes = ZipEncoder().encode(archive);
  if (zipBytes == null) {
    throw const BackupException(BackupErrorCode.backupCreateFailed);
  }

  final targetFile = File(outputArchivePath);
  targetFile.parent.createSync(recursive: true);
  final tempFile = File('$outputArchivePath.tmp');
  tempFile.writeAsBytesSync(zipBytes, flush: true);
  if (targetFile.existsSync()) {
    targetFile.deleteSync();
  }
  tempFile.renameSync(outputArchivePath);

  return manifest.toJson();
}

/// Reads and parses ONLY `manifest.json` from a `.jmbak` ZIP archive without
/// extracting or opening `database.sqlite`.
BackupManifest readManifestOnlySync(String archivePath) {
  final file = File(archivePath);
  if (!file.existsSync()) {
    throw const BackupException(BackupErrorCode.invalidZipArchive);
  }
  final archive = _decodeZipBytes(file.readAsBytesSync());
  return _parseManifestFromArchive(archive);
}

/// Runs ADR 0002's five-step pre-restore validation in strict order inside a
/// temporary directory and returns the validated [BackupManifest] JSON map.
Map<String, Object?> validateBackupArchiveSync({
  required String archivePath,
  required int appSchemaVersion,
}) {
  final file = File(archivePath);
  if (!file.existsSync()) {
    throw const BackupException(BackupErrorCode.invalidZipArchive);
  }

  // Step 1: Valid ZIP structure, parseable manifest.json, and encrypted == false.
  final archive = _decodeZipBytes(file.readAsBytesSync());
  final manifest = _parseManifestFromArchive(archive);
  if (manifest.encrypted) {
    throw const BackupException(BackupErrorCode.encryptedBackupNotSupported);
  }

  // Step 2: Matching app_id.
  if (manifest.appId != BackupConstants.appId) {
    throw BackupException(
      BackupErrorCode.appIdMismatch,
      detail: manifest.appId,
    );
  }

  // Step 3: database.sqlite exists and matches database_sha256.
  final dbEntry = _findArchiveEntry(archive, BackupConstants.databaseEntryName);
  if (dbEntry == null || !dbEntry.isFile) {
    throw const BackupException(BackupErrorCode.missingDatabaseEntry);
  }
  final dbBytes = dbEntry.content as List<int>;
  final actualSha256 = sha256.convert(dbBytes).toString().toLowerCase();
  if (actualSha256 != manifest.databaseSha256.toLowerCase()) {
    throw const BackupException(BackupErrorCode.checksumMismatch);
  }

  // Step 4: Extract to temp dir and run PRAGMA integrity_check + core schema & triggers check.
  final tempDir = Directory.systemTemp.createTempSync('jiumi_validate_');
  try {
    final extractedDbPath = p.join(tempDir.path, BackupConstants.databaseEntryName);
    File(extractedDbPath).writeAsBytesSync(dbBytes, flush: true);

    late final int sqliteUserVersion;
    sqlite.Database? rawDb;
    try {
      rawDb = sqlite.sqlite3.open(
        extractedDbPath,
        mode: sqlite.OpenMode.readOnly,
      );
      final integrityResult = rawDb.select('PRAGMA integrity_check;');
      if (integrityResult.length != 1 ||
          integrityResult.single.values.length != 1 ||
          integrityResult.single.values.single.toString().toLowerCase() != 'ok') {
        throw const BackupException(BackupErrorCode.corruptedDatabase);
      }

      final tableRows = rawDb.select(
        "SELECT name FROM sqlite_master WHERE type = 'table';",
      );
      final existingTables = tableRows
          .map((row) => row['name']?.toString() ?? '')
          .toSet();
      if (!_requiredCoreTables.every(existingTables.contains)) {
        throw const BackupException(BackupErrorCode.missingSchemaOrTriggers);
      }

      final triggerRows = rawDb.select(
        "SELECT name FROM sqlite_master WHERE type = 'trigger';",
      );
      final existingTriggers = triggerRows
          .map((row) => row['name']?.toString() ?? '')
          .toSet();
      if (!_requiredAppendOnlyTriggers.every(existingTriggers.contains)) {
        throw const BackupException(BackupErrorCode.missingSchemaOrTriggers);
      }

      sqliteUserVersion = _querySingleInt(rawDb, 'PRAGMA user_version;');
    } on BackupException {
      rethrow;
    } on sqlite.SqliteException catch (e) {
      throw BackupException(
        BackupErrorCode.corruptedDatabase,
        detail: e.message,
      );
    } finally {
      rawDb?.close();
    }

    // Step 5: schema_version compatibility (forward-only; reject newer backups).
    final effectiveBackupSchemaVersion =
        manifest.schemaVersion >= sqliteUserVersion
            ? manifest.schemaVersion
            : sqliteUserVersion;
    if (effectiveBackupSchemaVersion > appSchemaVersion) {
      throw BackupException(
        BackupErrorCode.newerSchemaVersionUnsupported,
        backupSchemaVersion: effectiveBackupSchemaVersion,
        appSchemaVersion: appSchemaVersion,
      );
    }
  } finally {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  }

  return manifest.toJson();
}

/// Atomically replaces [targetDbPath] with `database.sqlite` extracted from
/// [archivePath], clearing any stale `-wal` / `-shm` sidecar files first.
void replaceDatabaseFromArchiveSync({
  required String archivePath,
  required String targetDbPath,
}) {
  final archive = _decodeZipBytes(File(archivePath).readAsBytesSync());
  final dbEntry = _findArchiveEntry(archive, BackupConstants.databaseEntryName);
  if (dbEntry == null || !dbEntry.isFile) {
    throw const BackupException(BackupErrorCode.missingDatabaseEntry);
  }
  final dbBytes = dbEntry.content as List<int>;

  final targetFile = File(targetDbPath);
  targetFile.parent.createSync(recursive: true);

  final stagingFile = File('$targetDbPath.restore_tmp');
  stagingFile.writeAsBytesSync(dbBytes, flush: true);

  // Clean WAL/SHM sidecars before swapping the primary database file.
  for (final sidecarSuffix in const ['-wal', '-shm']) {
    final sidecar = File('$targetDbPath$sidecarSuffix');
    if (sidecar.existsSync()) {
      sidecar.deleteSync();
    }
  }

  if (targetFile.existsSync()) {
    targetFile.deleteSync();
  }
  stagingFile.renameSync(targetDbPath);
}

Archive _decodeZipBytes(List<int> bytes) {
  if (bytes.length < 4 ||
      bytes[0] != 0x50 ||
      bytes[1] != 0x4B) {
    throw const BackupException(BackupErrorCode.invalidZipArchive);
  }
  try {
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    if (archive.files.isEmpty) {
      throw const BackupException(BackupErrorCode.invalidZipArchive);
    }
    return archive;
  } on BackupException {
    rethrow;
  } catch (e) {
    throw BackupException(
      BackupErrorCode.invalidZipArchive,
      detail: e.toString(),
    );
  }
}

ArchiveFile? _findArchiveEntry(Archive archive, String entryName) {
  for (final file in archive.files) {
    if (file.name == entryName) {
      return file;
    }
  }
  return null;
}

BackupManifest _parseManifestFromArchive(Archive archive) {
  final entry = _findArchiveEntry(archive, BackupConstants.manifestEntryName);
  if (entry == null || !entry.isFile) {
    throw const BackupException(BackupErrorCode.missingOrInvalidManifest);
  }
  try {
    final decoded = jsonDecode(utf8.decode(entry.content as List<int>));
    if (decoded is! Map<String, dynamic>) {
      throw const BackupException(BackupErrorCode.missingOrInvalidManifest);
    }
    return BackupManifest.fromJson(decoded);
  } on BackupException {
    rethrow;
  } catch (e) {
    throw BackupException(
      BackupErrorCode.missingOrInvalidManifest,
      detail: e.toString(),
    );
  }
}

int _querySingleInt(sqlite.Database db, String sql) {
  final rows = db.select(sql);
  if (rows.isEmpty || rows.first.values.isEmpty) return 0;
  final value = rows.first.values.first;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}
