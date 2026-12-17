import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/dialog_components.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/edit_dialogs.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:material_ui/material_ui.dart';

class WarehouseSettingsDialog extends StatefulWidget {
  const WarehouseSettingsDialog({
    super.key,
    required this.inventoryService,
    required this.initialWarehouses,
    required this.storageMode,
    required this.deviceId,
    this.onOpenBackupRestore,
    this.onOpenAbout,
  });

  final InventoryService inventoryService;
  final List<Warehouse> initialWarehouses;
  final StorageMode storageMode;
  final String deviceId;
  final VoidCallback? onOpenBackupRestore;
  final VoidCallback? onOpenAbout;

  @override
  State<WarehouseSettingsDialog> createState() =>
      _WarehouseSettingsDialogState();
}

class _WarehouseSettingsDialogState extends State<WarehouseSettingsDialog> {
  late List<Warehouse> _warehouses;
  bool _changed = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _warehouses = List<Warehouse>.of(widget.initialWarehouses);
  }

  Future<void> _reloadWarehouses() async {
    final updated = await widget.inventoryService.listWarehouses();
    if (!mounted) return;
    setState(() {
      _warehouses = updated;
      _changed = true;
    });
  }

  Future<void> _addWarehouse() async {
    final created = await showDialog<Warehouse>(
      context: context,
      builder: (context) => CreateWarehouseDialog(
        inventoryService: widget.inventoryService,
      ),
    );
    if (created != null) {
      await _reloadWarehouses();
    }
  }

  Future<void> _renameWarehouse(Warehouse warehouse) async {
    final renamed = await showDialog<bool>(
      context: context,
      builder: (context) => _RenameWarehouseDialog(
        inventoryService: widget.inventoryService,
        warehouse: warehouse,
      ),
    );
    if (renamed == true) {
      await _reloadWarehouses();
    }
  }

  Future<void> _setDefaultWarehouse(Warehouse warehouse) async {
    setState(() => _errorMessage = null);
    try {
      await widget.inventoryService.setDefaultWarehouse(warehouse.id);
      await _reloadWarehouses();
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() => _errorMessage = l10n.localizeInventoryError(error));
    }
  }

  Future<void> _deleteWarehouse(Warehouse warehouse) async {
    setState(() => _errorMessage = null);
    try {
      final summary = await widget.inventoryService.getWarehouseDeleteSummary(
        warehouse.id,
      );
      if (!mounted) return;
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
      if (confirmed != true || !mounted) return;

      await widget.inventoryService.softDeleteWarehouse(warehouse.id);
      await _reloadWarehouses();
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() => _errorMessage = l10n.localizeInventoryError(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AlertDialog(
      title: Text(l10n.settingsDialogTitle),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            if (_errorMessage != null) ...[
              DialogErrorBanner(message: _errorMessage!),
              const SizedBox(height: 12),
            ],
            for (final w in _warehouses)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.7),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              w.name,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (w.isDefault == 1) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.primaryContainer,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                l10n.defaultWarehouseBadge,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colorScheme.onPrimaryContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (w.isDefault != 1)
                      TextButton(
                        key: Key('settings_set_default_${w.id}'),
                        onPressed: () => _setDefaultWarehouse(w),
                        child: Text(l10n.setAsDefaultButton),
                      ),
                    IconButton(
                      key: Key('settings_rename_${w.id}'),
                      onPressed: () => _renameWarehouse(w),
                      tooltip: l10n.renameWarehouseTooltip,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(
                      key: Key('settings_delete_${w.id}'),
                      onPressed: _warehouses.length > 1
                          ? () => _deleteWarehouse(w)
                          : null,
                      tooltip: l10n.deleteWarehouseTooltip,
                      icon: Icon(
                        Icons.delete_outline,
                        size: 18,
                        color:
                            _warehouses.length > 1 ? colorScheme.error : null,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
            OutlinedButton.icon(
              key: const Key('windows_settings_add_warehouse_button'),
              onPressed: _addWarehouse,
              icon: const Icon(Icons.add, size: 18),
              label: Text(l10n.addWarehouseButton),
            ),
            if (widget.onOpenBackupRestore != null) ...[
              const SizedBox(height: 8),
              Material(
                color: colorScheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.7),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  key: const Key('windows_settings_backup_tile'),
                  leading: const Icon(Icons.backup_outlined),
                  title: Text(l10n.backupRestoreSectionTitle),
                  subtitle: Text(l10n.backupRestoreSubtitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: widget.onOpenBackupRestore,
                ),
              ),
            ],
            if (widget.onOpenAbout != null) ...[
              const SizedBox(height: 8),
              Material(
                color: colorScheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.7),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  key: const Key('windows_settings_about_tile'),
                  leading: const Icon(Icons.info_outline),
                  title: Text(l10n.aboutSectionTitle),
                  subtitle: Text(l10n.aboutSubtitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: widget.onOpenAbout,
                ),
              ),
            ],
            const Divider(height: 24),
            Text(
              '${l10n.storageModeLabel}：${l10n.localizeStorageMode(widget.storageMode)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${l10n.deviceIdLabel}：${widget.deviceId}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          key: const Key('settings_close_button'),
          onPressed: () => Navigator.of(context).pop(_changed),
          child: Text(l10n.confirmButton),
        ),
      ],
    );
  }
}

class _RenameWarehouseDialog extends StatefulWidget {
  const _RenameWarehouseDialog({
    required this.inventoryService,
    required this.warehouse,
  });

  final InventoryService inventoryService;
  final Warehouse warehouse;

  @override
  State<_RenameWarehouseDialog> createState() => _RenameWarehouseDialogState();
}

class _RenameWarehouseDialogState extends State<_RenameWarehouseDialog> {
  late final TextEditingController _nameController;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.warehouse.name);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      await widget.inventoryService.renameWarehouse(
        warehouseId: widget.warehouse.id,
        name: _nameController.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() {
        _isSaving = false;
        _errorMessage = l10n.localizeInventoryError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return AlertDialog(
      title: Text(l10n.renameWarehouseDialogTitle),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_errorMessage != null) ...[
              DialogErrorBanner(message: _errorMessage!),
              const SizedBox(height: 12),
            ],
            TextField(
              key: const Key('rename_warehouse_field'),
              controller: _nameController,
              decoration: InputDecoration(
                labelText: '${l10n.warehouseNameLabel} *',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.cancelButton),
        ),
        FilledButton(
          key: const Key('rename_warehouse_save_button'),
          onPressed: _isSaving ? null : _save,
          child: Text(l10n.saveButton),
        ),
      ],
    );
  }
}
