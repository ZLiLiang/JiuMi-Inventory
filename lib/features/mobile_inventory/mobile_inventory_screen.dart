import 'dart:async';

import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/core/theme/app_tokens.dart';
import 'package:jiumi_inventory/core/ui/app_toast.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_exceptions.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/features/export/export_excel_dialog.dart';
import 'package:jiumi_inventory/features/lan_sync/lan_sync_page.dart';
import 'package:jiumi_inventory/features/lan_sync/widgets/lan_sync_restore_conflict_dialog.dart';
import 'package:jiumi_inventory/features/mobile_inventory/mobile_settings_page.dart';
import 'package:jiumi_inventory/features/mobile_inventory/register_stock_page.dart';
import 'package:jiumi_inventory/features/mobile_inventory/widgets/mobile_jiggle_card.dart';
import 'package:jiumi_inventory/features/mobile_inventory/widgets/mobile_style_card.dart';
import 'package:jiumi_inventory/features/mobile_inventory/widgets/warehouse_switcher_sheet.dart';
import 'package:jiumi_inventory/features/shared/warehouse_actions.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/edit_dialogs.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/backup/backup_restore_service.dart';
import 'package:jiumi_inventory/services/export/export_service.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_foreground_watcher.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:material_ui/material_ui.dart';

enum _MobileMoreAction { lanSyncManagement, exportExcel, settings }

class MobileInventoryScreen extends StatefulWidget {
  const MobileInventoryScreen({
    super.key,
    required this.inventoryService,
    required this.storageMode,
    required this.deviceId,
    this.appBuildInfo = AppBuildInfo.current,
    this.schemaVersion = AppDatabase.currentSchemaVersion,
    this.clock = const SystemClock(),
    this.lanSyncService,
    this.lanSyncQrScannerOverride,
    this.exportService,
    this.backupRestoreService,
    this.updateController,
    this.onLanSync,
    this.onExportExcel,
    this.onBackupRestore,
    this.onAbout,
  });

  final InventoryService inventoryService;
  final StorageMode storageMode;
  final String deviceId;
  final AppBuildInfo appBuildInfo;
  final int schemaVersion;
  final Clock clock;
  final LanSyncService? lanSyncService;
  final Future<String?> Function(BuildContext context)? lanSyncQrScannerOverride;
  final ExportService? exportService;
  final BackupRestoreService? backupRestoreService;
  final UpdateController? updateController;
  final VoidCallback? onLanSync;
  final VoidCallback? onExportExcel;
  final VoidCallback? onBackupRestore;
  final VoidCallback? onAbout;

  @override
  State<MobileInventoryScreen> createState() => _MobileInventoryScreenState();
}

class _MobileInventoryScreenState extends State<MobileInventoryScreen>
    with WidgetsBindingObserver {
  static const Duration _autoSyncCooldown = Duration(seconds: 5);
  static const double _jigglePhaseStride = 0.31;

  final TextEditingController _searchController = TextEditingController();

  List<Warehouse> _warehouses = const [];
  String? _activeWarehouseId;
  List<StyleDetail> _styles = const [];
  bool _isLoading = true;
  Object? _loadError;
  int _refreshRequestSeq = 0;
  bool _isManageMode = false;
  bool _isQuickSyncing = false;
  bool _isSyncInFlight = false;
  final Set<String> _focusedSkuIds = <String>{};
  ModalRoute<dynamic>? _modalRoute;
  bool _isCurrentRoute = true;
  bool _flushScheduled = false;
  bool _isForeground = true;
  bool _hasPendingSseSync = false;
  DateTime? _lastAutoSyncAt;
  LanSyncForegroundWatcher? _foregroundSseWatcher;
  SyncRestoreConflictGuard? _restoreConflictGuard;
  StreamSubscription<SyncRestoreConflictGuard?>? _restoreGuardSub;

  bool get _isBusyForAutoSync {
    if (_focusedSkuIds.isNotEmpty) return true;
    if (_isManageMode) return true;
    final isCurrent = _modalRoute?.isCurrent ?? _isCurrentRoute;
    if (!isCurrent) return true;
    return false;
  }

  void _scheduleFlushPendingSseSync() {
    if (_flushScheduled) return;
    _flushScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _flushScheduled = false;
      _flushPendingSseSyncIfIdle();
    });
  }

  void _flushPendingSseSyncIfIdle() {
    if (!mounted ||
        !_isForeground ||
        !_hasPendingSseSync ||
        _isSyncInFlight ||
        _isBusyForAutoSync ||
        _restoreConflictGuard != null) {
      return;
    }
    _hasPendingSseSync = false;
    unawaited(_runSilentAutoSync(bypassCooldown: true));
  }

  void _handleSkuQuantityFocusChanged(String skuId, bool hasFocus) {
    if (hasFocus) {
      _focusedSkuIds.add(skuId);
      return;
    }
    _focusedSkuIds.remove(skuId);
    _flushPendingSseSyncIfIdle();
  }

  bool _exitManageModeIfNeeded({bool flush = true}) {
    if (!_isManageMode) return false;
    setState(() {
      _isManageMode = false;
    });
    if (flush) {
      _flushPendingSseSyncIfIdle();
    }
    return true;
  }

  Future<void> _switchActiveWarehouse(
    String nextWarehouseId, {
    bool reloadWarehouses = false,
  }) async {
    final exitedManageMode = _exitManageModeIfNeeded(flush: false);
    setState(() {
      _activeWarehouseId = nextWarehouseId;
    });
    await _refreshInventory(reloadWarehouses: reloadWarehouses);
    if (exitedManageMode) {
      _flushPendingSseSyncIfIdle();
    }
  }

  void _toggleManageMode() {
    if (_isManageMode) {
      _exitManageModeIfNeeded();
      return;
    }
    setState(() {
      _isManageMode = true;
    });
  }

  void _configureForegroundSseWatcher({bool startIfForeground = false}) {
    _foregroundSseWatcher?.dispose();
    _foregroundSseWatcher = null;
    unawaited(_restoreGuardSub?.cancel());
    _restoreGuardSub = null;
    final service = widget.lanSyncService;
    if (service == null) return;
    _restoreGuardSub = service.onRestoreConflictGuardChanged.listen(
      _handleRestoreConflictGuardChanged,
    );
    _foregroundSseWatcher = LanSyncForegroundWatcher(
      lanSyncService: service,
      onRemoteChangeDetected: _handleRemoteSseChange,
    );
    if (startIfForeground && _isForeground && _restoreConflictGuard == null) {
      _foregroundSseWatcher!.start();
    }
  }

  void _handleRestoreConflictGuardChanged(SyncRestoreConflictGuard? guard) {
    if (!mounted) return;
    if (_restoreConflictGuard == guard) return;
    setState(() {
      _restoreConflictGuard = guard;
    });
    if (guard != null) {
      _hasPendingSseSync = false;
    } else if (_isForeground && !_isLoading) {
      _foregroundSseWatcher?.start();
    }
  }

  void _handleRemoteSseChange(int _) {
    if (!mounted || !_isForeground || _restoreConflictGuard != null) return;
    if (_isSyncInFlight || _isBusyForAutoSync) {
      _hasPendingSseSync = true;
      return;
    }
    unawaited(_runSilentAutoSync(bypassCooldown: true));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.updateController?.addListener(_handleUpdateControllerChanged);
    _configureForegroundSseWatcher();
    _loadInitial();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    final isCurrent = route?.isCurrent ?? true;
    final wasCurrent = _isCurrentRoute;
    _modalRoute = route;
    _isCurrentRoute = isCurrent;
    if (!wasCurrent && isCurrent && _hasPendingSseSync) {
      _scheduleFlushPendingSseSync();
    }
  }

  @override
  void didUpdateWidget(covariant MobileInventoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.updateController != widget.updateController) {
      oldWidget.updateController?.removeListener(_handleUpdateControllerChanged);
      widget.updateController?.addListener(_handleUpdateControllerChanged);
    }
    if (oldWidget.lanSyncService != widget.lanSyncService) {
      _configureForegroundSseWatcher(startIfForeground: !_isLoading);
    }
  }

  @override
  void dispose() {
    _foregroundSseWatcher?.dispose();
    _foregroundSseWatcher = null;
    unawaited(_restoreGuardSub?.cancel());
    _restoreGuardSub = null;
    widget.updateController?.removeListener(_handleUpdateControllerChanged);
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  void _handleUpdateControllerChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _isForeground = true;
        if (_restoreConflictGuard == null) {
          unawaited(_runSilentAutoSync());
          _foregroundSseWatcher?.start();
        }
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _isForeground = false;
        _hasPendingSseSync = false;
        _foregroundSseWatcher?.stop();
      case AppLifecycleState.inactive:
        break;
    }
  }

  Warehouse? get _activeWarehouse {
    for (final w in _warehouses) {
      if (w.id == _activeWarehouseId) return w;
    }
    return _warehouses.isNotEmpty ? _warehouses.first : null;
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
      unawaited(_initializeLanSyncState());
    } catch (error) {
      if (!mounted || seq != _refreshRequestSeq) return;
      setState(() {
        _isLoading = false;
        _loadError = error;
      });
    }
  }

  Future<void> _initializeLanSyncState() async {
    final service = widget.lanSyncService;
    if (service == null) return;
    SyncRestoreConflictGuard? persistedGuard;
    try {
      persistedGuard = await service.getRestoreConflictGuard();
    } catch (_) {
      persistedGuard = null;
    }
    if (!mounted) return;
    if (persistedGuard != null) {
      _handleRestoreConflictGuardChanged(persistedGuard);
      return;
    }
    if (_restoreConflictGuard != null) return;
    unawaited(_runSilentAutoSync());
    if (_isForeground) {
      _foregroundSseWatcher?.start();
    }
  }

  Future<bool> _refreshInventory({
    bool reloadWarehouses = false,
    bool suppressErrors = false,
  }) async {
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
        final warehouseChanged = _activeWarehouseId != null;
        setState(() {
          _warehouses = warehouses;
          _activeWarehouseId = null;
          _styles = const [];
          _isLoading = false;
          _loadError = null;
        });
        if (warehouseChanged) {
          _exitManageModeIfNeeded();
        }
        return true;
      }

      final styles = await widget.inventoryService.listWarehouseInventory(
        warehouseId: resolvedActiveId,
        query: query,
      );
      if (!mounted || seq != _refreshRequestSeq) return false;
      final warehouseChanged = resolvedActiveId != _activeWarehouseId;
      setState(() {
        _warehouses = warehouses;
        _activeWarehouseId = resolvedActiveId;
        _styles = styles;
        _isLoading = false;
        _loadError = null;
      });
      if (warehouseChanged) {
        _exitManageModeIfNeeded();
      }
      return true;
    } catch (error) {
      if (!mounted || seq != _refreshRequestSeq) return false;
      if (!suppressErrors) {
        _showErrorSnackBar(error);
      }
      return false;
    }
  }

  Future<void> _openWarehouseSwitcher() async {
    if (_warehouses.isEmpty) return;
    final result = await showModalBottomSheet<WarehouseSwitcherResult>(
      context: context,
      isScrollControlled: true,
      builder: (context) => WarehouseSwitcherSheet(
        warehouses: _warehouses,
        activeWarehouseId: _activeWarehouseId,
      ),
    );
    if (!mounted || result == null) {
      return;
    }
    switch (result) {
      case CreateWarehouse():
        await _openAddWarehouseDialog();
      case SelectWarehouse(:final warehouseId):
        if (warehouseId == _activeWarehouseId) {
          return;
        }
        await _switchActiveWarehouse(warehouseId);
    }
  }

  Future<void> _openAddWarehouseDialog() async {
    final created = await showCreateWarehouseDialog(
      context: context,
      inventoryService: widget.inventoryService,
    );
    if (!mounted || created == null) return;
    await _switchActiveWarehouse(created.id, reloadWarehouses: true);
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    _showSnackBar(l10n.warehouseCreatedSnack(created.name));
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

  Future<void> _openLanSyncManagement() async {
    await openLanSyncPage(
      context: context,
      lanSyncService: widget.lanSyncService,
      enableQrScanner: true,
      scanQrOverride: widget.lanSyncQrScannerOverride,
      onRefreshInventory: () => _refreshInventory(reloadWarehouses: true),
      onShowMessage: _showSnackBar,
    );
  }

  Future<void> _openRestoreConflictDialog() async {
    final service = widget.lanSyncService;
    if (service == null || !mounted) return;

    final guard =
        _restoreConflictGuard ?? await service.getRestoreConflictGuard();
    if (!mounted || guard == null) return;

    final peers = await service.listRememberedPeers();
    if (!mounted) return;
    if (peers.isEmpty) {
      await _openLanSyncManagement();
      return;
    }

    final targetPeer = peers.firstWhere(
      (p) => p.peerDeviceId == guard.peerDeviceId,
      orElse: () => peers.first,
    );

    final navigator = Navigator.of(context);
    final l10n = AppLocalizations.of(context)!;
    final backupRestoreService = widget.backupRestoreService;

    final resolution = await showDialog<LanSyncRestoreConflictResolution>(
      context: context,
      barrierDismissible: false,
      builder: (context) => LanSyncRestoreConflictDialog(
        guard: guard,
        onOverwriteFromHost: backupRestoreService != null
            ? () async {
                await service.resolveRestoreConflictWithHostOverwrite(
                  peer: targetPeer,
                  backupRestoreService: backupRestoreService,
                );
                return true;
              }
            : null,
        onBidirectionalMerge: () =>
            service.resolveRestoreConflictWithBidirectionalMerge(targetPeer),
        onOpenBackupRestore:
            widget.onBackupRestore ??
                (backupRestoreService != null
                    ? () {
                        unawaited(_openSettingsPage());
                      }
                    : null),
      ),
    );
    if (resolution == null) return;

    switch (resolution) {
      case LanSyncRestoreConflictMerged(:final summary):
        if (!mounted) return;
        setState(() {
          _restoreConflictGuard = null;
        });
        await _refreshInventory(reloadWarehouses: true);
        if (!mounted) return;
        _showSnackBar(
          l10n.lanSyncCompletedSnack(summary.sentCount, summary.receivedCount),
        );
        if (_isForeground) {
          _foregroundSseWatcher?.start();
        }
      case LanSyncRestoreConflictOverwritten():
        if (mounted) {
          setState(() {
            _restoreConflictGuard = null;
          });
          await _refreshInventory(reloadWarehouses: true);
          if (!mounted) return;
          _showSnackBar(l10n.lanSyncRestoreConflictOverwriteSuccessSnack);
          if (_isForeground) {
            _foregroundSseWatcher?.start();
          }
        } else if (navigator.mounted) {
          showAppToast(
            navigator.context,
            l10n.lanSyncRestoreConflictOverwriteSuccessSnack,
          );
        }
    }
  }

  Future<void> _runSilentAutoSync({bool bypassCooldown = false}) async {
    final service = widget.lanSyncService;
    if (service == null ||
        _isSyncInFlight ||
        _restoreConflictGuard != null ||
        !mounted) {
      return;
    }

    if (!bypassCooldown) {
      final now = widget.clock.nowUtc();
      final lastAttempt = _lastAutoSyncAt;
      if (lastAttempt != null &&
          now.difference(lastAttempt) < _autoSyncCooldown) {
        return;
      }
    }

    _isSyncInFlight = true;
    var attemptedPeerSync = false;
    try {
      final activeGuard = await service.getRestoreConflictGuard();
      if (!mounted) return;
      if (activeGuard != null) {
        _handleRestoreConflictGuardChanged(activeGuard);
        return;
      }

      final peers = await service.listRememberedPeers();
      if (!mounted || peers.isEmpty) return;

      attemptedPeerSync = true;
      _lastAutoSyncAt = widget.clock.nowUtc();
      final summary = await service.syncWithPeer(peers.first);
      if (!mounted) return;
      if (summary.receivedCount > 0) {
        final refreshed = await _refreshInventory(
          reloadWarehouses: true,
          suppressErrors: true,
        );
        if (!mounted || !refreshed) return;
        final l10n = AppLocalizations.of(context)!;
        final peerName = summary.peerName.trim().isEmpty
            ? l10n.lanSyncDefaultWindowsDeviceName
            : summary.peerName.trim();
        _showSnackBar(l10n.lanSyncAutoSyncedSnack(peerName));
      }
    } on LanSyncException catch (error) {
      if (error.code == LanSyncErrorCode.restoreConflictGuardActive &&
          mounted) {
        final guard = await service.getRestoreConflictGuard();
        if (mounted && guard != null) {
          _handleRestoreConflictGuardChanged(guard);
        }
      }
    } catch (_) {
      // Automatic launch/foreground sync fails completely silently.
    } finally {
      if (attemptedPeerSync) {
        _lastAutoSyncAt = widget.clock.nowUtc();
      }
      _isSyncInFlight = false;
      _flushPendingSseSyncIfIdle();
    }
  }

  Future<void> _handleLanSync() async {
    if (widget.onLanSync != null) {
      widget.onLanSync!();
      return;
    }
    if (_restoreConflictGuard != null) {
      await _openRestoreConflictDialog();
      return;
    }
    if (_isSyncInFlight) return;

    final service = widget.lanSyncService;
    if (service == null) {
      await _openLanSyncManagement();
      return;
    }

    _isSyncInFlight = true;
    var openConflictDialogAfter = false;
    try {
      final activeGuard = await service.getRestoreConflictGuard();
      if (!mounted) return;
      if (activeGuard != null) {
        _handleRestoreConflictGuardChanged(activeGuard);
        openConflictDialogAfter = true;
        return;
      }

      final peers = await service.listRememberedPeers();
      if (!mounted) return;
      if (peers.isEmpty) {
        _isSyncInFlight = false;
        await _openLanSyncManagement();
        return;
      }

      setState(() {
        _isQuickSyncing = true;
      });

      final summary = await service.syncWithPeer(peers.first);
      if (!mounted) return;
      _foregroundSseWatcher?.resetBackoff();
      await _refreshInventory(reloadWarehouses: true);
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      _showSnackBar(
        l10n.lanSyncCompletedSnack(summary.sentCount, summary.receivedCount),
      );
    } on LanSyncException catch (error) {
      if (!mounted) return;
      if (error.code == LanSyncErrorCode.restoreConflictGuardActive) {
        final guard = await service.getRestoreConflictGuard();
        if (mounted && guard != null) {
          _handleRestoreConflictGuardChanged(guard);
          openConflictDialogAfter = true;
        }
        return;
      }
      final l10n = AppLocalizations.of(context)!;
      showAppToast(
        context,
        l10n.localizeLanSyncError(error),
        isError: true,
        action: SnackBarAction(
          label: l10n.lanSyncOpenPageAction,
          onPressed: () {
            unawaited(_openLanSyncManagement());
          },
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      showAppToast(
        context,
        l10n.localizeLanSyncError(error),
        isError: true,
        action: SnackBarAction(
          label: l10n.lanSyncOpenPageAction,
          onPressed: () {
            unawaited(_openLanSyncManagement());
          },
        ),
      );
    } finally {
      _isSyncInFlight = false;
      if (mounted && _isQuickSyncing) {
        setState(() {
          _isQuickSyncing = false;
        });
      }
      _flushPendingSseSyncIfIdle();
    }
    if (openConflictDialogAfter && mounted) {
      await _openRestoreConflictDialog();
    }
  }

  Future<void> _handleExportExcel() async {
    if (widget.onExportExcel != null) {
      widget.onExportExcel!();
      return;
    }
    await openExportExcelFlow(
      context: context,
      exportService: widget.exportService,
      currentWarehouseId: _activeWarehouseId,
      isAndroid: true,
      onShowMessage: _showSnackBar,
    );
  }

  Future<void> _openRegisterPage({
    String? initialItemCode,
    String? initialNote,
  }) async {
    final activeId = _activeWarehouseId;
    if (activeId == null || _warehouses.isEmpty) return;

    RegisterStockResult? lastSaved;
    final outcome = await Navigator.of(context).push<RegisterStockPageResult>(
      MaterialPageRoute(
        builder: (context) => RegisterStockPage(
          inventoryService: widget.inventoryService,
          warehouses: _warehouses,
          initialWarehouseId: activeId,
          initialItemCode: initialItemCode,
          initialNote: initialNote,
          onStockSaved: (result) {
            lastSaved = result;
          },
        ),
      ),
    );

    if (!mounted) return;
    final anySaved = (outcome?.anySaved ?? false) || lastSaved != null;
    if (!anySaved) return;

    final last = outcome?.lastResult ?? lastSaved;
    if (last != null && last.warehouseId != _activeWarehouseId) {
      await _switchActiveWarehouse(last.warehouseId);
    } else {
      await _refreshInventory();
    }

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

  Future<void> _openSettingsPage() async {
    if (_warehouses.isEmpty) return;
    var changed = false;
    final poppedChanged = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => MobileSettingsPage(
          inventoryService: widget.inventoryService,
          initialWarehouses: _warehouses,
          storageMode: widget.storageMode,
          deviceId: widget.deviceId,
          appBuildInfo: widget.appBuildInfo,
          schemaVersion: widget.schemaVersion,
          onWarehousesChanged: () {
            changed = true;
          },
          backupRestoreService: widget.backupRestoreService,
          updateController: widget.updateController,
          onBackupRestore: widget.onBackupRestore,
          onAbout: widget.onAbout,
        ),
      ),
    );
    if (!mounted) return;
    if (changed || poppedChanged == true) {
      await _refreshInventory(reloadWarehouses: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = AppTokens.of(context);

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: Column(
        children: [
          _buildTopHeader(context, l10n, theme, colorScheme, tokens),
          if (_restoreConflictGuard != null)
            LanSyncRestoreGuardBanner(
              onResolve: _openRestoreConflictDialog,
            ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _loadError != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            l10n.localizeInventoryError(_loadError!),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : _buildBody(context, l10n, theme, tokens),
          ),
          _buildBottomPrimaryBar(l10n, tokens),
        ],
      ),
    );
  }

  Widget _buildTopHeader(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme,
    ColorScheme colorScheme,
    AppTokens tokens,
  ) {
    final activeWarehouse = _activeWarehouse;

    return Material(
      color: tokens.surface,
      elevation: 0,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: tokens.hairlineBorder),
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Tooltip(
                          message: l10n.warehouseSwitcherTooltip,
                          child: Material(
                            color: tokens.brandTint,
                            borderRadius: AppRadius.pillBorder,
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: const Key('mobile_warehouse_switcher'),
                              onTap: _openWarehouseSwitcher,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.warehouse_outlined,
                                        size: 18,
                                        color: tokens.onBrandTint,
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          activeWarehouse?.name ??
                                              l10n.appTitle,
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                            color: tokens.onBrandTint,
                                            fontWeight: FontWeight.w700,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        Icons.keyboard_arrow_down,
                                        size: 20,
                                        color: tokens.onBrandTint,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (_isManageMode)
                      FilledButton(
                        key: const Key('mobile_manage_mode_button'),
                        onPressed: _toggleManageMode,
                        style: FilledButton.styleFrom(
                          backgroundColor: colorScheme.primary,
                          foregroundColor: colorScheme.onPrimary,
                          minimumSize: const Size(52, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          tapTargetSize: MaterialTapTargetSize.padded,
                        ),
                        child: Text(l10n.mobileManageModeDoneButton),
                      )
                    else
                      TextButton(
                        key: const Key('mobile_manage_mode_button'),
                        onPressed: _toggleManageMode,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(52, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          tapTargetSize: MaterialTapTargetSize.padded,
                        ),
                        child: Text(l10n.mobileManageModeButton),
                      ),
                    IconButton(
                      key: const Key('mobile_lan_sync_button'),
                      onPressed: _isQuickSyncing ? null : _handleLanSync,
                      tooltip: l10n.lanSyncButton,
                      icon: _isQuickSyncing
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                              ),
                            )
                          : Badge(
                              key: _restoreConflictGuard != null
                                  ? const Key('mobile_lan_sync_conflict_badge')
                                  : null,
                              isLabelVisible: _restoreConflictGuard != null,
                              smallSize: 8,
                              backgroundColor: colorScheme.error,
                              child: Icon(
                                Icons.sync_outlined,
                                color: _restoreConflictGuard != null
                                    ? colorScheme.error
                                    : null,
                              ),
                            ),
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                    ),
                    PopupMenuButton<_MobileMoreAction>(
                      key: const Key('mobile_more_menu_button'),
                      tooltip: l10n.moreActionsTooltip,
                      icon: Badge(
                        key: (widget.updateController?.hasUnreadUpdateBadge ??
                                false)
                            ? const Key('mobile_more_update_badge')
                            : null,
                        isLabelVisible:
                            widget.updateController?.hasUnreadUpdateBadge ??
                                false,
                        smallSize: 8,
                        child: const Icon(Icons.more_vert),
                      ),
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onSelected: (action) {
                        switch (action) {
                          case _MobileMoreAction.lanSyncManagement:
                            _openLanSyncManagement();
                          case _MobileMoreAction.exportExcel:
                            _handleExportExcel();
                          case _MobileMoreAction.settings:
                            _openSettingsPage();
                        }
                      },
                      itemBuilder: (context) => [
                        PopupMenuItem(
                          key: const Key('mobile_menu_lan_sync_management'),
                          value: _MobileMoreAction.lanSyncManagement,
                          child: Row(
                            children: [
                              const Icon(Icons.sync_outlined, size: 18),
                              const SizedBox(width: 10),
                              Text(l10n.lanSyncManagementMenuLabel),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          key: const Key('mobile_menu_export'),
                          value: _MobileMoreAction.exportExcel,
                          child: Row(
                            children: [
                              const Icon(Icons.table_view_outlined, size: 18),
                              const SizedBox(width: 10),
                              Text(l10n.exportExcelButton),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          key: const Key('mobile_menu_settings'),
                          value: _MobileMoreAction.settings,
                          child: Row(
                            children: [
                              Badge(
                                key: (widget.updateController
                                            ?.hasUnreadUpdateBadge ??
                                        false)
                                    ? const Key('mobile_settings_update_badge')
                                    : null,
                                isLabelVisible: widget.updateController
                                        ?.hasUnreadUpdateBadge ??
                                    false,
                                smallSize: 8,
                                child: const Icon(
                                  Icons.settings_outlined,
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(l10n.settingsButton),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: TextField(
                    key: const Key('mobile_search_field'),
                    controller: _searchController,
                    onChanged: _onSearchChanged,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: l10n.searchHint,
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: _searchController.text.isEmpty
                          ? null
                          : IconButton(
                              key: const Key('mobile_search_clear_button'),
                              onPressed: _clearSearch,
                              tooltip: l10n.clearSearchTooltip,
                              icon: const Icon(Icons.close, size: 20),
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                            ),
                      filled: true,
                      fillColor: tokens.subtleFill,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: AppRadius.controlBorder,
                        borderSide: BorderSide(color: tokens.hairlineBorder),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: AppRadius.controlBorder,
                        borderSide: BorderSide(color: tokens.hairlineBorder),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _handleReorderStyle(int oldIndex, int newIndex) async {
    if (!_isManageMode || _searchController.text.trim().isNotEmpty) return;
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
      await _refreshInventory();
      _showErrorSnackBar(error);
    }
  }

  Widget _buildSummaryHeader(
    AppLocalizations l10n,
    ThemeData theme,
    AppTokens tokens,
    int totalQuantity, {
    double bottomPadding = 0,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4, 0, 4, bottomPadding),
      child: Text(
        l10n.warehouseSummaryLabel(_styles.length, totalQuantity),
        style: AppTypography.tabular(
          theme.textTheme.labelLarge?.copyWith(color: tokens.secondaryLabel),
        ),
      ),
    );
  }

  Widget _buildStyleCard(StyleDetail detail, {Widget? dragHandle}) {
    return MobileStyleCard(
      detail: detail,
      isManageMode: _isManageMode,
      dragHandle: dragHandle,
      onAddToStyle: () => _openRegisterPage(
        initialItemCode: detail.style.itemCode,
        initialNote: detail.style.note,
      ),
      onEditStyle: () => _editStyle(detail.style),
      onDeleteStyle: () => _deleteStyle(detail.style),
      onStepSkuQuantity: _stepSkuQuantity,
      onSetSkuQuantity: _setSkuQuantity,
      onEditSku: _editSku,
      onDeleteSku: (skuEntry) => _deleteSku(detail.style, skuEntry),
      onSkuQuantityFocusChanged: _handleSkuQuantityFocusChanged,
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme,
    AppTokens tokens,
  ) {
    final hasQuery = _searchController.text.trim().isNotEmpty;

    if (_styles.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                hasQuery ? Icons.search_off_outlined : Icons.inventory_2_outlined,
                size: 48,
                color: tokens.secondaryLabel,
              ),
              const SizedBox(height: 14),
              Text(
                hasQuery ? l10n.emptySearchTitle : l10n.emptyInventoryTitle,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: tokens.primaryLabel,
                ),
                textAlign: TextAlign.center,
              ),
              if (hasQuery) ...[
                const SizedBox(height: 18),
                OutlinedButton.icon(
                  key: const Key('mobile_empty_clear_search_button'),
                  onPressed: _clearSearch,
                  icon: const Icon(Icons.close, size: 18),
                  label: Text(l10n.clearSearchButton),
                ),
              ] else ...[
                const SizedBox(height: 8),
                Text(
                  l10n.mobileEmptyInventorySubtitle,
                  key: const Key('mobile_empty_inventory_subtitle'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: tokens.secondaryLabel,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
      );
    }

    final totalQuantity = _styles.fold<int>(
      0,
      (sum, detail) => sum + detail.totalQuantity,
    );

    if (_isManageMode && !hasQuery) {
      return ReorderableListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        buildDefaultDragHandles: false,
        onReorderItem: _handleReorderStyle,
        proxyDecorator: (child, index, animation) {
          return JiggleSuppressionScope(
            suppressed: true,
            child: Material(
              elevation: 6,
              borderRadius: AppRadius.cardBorder,
              color: Colors.transparent,
              child: child,
            ),
          );
        },
        header: _buildSummaryHeader(
          l10n,
          theme,
          tokens,
          totalQuantity,
          bottomPadding: 10,
        ),
        itemCount: _styles.length,
        itemBuilder: (context, index) {
          final detail = _styles[index];
          return Padding(
            key: ValueKey(detail.style.id),
            padding: EdgeInsets.only(
              bottom: index == _styles.length - 1 ? 0 : 12,
            ),
            child: MobileJiggleCard(
              enabled: _isManageMode && !hasQuery,
              phaseOffset: (index * _jigglePhaseStride) % 1.0,
              child: _buildStyleCard(
                detail,
                dragHandle: ReorderableDragStartListener(
                  index: index,
                  child: Semantics(
                    container: true,
                    label: l10n.reorderStyleSemanticsLabel(
                      detail.style.itemCode,
                    ),
                    child: SizedBox(
                      key: Key('mobile_style_drag_handle_${detail.style.id}'),
                      width: 48,
                      height: 48,
                      child: Center(
                        child: Icon(
                          Icons.drag_handle,
                          size: 22,
                          color: tokens.secondaryLabel,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      itemCount: _styles.length + 1,
      separatorBuilder: (_, index) => SizedBox(height: index == 0 ? 10 : 12),
      itemBuilder: (context, index) {
        if (index == 0) {
          return _buildSummaryHeader(l10n, theme, tokens, totalQuantity);
        }

        final detail = _styles[index - 1];
        return _buildStyleCard(detail);
      },
    );
  }

  Widget _buildBottomPrimaryBar(
    AppLocalizations l10n,
    AppTokens tokens,
  ) {
    return Material(
      color: tokens.surface,
      elevation: 0,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: tokens.hairlineBorder),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const Key('mobile_register_button'),
                onPressed: _openRegisterPage,
                icon: const Icon(Icons.add),
                label: Text(l10n.registerStockButton),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
