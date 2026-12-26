import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/ui/app_toast.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/features/about/about_page.dart';
import 'package:jiumi_inventory/features/backup/backup_restore_page.dart';
import 'package:jiumi_inventory/features/shared/warehouse_actions.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/dialog_components.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/backup/backup_restore_service.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:material_ui/material_ui.dart';

class MobileSettingsPage extends StatefulWidget {
  const MobileSettingsPage({
    super.key,
    required this.inventoryService,
    required this.initialWarehouses,
    required this.storageMode,
    required this.deviceId,
    this.appBuildInfo = AppBuildInfo.current,
    this.schemaVersion = AppDatabase.currentSchemaVersion,
    this.onWarehousesChanged,
    this.backupRestoreService,
    this.updateController,
    this.onBackupRestore,
    this.onAbout,
  });

  final InventoryService inventoryService;
  final List<Warehouse> initialWarehouses;
  final StorageMode storageMode;
  final String deviceId;
  final AppBuildInfo appBuildInfo;
  final int schemaVersion;
  final VoidCallback? onWarehousesChanged;
  final BackupRestoreService? backupRestoreService;
  final UpdateController? updateController;
  final VoidCallback? onBackupRestore;
  final VoidCallback? onAbout;

  @override
  State<MobileSettingsPage> createState() => _MobileSettingsPageState();
}

class _MobileSettingsPageState extends State<MobileSettingsPage> {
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
    widget.onWarehousesChanged?.call();
  }

  Future<void> _addWarehouse() async {
    final created = await showCreateWarehouseDialog(
      context: context,
      inventoryService: widget.inventoryService,
    );
    if (created != null) {
      await _reloadWarehouses();
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      showAppToast(context, l10n.warehouseCreatedSnack(created.name));
    }
  }

  Future<void> _renameWarehouse(Warehouse warehouse) async {
    final renamed = await showDialog<bool>(
      context: context,
      builder: (context) => _MobileRenameWarehouseDialog(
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
      final deleted = await confirmAndSoftDeleteWarehouse(
        context: context,
        inventoryService: widget.inventoryService,
        warehouse: warehouse,
      );
      if (!deleted || !mounted) return;

      await _reloadWarehouses();
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      showAppToast(context, l10n.warehouseDeletedSnack(warehouse.name));
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() => _errorMessage = l10n.localizeInventoryError(error));
    }
  }

  void _handleBackupRestore() {
    if (widget.onBackupRestore != null) {
      widget.onBackupRestore!();
      return;
    }
    openBackupRestorePage(
      context: context,
      backupRestoreService: widget.backupRestoreService,
      isAndroid: true,
      onShowMessage: (message) {
        if (!mounted) return;
        showAppToast(context, message);
      },
    );
  }

  void _handleAbout() {
    if (widget.onAbout != null) {
      widget.onAbout!();
      return;
    }
    openAboutPage(
      context: context,
      appBuildInfo: widget.appBuildInfo,
      schemaVersion: widget.schemaVersion,
      deviceId: widget.deviceId,
      storageMode: widget.storageMode,
      updateController: widget.updateController,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surfaceContainerLowest,
      appBar: AppBar(
        title: Text(l10n.settingsButton),
        leading: IconButton(
          key: const Key('mobile_settings_back_button'),
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(_changed),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            if (_errorMessage != null) ...[
              DialogErrorBanner(message: _errorMessage!),
              const SizedBox(height: 12),
            ],
            _SectionHeader(title: l10n.warehouseSectionTitle),
            const SizedBox(height: 8),
            _SettingsCard(
              child: Column(
                children: [
                  for (var i = 0; i < _warehouses.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 16,
                        endIndent: 16,
                        color:
                            colorScheme.outlineVariant.withValues(alpha: 0.5),
                      ),
                    _WarehouseSettingsRow(
                      warehouse: _warehouses[i],
                      onRename: () => _renameWarehouse(_warehouses[i]),
                      onSetDefault: () => _setDefaultWarehouse(_warehouses[i]),
                      onDelete: _warehouses.length > 1
                          ? () => _deleteWarehouse(_warehouses[i])
                          : null,
                    ),
                  ],
                  Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                  InkWell(
                    key: const Key('mobile_settings_add_warehouse_button'),
                    onTap: _addWarehouse,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.add,
                            size: 20,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            l10n.addWarehouseButton,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _SettingsCard(
              child: ListTile(
                key: const Key('mobile_settings_backup_tile'),
                leading: const Icon(Icons.backup_outlined),
                title: Text(l10n.backupRestoreSectionTitle),
                trailing: const Icon(Icons.chevron_right),
                minTileHeight: 60,
                onTap: _handleBackupRestore,
              ),
            ),
            const SizedBox(height: 20),
            _SectionHeader(title: l10n.aboutSectionTitle),
            const SizedBox(height: 8),
            _SettingsCard(
              child: InkWell(
                key: const Key('mobile_settings_about_card'),
                onTap: _handleAbout,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (widget.updateController != null)
                            ListenableBuilder(
                              listenable: widget.updateController!,
                              builder: (context, _) {
                                final showBadge = widget
                                    .updateController!.hasUnreadUpdateBadge;
                                return Badge(
                                  key: showBadge
                                      ? const Key('mobile_about_update_badge')
                                      : null,
                                  isLabelVisible: showBadge,
                                  smallSize: 8,
                                  child: Icon(
                                    Icons.inventory_2_outlined,
                                    color: colorScheme.primary,
                                    size: 20,
                                  ),
                                );
                              },
                            )
                          else
                            Icon(
                              Icons.inventory_2_outlined,
                              color: colorScheme.primary,
                              size: 20,
                            ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              l10n.appTitle,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            widget.appBuildInfo.formattedVersion,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.chevron_right,
                            color: colorScheme.onSurfaceVariant,
                            size: 20,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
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
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        title,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _WarehouseSettingsRow extends StatelessWidget {
  const _WarehouseSettingsRow({
    required this.warehouse,
    required this.onRename,
    required this.onSetDefault,
    required this.onDelete,
  });

  final Warehouse warehouse;
  final VoidCallback onRename;
  final VoidCallback onSetDefault;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDefault = warehouse.isDefault == 1;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    warehouse.name,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isDefault) ...[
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
          if (!isDefault)
            TextButton(
              key: Key('mobile_settings_set_default_${warehouse.id}'),
              onPressed: onSetDefault,
              child: Text(l10n.setAsDefaultButton),
            ),
          IconButton(
            key: Key('mobile_settings_rename_${warehouse.id}'),
            onPressed: onRename,
            tooltip: l10n.renameWarehouseTooltip,
            icon: const Icon(Icons.edit_outlined, size: 20),
            constraints: const BoxConstraints(
              minWidth: 48,
              minHeight: 48,
            ),
          ),
          IconButton(
            key: Key('mobile_settings_delete_${warehouse.id}'),
            onPressed: onDelete,
            tooltip: l10n.deleteWarehouseTooltip,
            icon: Icon(
              Icons.delete_outline,
              size: 20,
              color: onDelete != null ? colorScheme.error : null,
            ),
            constraints: const BoxConstraints(
              minWidth: 48,
              minHeight: 48,
            ),
          ),
        ],
      ),
    );
  }
}

class _MobileRenameWarehouseDialog extends StatefulWidget {
  const _MobileRenameWarehouseDialog({
    required this.inventoryService,
    required this.warehouse,
  });

  final InventoryService inventoryService;
  final Warehouse warehouse;

  @override
  State<_MobileRenameWarehouseDialog> createState() =>
      _MobileRenameWarehouseDialogState();
}

class _MobileRenameWarehouseDialogState
    extends State<_MobileRenameWarehouseDialog> {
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
      content: Column(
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
            ),
          ),
        ],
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
