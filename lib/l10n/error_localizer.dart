import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/domain/export/export_exceptions.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_exceptions.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_exceptions.dart';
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
      case ExportErrorCode.openFileFailed:
        return exportErrorOpenFileFailed;
      case ExportErrorCode.openFolderFailed:
        return exportErrorOpenFolderFailed;
      case ExportErrorCode.shareFailed:
        return exportErrorShareFailed;
    }
  }
}
