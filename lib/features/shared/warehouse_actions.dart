import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/edit_dialogs.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:material_ui/material_ui.dart';

/// Resolves the active Warehouse ID from [warehouses], preferring
/// [currentActiveId] if still active, otherwise falling back to the Default
/// Warehouse (or the first active Warehouse). Returns `null` when [warehouses]
/// is empty.
String? resolveActiveWarehouseId(
  List<Warehouse> warehouses,
  String? currentActiveId,
) {
  if (warehouses.isEmpty) return null;
  if (currentActiveId != null &&
      warehouses.any((w) => w.id == currentActiveId)) {
    return currentActiveId;
  }
  return (warehouses.where((w) => w.isDefault == 1).firstOrNull ??
          warehouses.first)
      .id;
}

/// Opens the shared [CreateWarehouseDialog] and returns the created [Warehouse]
/// or `null` if cancelled.
Future<Warehouse?> showCreateWarehouseDialog({
  required BuildContext context,
  required InventoryService inventoryService,
}) {
  return showDialog<Warehouse>(
    context: context,
    builder: (context) => CreateWarehouseDialog(
      inventoryService: inventoryService,
    ),
  );
}

/// Loads the Warehouse deletion impact summary, prompts the user with a
/// localized secondary confirmation dialog, and soft-deletes [warehouse] if
/// confirmed. Returns `true` if deleted, `false` if cancelled.
Future<bool> confirmAndSoftDeleteWarehouse({
  required BuildContext context,
  required InventoryService inventoryService,
  required Warehouse warehouse,
}) async {
  final summary = await inventoryService.getWarehouseDeleteSummary(
    warehouse.id,
  );
  if (!context.mounted) return false;
  final l10n = AppLocalizations.of(context)!;
  final message =
      summary.activeStyleCount > 0 || summary.totalOnHandQuantity > 0
          ? l10n.deleteWarehouseNonEmptyMessage(
              summary.warehouseName,
              summary.activeStyleCount,
              summary.totalOnHandQuantity,
            )
          : l10n.deleteWarehouseEmptyMessage(summary.warehouseName);

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => ConfirmDeleteDialog(
      title: l10n.deleteWarehouseDialogTitle,
      message: message,
    ),
  );
  if (confirmed != true || !context.mounted) return false;

  await inventoryService.softDeleteWarehouse(warehouse.id);
  return true;
}
