import 'dart:async';
import 'dart:math' as math;

import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/ui/app_toast.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/features/about/about_page.dart';
import 'package:jiumi_inventory/features/backup/backup_restore_page.dart';
import 'package:jiumi_inventory/features/export/export_excel_dialog.dart';
import 'package:jiumi_inventory/features/lan_sync/lan_sync_page.dart';
import 'package:jiumi_inventory/features/shared/warehouse_actions.dart';
import 'package:jiumi_inventory/features/update/update_available_dialog.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/edit_dialogs.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/register_stock_dialog.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/style_group_card.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/warehouse_settings_dialog.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/backup/backup_restore_service.dart';
import 'package:jiumi_inventory/services/export/export_service.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:material_ui/material_ui.dart';

class WindowsInventoryScreen extends StatefulWidget {
  const WindowsInventoryScreen({
    super.key,
    required this.inventoryService,
    required this.storageMode,
    required this.deviceId,
    this.appBuildInfo = AppBuildInfo.current,
    this.schemaVersion = AppDatabase.currentSchemaVersion,
    this.lanSyncService,
    this.exportService,
    this.backupRestoreService,
    this.updateController,
  });

  final InventoryService inventoryService;
  final StorageMode storageMode;
  final String deviceId;
  final AppBuildInfo appBuildInfo;
  final int schemaVersion;
  final LanSyncService? lanSyncService;
  final ExportService? exportService;
  final BackupRestoreService? backupRestoreService;
  final UpdateController? updateController;

  @override
  State<WindowsInventoryScreen> createState() => _WindowsInventoryScreenState();
}

class _WindowsInventoryScreenState extends State<WindowsInventoryScreen> {
  final TextEditingController _searchController = TextEditingController();

  List<Warehouse> _warehouses = const [];
  String? _activeWarehouseId;
  List<StyleDetail> _styles = const [];
  bool _isLoading = true;
  Object? _loadError;
  int _refreshRequestSeq = 0;
  StreamSubscription<LanSyncSummary>? _hostSyncSub;
  bool _isShowingUpdateDialog = false;

  @override
  void initState() {
    super.initState();
    _bindHostSyncStream();
    widget.updateController?.addListener(_handleUpdateControllerChanged);
    _schedulePendingUpdatePrompt();
    _loadInitial();
  }

  @override
  void didUpdateWidget(covariant WindowsInventoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lanSyncService != widget.lanSyncService) {
      _bindHostSyncStream();
    }
    if (oldWidget.updateController != widget.updateController) {
      oldWidget.updateController?.removeListener(_handleUpdateControllerChanged);
      widget.updateController?.addListener(_handleUpdateControllerChanged);
      _schedulePendingUpdatePrompt();
    }
  }

  @override
  void dispose() {
    widget.updateController?.removeListener(_handleUpdateControllerChanged);
    unawaited(_hostSyncSub?.cancel());
    _hostSyncSub = null;
    _searchController.dispose();
    super.dispose();
  }

  void _handleUpdateControllerChanged() {
    if (!mounted) return;
    setState(() {});
    _schedulePendingUpdatePrompt();
  }

  void _schedulePendingUpdatePrompt() {
    final controller = widget.updateController;
    final pending = controller?.pendingPromptRelease;
    if (controller == null || pending == null || _isShowingUpdateDialog) {
      return;
    }
    _isShowingUpdateDialog = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _isShowingUpdateDialog = false;
        return;
      }
      final currentPending = controller.pendingPromptRelease;
      if (currentPending == null) {
        _isShowingUpdateDialog = false;
        return;
      }
      try {
        await showUpdateAvailableDialog(
          context: context,
          controller: controller,
          release: currentPending,
        );
      } finally {
        _isShowingUpdateDialog = false;
      }
    });
  }

  void _bindHostSyncStream() {
    unawaited(_hostSyncSub?.cancel());
    _hostSyncSub = widget.lanSyncService?.onHostSyncCompleted.listen(
      _handleIncomingHostSync,
    );
  }

  void _handleIncomingHostSync(LanSyncSummary summary) {
    if (!mounted || summary.receivedCount <= 0) return;
    unawaited(_applyIncomingHostSync(summary));
  }

  Future<void> _applyIncomingHostSync(LanSyncSummary summary) async {
    final refreshed = await _refreshInventory(reloadWarehouses: true);
    if (!mounted || !refreshed) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final l10n = AppLocalizations.of(context)!;
    final peerName = summary.peerName.trim().isEmpty
        ? l10n.lanSyncDefaultAndroidDeviceName
        : summary.peerName.trim();
    _showSnackBar(l10n.lanSyncIncomingAppliedSnack(peerName));
  }

  Future<void> _loadInitial() async {
    final seq = ++_refreshRequestSeq;
    try {
      final warehouses = await widget.inventoryService.listWarehouses();
      final defaultWarehouse = warehouses.firstWhere(
        (w) => w.isDefault == 1,
        orElse: () => warehouses.first,
      );
      final styles = await widget.inventoryService.listWarehouseInventory(
        warehouseId: defaultWarehouse.id,
        query: _searchController.text,
      );
      if (!mounted || seq != _refreshRequestSeq) return;
      setState(() {
        _warehouses = warehouses;
        _activeWarehouseId = defaultWarehouse.id;
        _styles = styles;
        _isLoading = false;
        _loadError = null;
      });
    } catch (error) {
      if (!mounted || seq != _refreshRequestSeq) return;
      setState(() {
        _isLoading = false;
        _loadError = error;
      });
    }
  }

  Future<bool> _refreshInventory({bool reloadWarehouses = false}) async {
    final activeId = _activeWarehouseId;
    if (activeId == null && !reloadWarehouses) return false;
    final seq = ++_refreshRequestSeq;
    final query = _searchController.text;

    try {
      final warehouses = reloadWarehouses
          ? await widget.inventoryService.listWarehouses()
          : _warehouses;
      final resolvedActiveId = resolveActiveWarehouseId(warehouses, activeId);
      if (resolvedActiveId == null) {
        if (!mounted || seq != _refreshRequestSeq) return false;
        setState(() {
          _warehouses = warehouses;
          _activeWarehouseId = null;
          _styles = const [];
          _isLoading = false;
          _loadError = null;
        });
        return true;
      }

      final styles = await widget.inventoryService.listWarehouseInventory(
        warehouseId: resolvedActiveId,
        query: query,
      );
      if (!mounted || seq != _refreshRequestSeq) return false;
      setState(() {
        _warehouses = warehouses;
        _activeWarehouseId = resolvedActiveId;
        _styles = styles;
        _isLoading = false;
        _loadError = null;
      });
      return true;
    } catch (error) {
      if (!mounted || seq != _refreshRequestSeq) return false;
      _showErrorSnackBar(error);
      return false;
    }
  }

  Future<void> _switchWarehouse(String warehouseId) async {
    if (_activeWarehouseId == warehouseId) return;
    setState(() {
      _activeWarehouseId = warehouseId;
    });
    await _refreshInventory();
  }

  void _onSearchChanged(String _) {
    setState(() {});
    _refreshInventory();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() {});
    _refreshInventory();
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    showAppToast(context, message, isError: isError);
  }

  void _showErrorSnackBar(Object error) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    _showSnackBar(l10n.localizeInventoryError(error), isError: true);
  }

  Future<void> _stepSkuQuantity(SkuWithQuantity skuEntry, int step) async {
    try {
      await widget.inventoryService.stepSkuQuantity(
        skuId: skuEntry.sku.id,
        step: step,
      );
      await _refreshInventory();
    } catch (error) {
      _showErrorSnackBar(error);
    }
  }

  Future<void> _setSkuQuantity(
    SkuWithQuantity skuEntry,
    int targetQuantity,
  ) async {
    try {
      await widget.inventoryService.setSkuQuantity(
        skuId: skuEntry.sku.id,
        targetQuantity: targetQuantity,
      );
      await _refreshInventory();
    } catch (error) {
      _showErrorSnackBar(error);
    }
  }

  Future<void> _openRegisterDialog({
    String? initialItemCode,
    String? initialNote,
  }) async {
    final activeId = _activeWarehouseId;
    if (activeId == null || _warehouses.isEmpty) return;

    RegisterStockResult? lastSaved;
    final outcome = await showDialog<RegisterStockDialogResult>(
      context: context,
      builder: (context) => RegisterStockDialog(
        inventoryService: widget.inventoryService,
        warehouses: _warehouses,
        initialWarehouseId: activeId,
        initialItemCode: initialItemCode,
        initialNote: initialNote,
        onStockSaved: (result) {
          lastSaved = result;
        },
      ),
    );

    if (!mounted) return;
    final anySaved = (outcome?.anySaved ?? false) || lastSaved != null;
    if (!anySaved) return;

    final last = outcome?.lastResult ?? lastSaved;
    if (last != null && last.warehouseId != _activeWarehouseId) {
      setState(() {
        _activeWarehouseId = last.warehouseId;
      });
    }
    await _refreshInventory();

    if (!mounted || last == null || outcome == null || !outcome.savedOnClose) {
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    _showSnackBar(
      last.wasSkuMerged
          ? l10n.mergedQuantitySnack(last.onHandQuantity)
          : l10n.savedStockSnack,
    );
  }

  Future<void> _editStyle(Style style) async {
    final updated = await showDialog<bool>(
      context: context,
      builder: (context) => EditStyleDialog(
        inventoryService: widget.inventoryService,
        style: style,
      ),
    );
    if (updated == true) {
      await _refreshInventory();
    }
  }

  Future<void> _deleteStyle(Style style) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmDeleteDialog(
        title: l10n.deleteStyleDialogTitle,
        message: l10n.deleteStyleDialogMessage(style.itemCode),
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.inventoryService.softDeleteStyle(style.id);
      await _refreshInventory();
    } catch (error) {
      _showErrorSnackBar(error);
    }
  }

  Future<void> _editSku(SkuWithQuantity skuEntry) async {
    final updated = await showDialog<bool>(
      context: context,
      builder: (context) => EditSkuDialog(
        inventoryService: widget.inventoryService,
        sku: skuEntry.sku,
      ),
    );
    if (updated == true) {
      await _refreshInventory();
    }
  }

  Future<void> _deleteSku(Style style, SkuWithQuantity skuEntry) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmDeleteDialog(
        title: l10n.deleteSkuDialogTitle,
        message: l10n.deleteSkuDialogMessage(
          style.itemCode,
          skuEntry.sku.color,
          skuEntry.sku.size,
        ),
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.inventoryService.softDeleteSku(skuEntry.sku.id);
      await _refreshInventory();
    } catch (error) {
      _showErrorSnackBar(error);
    }
  }

  Future<void> _openSettings() async {
    if (_warehouses.isEmpty) return;
    var didMutateWarehouses = false;
    var openBackupAfterClose = false;
    var openAboutAfterClose = false;
    final changed = await showDialog<bool>(
      context: context,
      builder: (context) => WarehouseSettingsDialog(
        inventoryService: widget.inventoryService,
        initialWarehouses: _warehouses,
        storageMode: widget.storageMode,
        deviceId: widget.deviceId,
        onWarehousesChanged: () {
          didMutateWarehouses = true;
        },
        onOpenBackupRestore: widget.backupRestoreService != null
            ? () {
                openBackupAfterClose = true;
                Navigator.of(context).pop(false);
              }
            : null,
        onOpenAbout: () {
          openAboutAfterClose = true;
          Navigator.of(context).pop(false);
        },
        hasUpdateBadge: widget.updateController?.hasUnreadUpdateBadge ?? false,
      ),
    );
    if (!mounted) return;
    if (didMutateWarehouses || changed == true) {
      await _refreshInventory(reloadWarehouses: true);
    }
    if (!mounted) return;
    if (openBackupAfterClose) {
      await openBackupRestorePage(
        context: context,
        backupRestoreService: widget.backupRestoreService,
        isAndroid: false,
        onShowMessage: _showSnackBar,
      );
    } else if (openAboutAfterClose) {
      await openAboutPage(
        context: context,
        appBuildInfo: widget.appBuildInfo,
        schemaVersion: widget.schemaVersion,
        deviceId: widget.deviceId,
        storageMode: widget.storageMode,
        updateController: widget.updateController,
      );
    }
  }

  Future<void> _handleExportExcel() async {
    await openExportExcelFlow(
      context: context,
      exportService: widget.exportService,
      currentWarehouseId: _activeWarehouseId,
      isAndroid: false,
      onShowMessage: _showSnackBar,
    );
  }

  Future<void> _handleLanSync() async {
    await openLanSyncPage(
      context: context,
      lanSyncService: widget.lanSyncService,
      enableQrScanner: false,
      defaultToHostTab: true,
      stopHostOnDispose: false,
      onRefreshInventory: () => _refreshInventory(reloadWarehouses: true),
      onShowMessage: _showSnackBar,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7F6),
      body: Column(
        children: [
          _buildTopBar(context, l10n, theme, colorScheme),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _loadError != null
                    ? Center(
                        child: Text(l10n.localizeInventoryError(_loadError!)),
                      )
                    : _buildBody(context, l10n, theme, colorScheme),
          ),
        ],
      ),
    );
  }

  Future<void> _openAddWarehouseDialog() async {
    final created = await showCreateWarehouseDialog(
      context: context,
      inventoryService: widget.inventoryService,
    );
    if (!mounted || created == null) return;
    setState(() {
      _activeWarehouseId = created.id;
    });
    await _refreshInventory(reloadWarehouses: true);
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    _showSnackBar(l10n.warehouseCreatedSnack(created.name));
  }

  Widget _buildTopBar(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    return Material(
      color: colorScheme.surface,
      elevation: 0,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.7),
            ),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 1060;
            final searchBox = _buildSearchField(l10n, colorScheme);
            final actionButtons = _buildActionButtons(l10n);

            if (isWide) {
              final maxTabsWidth = math.min(constraints.maxWidth * 0.36, 460.0);
              return Row(
                children: [
                  if (_warehouses.isNotEmpty) ...[
                    _buildWarehouseTabs(
                      l10n,
                      colorScheme,
                      maxWidth: maxTabsWidth,
                    ),
                    const SizedBox(width: 16),
                  ],
                  Expanded(child: searchBox),
                  const SizedBox(width: 16),
                  actionButtons,
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_warehouses.isNotEmpty)
                      _buildWarehouseTabs(
                        l10n,
                        colorScheme,
                        maxWidth: constraints.maxWidth,
                      ),
                    actionButtons,
                  ],
                ),
                const SizedBox(height: 10),
                searchBox,
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildWarehouseTabs(
    AppLocalizations l10n,
    ColorScheme colorScheme, {
    required double maxWidth,
  }) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color:
                    colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: SingleChildScrollView(
                key: const Key('windows_warehouse_tabs_scroll'),
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final warehouse in _warehouses)
                      _WarehouseTabButton(
                        warehouse: warehouse,
                        isSelected: warehouse.id == _activeWarehouseId,
                        onTap: () => _switchWarehouse(warehouse.id),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          OutlinedButton.icon(
            key: const Key('top_add_warehouse_button'),
            onPressed: _openAddWarehouseDialog,
            icon: const Icon(Icons.add, size: 16),
            label: Text(l10n.addWarehouseButton),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 8,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField(AppLocalizations l10n, ColorScheme colorScheme) {
    final hasQuery = _searchController.text.isNotEmpty;
    return SizedBox(
      height: 40,
      child: TextField(
        key: const Key('desktop_search_field'),
        controller: _searchController,
        onChanged: _onSearchChanged,
        decoration: InputDecoration(
          hintText: l10n.searchHint,
          prefixIcon: const Icon(Icons.search, size: 18),
          suffixIcon: hasQuery
              ? IconButton(
                  key: const Key('desktop_search_clear'),
                  onPressed: _clearSearch,
                  tooltip: l10n.clearSearchTooltip,
                  icon: const Icon(Icons.close, size: 18),
                )
              : null,
          filled: true,
          fillColor: colorScheme.surfaceContainerLow,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 8,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.8),
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.8),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionButtons(AppLocalizations l10n) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton.icon(
          key: const Key('top_register_button'),
          onPressed: _openRegisterDialog,
          icon: const Icon(Icons.add, size: 18),
          label: Text(l10n.registerStockButton),
        ),
        OutlinedButton.icon(
          key: const Key('top_export_button'),
          onPressed: _handleExportExcel,
          icon: const Icon(Icons.table_view_outlined, size: 18),
          label: Text(l10n.exportExcelButton),
        ),
        OutlinedButton.icon(
          key: const Key('top_lan_sync_button'),
          onPressed: _handleLanSync,
          icon: const Icon(Icons.sync_alt, size: 18),
          label: Text(l10n.lanSyncButton),
        ),
        OutlinedButton.icon(
          key: const Key('top_settings_button'),
          onPressed: _openSettings,
          icon: Badge(
            key: (widget.updateController?.hasUnreadUpdateBadge ?? false)
                ? const Key('windows_settings_update_badge')
                : null,
            isLabelVisible:
                widget.updateController?.hasUnreadUpdateBadge ?? false,
            smallSize: 8,
            child: const Icon(Icons.settings_outlined, size: 18),
          ),
          label: Text(l10n.settingsButton),
        ),
      ],
    );
  }

  Future<void> _handleReorderStyle(int oldIndex, int newIndex) async {
    if (_searchController.text.trim().isNotEmpty) return;
    if (oldIndex == newIndex ||
        oldIndex < 0 ||
        oldIndex >= _styles.length ||
        newIndex < 0 ||
        newIndex >= _styles.length) {
      return;
    }
    final warehouseId = _activeWarehouseId;
    if (warehouseId == null) return;

    setState(() {
      final moved = _styles.removeAt(oldIndex);
      _styles.insert(newIndex, moved);
    });

    try {
      await widget.inventoryService.reorderStyles(
        warehouseId: warehouseId,
        oldIndex: oldIndex,
        newIndex: newIndex,
      );
      await _refreshInventory();
    } catch (error) {
      _showErrorSnackBar(error);
      await _refreshInventory();
    }
  }

  Widget _buildBody(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final hasQuery = _searchController.text.trim().isNotEmpty;

    if (_styles.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  hasQuery ? Icons.search_off_rounded : Icons.inventory_2_outlined,
                  size: 52,
                  color: colorScheme.outline,
                ),
                const SizedBox(height: 14),
                Text(
                  hasQuery ? l10n.emptySearchTitle : l10n.emptyInventoryTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                if (hasQuery)
                  OutlinedButton.icon(
                    onPressed: _clearSearch,
                    icon: const Icon(Icons.clear, size: 18),
                    label: Text(l10n.clearSearchButton),
                  )
                else
                  FilledButton.icon(
                    key: const Key('empty_register_first_button'),
                    onPressed: _openRegisterDialog,
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(l10n.registerFirstStockButton),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    final totalQuantity = _styles.fold<int>(
      0,
      (sum, detail) => sum + detail.totalQuantity,
    );

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080),
        child: hasQuery
            ? ListView.separated(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                itemCount: _styles.length + 1,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return _buildSummaryHeader(
                      l10n,
                      theme,
                      colorScheme,
                      totalQuantity,
                    );
                  }

                  final detail = _styles[index - 1];
                  return _buildStyleCard(detail);
                },
              )
            : ReorderableListView.builder(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                buildDefaultDragHandles: false,
                onReorderItem: _handleReorderStyle,
                proxyDecorator: (child, index, animation) {
                  return Material(
                    elevation: 4,
                    borderRadius: BorderRadius.circular(14),
                    color: Colors.transparent,
                    child: child,
                  );
                },
                header: _buildSummaryHeader(
                  l10n,
                  theme,
                  colorScheme,
                  totalQuantity,
                  bottomPadding: 12,
                ),
                itemCount: _styles.length,
                itemBuilder: (context, index) {
                  final detail = _styles[index];
                  return Padding(
                    key: ValueKey(detail.style.id),
                    padding: EdgeInsets.only(
                      bottom: index == _styles.length - 1 ? 0 : 12,
                    ),
                    child: _buildStyleCard(
                      detail,
                      dragHandle: ReorderableDragStartListener(
                        index: index,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.grab,
                          child: Padding(
                            key: Key('style_drag_handle_${detail.style.id}'),
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              Icons.drag_handle,
                              size: 20,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _buildSummaryHeader(
    AppLocalizations l10n,
    ThemeData theme,
    ColorScheme colorScheme,
    int totalQuantity, {
    double bottomPadding = 0,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4, 0, 4, bottomPadding),
      child: Text(
        l10n.warehouseSummaryLabel(_styles.length, totalQuantity),
        style: theme.textTheme.bodySmall?.copyWith(
          color: colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _buildStyleCard(StyleDetail detail, {Widget? dragHandle}) {
    return StyleGroupCard(
      detail: detail,
      dragHandle: dragHandle,
      onAddToStyle: () => _openRegisterDialog(
        initialItemCode: detail.style.itemCode,
        initialNote: detail.style.note,
      ),
      onEditStyle: () => _editStyle(detail.style),
      onDeleteStyle: () => _deleteStyle(detail.style),
      onStepSkuQuantity: _stepSkuQuantity,
      onSetSkuQuantity: _setSkuQuantity,
      onEditSku: _editSku,
      onDeleteSku: (skuEntry) => _deleteSku(detail.style, skuEntry),
    );
  }
}

class _WarehouseTabButton extends StatelessWidget {
  const _WarehouseTabButton({
    required this.warehouse,
    required this.isSelected,
    required this.onTap,
  });

  final Warehouse warehouse;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return InkWell(
      key: Key('warehouse_tab_${warehouse.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? colorScheme.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Text(
          warehouse.name,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
