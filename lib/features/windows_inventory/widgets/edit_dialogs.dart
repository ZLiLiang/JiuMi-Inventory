import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_exceptions.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:material_ui/material_ui.dart';

class EditStyleDialog extends StatefulWidget {
  const EditStyleDialog({
    super.key,
    required this.inventoryService,
    required this.style,
  });

  final InventoryService inventoryService;
  final Style style;

  @override
  State<EditStyleDialog> createState() => _EditStyleDialogState();
}

class _EditStyleDialogState extends State<EditStyleDialog> {
  late final TextEditingController _itemCodeController;
  late final TextEditingController _noteController;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _itemCodeController = TextEditingController(text: widget.style.itemCode);
    _noteController = TextEditingController(text: widget.style.note ?? '');
  }

  @override
  void dispose() {
    _itemCodeController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      await widget.inventoryService.updateStyle(
        styleId: widget.style.id,
        itemCode: _itemCodeController.text,
        note: _noteController.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on InventoryException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AlertDialog(
      title: Text(l10n.editStyleDialogTitle),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _errorMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onErrorContainer,
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              key: const Key('edit_style_item_code_field'),
              controller: _itemCodeController,
              decoration: InputDecoration(
                labelText: '${l10n.itemCodeLabel} *',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('edit_style_note_field'),
              controller: _noteController,
              decoration: InputDecoration(
                labelText: l10n.noteLabel,
                hintText: l10n.noteHint,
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
          key: const Key('edit_style_save_button'),
          onPressed: _isSaving ? null : _save,
          child: Text(l10n.saveButton),
        ),
      ],
    );
  }
}

class EditSkuDialog extends StatefulWidget {
  const EditSkuDialog({
    super.key,
    required this.inventoryService,
    required this.sku,
  });

  final InventoryService inventoryService;
  final SkusData sku;

  @override
  State<EditSkuDialog> createState() => _EditSkuDialogState();
}

class _EditSkuDialogState extends State<EditSkuDialog> {
  late final TextEditingController _colorController;
  late final TextEditingController _sizeController;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _colorController = TextEditingController(text: widget.sku.color);
    _sizeController = TextEditingController(text: widget.sku.size);
  }

  @override
  void dispose() {
    _colorController.dispose();
    _sizeController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      await widget.inventoryService.updateSku(
        skuId: widget.sku.id,
        color: _colorController.text,
        size: _sizeController.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on InventoryException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AlertDialog(
      title: Text(l10n.editSkuDialogTitle),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _errorMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onErrorContainer,
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              key: const Key('edit_sku_color_field'),
              controller: _colorController,
              decoration: InputDecoration(
                labelText: '${l10n.colorLabel} *',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('edit_sku_size_field'),
              controller: _sizeController,
              decoration: InputDecoration(
                labelText: '${l10n.sizeLabel} *',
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
          key: const Key('edit_sku_save_button'),
          onPressed: _isSaving ? null : _save,
          child: Text(l10n.saveButton),
        ),
      ],
    );
  }
}

class ConfirmDeleteDialog extends StatelessWidget {
  const ConfirmDeleteDialog({
    super.key,
    required this.title,
    required this.message,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 400,
        child: Text(message),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancelButton),
        ),
        FilledButton(
          key: const Key('confirm_delete_button'),
          onPressed: () => Navigator.of(context).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.error,
            foregroundColor: colorScheme.onError,
          ),
          child: Text(l10n.deleteButton),
        ),
      ],
    );
  }
}

class WarehouseSettingsDialog extends StatefulWidget {
  const WarehouseSettingsDialog({
    super.key,
    required this.inventoryService,
    required this.initialWarehouses,
    required this.storageMode,
    required this.deviceId,
  });

  final InventoryService inventoryService;
  final List<Warehouse> initialWarehouses;
  final StorageMode storageMode;
  final String deviceId;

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

  String _storageModeLabel(AppLocalizations l10n) {
    switch (widget.storageMode) {
      case StorageMode.windowsInstalled:
        return l10n.storageModeInstalled;
      case StorageMode.windowsPortable:
        return l10n.storageModePortable;
      case StorageMode.androidPrivate:
        return l10n.storageModeAndroid;
    }
  }

  Future<void> _reloadWarehouses() async {
    final updated = await widget.inventoryService.listWarehouses();
    if (!mounted) return;
    setState(() {
      _warehouses = updated;
      _changed = true;
    });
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
    } on InventoryException catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.message);
    } catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.toString());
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _errorMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onErrorContainer,
                  ),
                ),
              ),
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
                  ],
                ),
              ),
            const Divider(height: 24),
            Text(
              '${l10n.storageModeLabel}：${_storageModeLabel(l10n)}',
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
    } on InventoryException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = error.message;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AlertDialog(
      title: Text(l10n.renameWarehouseDialogTitle),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _errorMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onErrorContainer,
                  ),
                ),
              ),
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
