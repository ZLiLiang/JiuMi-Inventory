import 'package:jiumi_inventory/core/bootstrap/migration_guard.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/domain/backup/backup_exceptions.dart';
import 'package:jiumi_inventory/domain/export/export_exceptions.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_exceptions.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_exceptions.dart';
import 'package:jiumi_inventory/domain/update/update_exceptions.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';

/// Maps typed [StorageBootstrapException], [InventoryException], and
/// [StorageMode] values to localized UI strings sourced from ARB resources.
extension AppErrorLocalizer on AppLocalizations {
  String localizeStorageMode(StorageMode mode) {
    switch (mode) {
      case StorageMode.windowsInstalled:
        return storageModeInstalled;
      case StorageMode.windowsPortable:
        return storageModePortable;
      case StorageMode.androidPrivate:
        return storageModeAndroid;
      case StorageMode.iosPrivate:
        return storageModeIos;
    }
  }

  String localizeAboutStorageMode(StorageMode mode) {
    switch (mode) {
      case StorageMode.windowsInstalled:
        return aboutStorageModeWindowsInstalled;
      case StorageMode.windowsPortable:
        return aboutStorageModeWindowsPortable;
      case StorageMode.androidPrivate:
        return aboutStorageModeAndroidPrivate;
      case StorageMode.iosPrivate:
        return aboutStorageModeIosPrivate;
    }
  }

  String localizeAboutOfflineUpgradeBody(StorageMode mode) {
    switch (mode) {
      case StorageMode.windowsInstalled:
        return aboutOfflineUpgradeBodyWindowsInstalled;
      case StorageMode.windowsPortable:
        return aboutOfflineUpgradeBodyWindowsPortable;
      case StorageMode.androidPrivate:
        return aboutOfflineUpgradeBodyAndroid;
      case StorageMode.iosPrivate:
        return aboutOfflineUpgradeBodyIos;
    }
  }

  String localizeMigrationBlockReason(MigrationBlockedException error) {
    switch (error.reason) {
      case MigrationBlockReason.downgradeUnsupported:
        return migrationDowngradeDescription(
          error.databaseSchemaVersion,
          error.appSchemaVersion,
        );
      case MigrationBlockReason.preMigrationSnapshotFailed:
        return migrationReasonSnapshotFailed;
      case MigrationBlockReason.migrationExecutionFailed:
        return migrationReasonExecutionFailed;
      case MigrationBlockReason.integrityCheckFailed:
        return migrationReasonIntegrityFailed;
    }
  }

  String localizeBootstrapError(Object error) {
    if (error is! StorageBootstrapException) {
      return error.toString();
    }
    switch (error.code) {
      case StorageBootstrapErrorCode.unsupportedPlatform:
        return bootstrapErrorUnsupportedPlatform;
      case StorageBootstrapErrorCode.portableDirCreateFailed:
        return bootstrapErrorPortableDirCreateFailed(
          error.path ?? '',
          error.detail ?? '',
        );
      case StorageBootstrapErrorCode.portableDirNotWritable:
        return bootstrapErrorPortableDirNotWritable(error.path ?? '');
      case StorageBootstrapErrorCode.localAppDataUnavailable:
        return bootstrapErrorLocalAppDataUnavailable;
      case StorageBootstrapErrorCode.androidStorageUnavailable:
        return bootstrapErrorAndroidStorageUnavailable;
      case StorageBootstrapErrorCode.iosStorageUnavailable:
        return bootstrapErrorIosStorageUnavailable;
      case StorageBootstrapErrorCode.layoutDirInitFailed:
        return bootstrapErrorLayoutDirInitFailed(
          error.path ?? '',
          error.detail ?? '',
        );
    }
  }

  String localizeInventoryError(Object error) {
    if (error is! InventoryException) {
      return error.toString();
    }
    switch (error.code) {
      case InventoryErrorCode.itemCodeRequired:
        return inventoryErrorItemCodeRequired;
      case InventoryErrorCode.colorRequired:
        return inventoryErrorColorRequired;
      case InventoryErrorCode.sizeRequired:
        return inventoryErrorSizeRequired;
      case InventoryErrorCode.negativeQuantity:
        return inventoryErrorNegativeQuantity;
      case InventoryErrorCode.warehouseNameRequired:
        return inventoryErrorWarehouseNameRequired;
      case InventoryErrorCode.warehouseNotFound:
        return inventoryErrorWarehouseNotFound;
      case InventoryErrorCode.defaultWarehouseNotFound:
        return inventoryErrorDefaultWarehouseNotFound;
      case InventoryErrorCode.styleNotFound:
        return inventoryErrorStyleNotFound;
      case InventoryErrorCode.skuNotFound:
        return inventoryErrorSkuNotFound;
      case InventoryErrorCode.skuParentStyleNotFound:
        return inventoryErrorSkuParentStyleNotFound;
      case InventoryErrorCode.styleDeletedConflict:
        return inventoryErrorStyleDeletedConflict(error.itemCode ?? '');
      case InventoryErrorCode.styleAlreadyExists:
        return inventoryErrorStyleAlreadyExists(error.itemCode ?? '');
      case InventoryErrorCode.skuDeletedConflict:
        return inventoryErrorSkuDeletedConflict(
          error.color ?? '',
          error.size ?? '',
        );
      case InventoryErrorCode.skuAlreadyExists:
        return inventoryErrorSkuAlreadyExists(
          error.color ?? '',
          error.size ?? '',
        );
      case InventoryErrorCode.warehouseNameConflict:
        return inventoryErrorWarehouseNameConflict(error.warehouseName ?? '');
      case InventoryErrorCode.cannotDeleteLastWarehouse:
        return inventoryErrorCannotDeleteLastWarehouse;
    }
  }

  String localizeLanSyncError(Object error) {
    if (error is! LanSyncException) {
      return error.toString();
    }
    switch (error.code) {
      case LanSyncErrorCode.invalidQrPayload:
        return lanSyncErrorInvalidQr;
      case LanSyncErrorCode.invalidHostOrPort:
        return lanSyncErrorInvalidHostOrPort;
      case LanSyncErrorCode.invalidPairCode:
        return lanSyncErrorInvalidPairCode;
      case LanSyncErrorCode.nonPrivateNetwork:
        return lanSyncErrorNonPrivateNetwork;
      case LanSyncErrorCode.unauthorized:
        return lanSyncErrorUnauthorized;
      case LanSyncErrorCode.schemaVersionMismatch:
        return lanSyncErrorSchemaMismatch(
          error.localSchemaVersion ?? 0,
          error.remoteSchemaVersion ?? 0,
        );
      case LanSyncErrorCode.serverUnavailable:
        return lanSyncErrorServerUnavailable;
      case LanSyncErrorCode.protocolError:
        return lanSyncErrorProtocol;
      case LanSyncErrorCode.localNetworkUnavailable:
        return lanSyncErrorLocalNetworkUnavailable;
      case LanSyncErrorCode.restoreConflictGuardActive:
        return lanSyncErrorRestoreConflictGuard;
    }
  }

  String localizeExportError(Object error) {
    if (error is! ExportException) {
      return error.toString();
    }
    switch (error.code) {
      case ExportErrorCode.noDataToExport:
        return exportErrorNoData;
      case ExportErrorCode.warehouseNotFound:
        return exportErrorWarehouseNotFound;
      case ExportErrorCode.workbookEncodeFailed:
        return exportErrorEncodeFailed;
      case ExportErrorCode.exportCacheDirUnavailable:
        return exportErrorCacheDirUnavailable;
    }
  }

  String localizeBackupError(Object error) {
    if (error is! BackupException) {
      return error.toString();
    }
    switch (error.code) {
      case BackupErrorCode.invalidZipArchive:
        return backupErrorInvalidZip;
      case BackupErrorCode.missingOrInvalidManifest:
        return backupErrorMissingManifest;
      case BackupErrorCode.encryptedBackupNotSupported:
        return backupErrorEncryptedUnsupported;
      case BackupErrorCode.appIdMismatch:
        return backupErrorAppIdMismatch;
      case BackupErrorCode.missingDatabaseEntry:
        return backupErrorMissingDatabase;
      case BackupErrorCode.checksumMismatch:
        return backupErrorChecksumMismatch;
      case BackupErrorCode.corruptedDatabase:
        return backupErrorCorruptedDatabase;
      case BackupErrorCode.missingSchemaOrTriggers:
        return backupErrorMissingSchema;
      case BackupErrorCode.newerSchemaVersionUnsupported:
        return backupErrorNewerSchema(
          error.backupSchemaVersion ?? 0,
          error.appSchemaVersion ?? 0,
        );
      case BackupErrorCode.preRestoreSnapshotFailed:
        return backupErrorPreRestoreFailed;
      case BackupErrorCode.restoreFailedRolledBack:
        return backupErrorRestoreRolledBack;
      case BackupErrorCode.restoreFailedRollbackError:
        return backupErrorRestoreRollbackFailed;
      case BackupErrorCode.backupCacheDirUnavailable:
        return backupErrorCacheDirUnavailable;
      case BackupErrorCode.backupCreateFailed:
        return backupErrorCreateFailed;
      case BackupErrorCode.databaseUnavailable:
        return backupErrorDatabaseUnavailable;
    }
  }

  String localizeUpdateError(Object error) {
    if (error is! UpdateException) {
      return updateErrorNetwork;
    }
    switch (error.code) {
      case UpdateErrorCode.networkError:
        return updateErrorNetwork;
      case UpdateErrorCode.httpError:
        return updateErrorHttp(error.statusCode ?? 0);
      case UpdateErrorCode.invalidResponse:
        return updateErrorInvalidResponse;
      case UpdateErrorCode.openBrowserFailed:
        return updateErrorOpenBrowserFailed;
      case UpdateErrorCode.downloadCancelled:
        return updateErrorDownloadCancelled;
      case UpdateErrorCode.checksumMissing:
        return updateErrorChecksumMissing;
      case UpdateErrorCode.checksumMismatch:
        return updateErrorChecksumMismatch;
      case UpdateErrorCode.storageError:
        return updateErrorStorage;
      case UpdateErrorCode.installFailed:
        return updateErrorInstallFailed;
    }
  }
}
