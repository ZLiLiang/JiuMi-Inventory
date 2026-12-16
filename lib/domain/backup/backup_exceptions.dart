enum BackupErrorCode {
  invalidZipArchive,
  missingOrInvalidManifest,
  encryptedBackupNotSupported,
  appIdMismatch,
  missingDatabaseEntry,
  checksumMismatch,
  corruptedDatabase,
  missingSchemaOrTriggers,
  newerSchemaVersionUnsupported,
  preRestoreSnapshotFailed,
  restoreFailedRolledBack,
  restoreFailedRollbackError,
  backupCacheDirUnavailable,
  backupCreateFailed,
  databaseUnavailable,
}

class BackupException implements Exception {
  const BackupException(
    this.code, {
    this.backupSchemaVersion,
    this.appSchemaVersion,
    this.detail,
  });

  final BackupErrorCode code;
  final int? backupSchemaVersion;
  final int? appSchemaVersion;
  final String? detail;

  @override
  String toString() {
    final parts = <String>[code.name];
    if (backupSchemaVersion != null) {
      parts.add('backupSchemaVersion=$backupSchemaVersion');
    }
    if (appSchemaVersion != null) {
      parts.add('appSchemaVersion=$appSchemaVersion');
    }
    if (detail != null && detail!.isNotEmpty) {
      parts.add('detail=$detail');
    }
    return 'BackupException(${parts.join(', ')})';
  }
}
