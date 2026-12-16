import 'dart:convert';

import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/domain/backup/backup_exceptions.dart';

/// Canonical constants for `.jmbak` backup containers (ADR 0002).
abstract final class BackupConstants {
  static const String appId = 'com.jiumi.inventory';
  static const int formatVersion = 1;
  static const String defaultAppVersion = AppBuildInfo.currentSemver;
  static const String databaseEntryName = 'database.sqlite';
  static const String manifestEntryName = 'manifest.json';
  static const String fileExtension = 'jmbak';
  static const String mimeType = 'application/octet-stream';
  static const int autoSnapshotRetention = 7;
  static const int preRestoreSnapshotRetention = 3;
  static const Duration backupCacheMaxAge = Duration(hours: 24);
}

enum BackupSnapshotKind { auto, preRestore }

/// Metadata stored inside `.jmbak/manifest.json`.
class BackupManifest {
  const BackupManifest({
    required this.appId,
    required this.formatVersion,
    required this.schemaVersion,
    required this.appVersion,
    required this.createdAtUtc,
    required this.encrypted,
    required this.databaseSha256,
    required this.styleCount,
    required this.skuCount,
    required this.movementCount,
  });

  final String appId;
  final int formatVersion;
  final int schemaVersion;
  final String appVersion;
  final DateTime createdAtUtc;
  final bool encrypted;
  final String databaseSha256;
  final int styleCount;
  final int skuCount;
  final int movementCount;

  Map<String, Object?> toJson() => {
        'app_id': appId,
        'format_version': formatVersion,
        'schema_version': schemaVersion,
        'app_version': appVersion,
        'created_at_utc': createdAtUtc.toUtc().toIso8601String(),
        'encrypted': encrypted,
        'database_sha256': databaseSha256,
        'style_count': styleCount,
        'sku_count': skuCount,
        'movement_count': movementCount,
      };

  String toPrettyJson() => '${const JsonEncoder.withIndent('  ').convert(toJson())}\n';

  factory BackupManifest.fromJson(Map<String, dynamic> json) {
    final appId = json['app_id'];
    final formatVersion = json['format_version'];
    final schemaVersion = json['schema_version'];
    final appVersion = json['app_version'];
    final createdAtRaw = json['created_at_utc'];
    final encrypted = json['encrypted'];
    final databaseSha256 = json['database_sha256'];
    final styleCount = json['style_count'];
    final skuCount = json['sku_count'];
    final movementCount = json['movement_count'];

    if (appId is! String ||
        appId.trim().isEmpty ||
        formatVersion is! int ||
        formatVersion <= 0 ||
        schemaVersion is! int ||
        schemaVersion < 0 ||
        appVersion is! String ||
        appVersion.trim().isEmpty ||
        createdAtRaw is! String ||
        encrypted is! bool ||
        databaseSha256 is! String ||
        databaseSha256.trim().isEmpty ||
        styleCount is! int ||
        styleCount < 0 ||
        skuCount is! int ||
        skuCount < 0 ||
        movementCount is! int ||
        movementCount < 0) {
      throw const BackupException(BackupErrorCode.missingOrInvalidManifest);
    }

    final parsedDate = DateTime.tryParse(createdAtRaw);
    if (parsedDate == null) {
      throw const BackupException(BackupErrorCode.missingOrInvalidManifest);
    }

    return BackupManifest(
      appId: appId,
      formatVersion: formatVersion,
      schemaVersion: schemaVersion,
      appVersion: appVersion,
      createdAtUtc: parsedDate.toUtc(),
      encrypted: encrypted,
      databaseSha256: databaseSha256.toLowerCase(),
      styleCount: styleCount,
      skuCount: skuCount,
      movementCount: movementCount,
    );
  }
}

/// Lightweight summary of the live database used for side-by-side comparison.
class DatabaseSummary {
  const DatabaseSummary({
    required this.styleCount,
    required this.skuCount,
    required this.movementCount,
    required this.totalStyleRows,
    required this.schemaVersion,
    required this.appVersion,
  });

  final int styleCount;
  final int skuCount;
  final int movementCount;

  /// Total rows in `styles` (including soft-deleted rows) used to decide
  /// whether a pre-restore safety snapshot is required.
  final int totalStyleRows;
  final int schemaVersion;
  final String appVersion;

  bool get isNonEmpty => totalStyleRows > 0 || movementCount > 0;
}

/// Metadata for a local `.jmbak` snapshot listed in Settings → Backup & Restore.
class BackupSnapshotEntry {
  const BackupSnapshotEntry({
    required this.filePath,
    required this.fileName,
    required this.kind,
    required this.fileSizeBytes,
    required this.manifest,
  });

  final String filePath;
  final String fileName;
  final BackupSnapshotKind kind;
  final int fileSizeBytes;
  final BackupManifest manifest;
}

/// Result of the five-step pre-restore validation ready for user confirmation.
class BackupValidationResult {
  const BackupValidationResult({
    required this.sourcePath,
    required this.manifest,
    required this.currentSummary,
  });

  final String sourcePath;
  final BackupManifest manifest;
  final DatabaseSummary currentSummary;
}

/// Result of delivering a manual backup file to Windows or Android.
class ManualBackupDeliveryResult {
  const ManualBackupDeliveryResult({
    required this.filePath,
    required this.fileName,
    required this.manifest,
  });

  final String filePath;
  final String fileName;
  final BackupManifest manifest;
}

/// Result of completing an atomic database restore.
class BackupRestoreResult {
  const BackupRestoreResult({
    required this.restoredManifest,
    required this.preRestoreBackupPath,
  });

  final BackupManifest restoredManifest;
  final String? preRestoreBackupPath;
}
