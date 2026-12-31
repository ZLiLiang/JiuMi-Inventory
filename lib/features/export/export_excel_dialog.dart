import 'package:jiumi_inventory/core/ui/app_toast.dart';
import 'package:jiumi_inventory/domain/export/export_models.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/export/export_service.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the unified Excel export dialog and handles post-export feedback
/// (Windows open-file/open-folder actions or Android local-open action).
Future<void> openExportExcelFlow({
  required BuildContext context,
  required ExportService? exportService,
  required String? currentWarehouseId,
  required bool isAndroid,
  required void Function(String message) onShowMessage,
}) async {
  final l10n = AppLocalizations.of(context)!;
  if (exportService == null) {
    onShowMessage(l10n.featureComingSoonExport);
    return;
  }
  if (currentWarehouseId == null) {
    onShowMessage(l10n.exportErrorWarehouseNotFound);
    return;
  }

  final result = await showDialog<ExportDeliveryResult>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => ExportExcelDialog(
      exportService: exportService,
      currentWarehouseId: currentWarehouseId,
      isAndroid: isAndroid,
    ),
  );

  if (!context.mounted || result == null || result.cancelled) {
    return;
  }
  final savedPath = result.savedPath;
  if (savedPath == null || savedPath.isEmpty) {
    return;
  }

  Future<void> openFileWithFeedback() async {
    final opened = await exportService.openExportedFile(savedPath);
    if (!opened && context.mounted) {
      onShowMessage(l10n.exportErrorOpenFileFailed);
    }
  }

  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();

  if (isAndroid) {
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: kToastAttentionDuration,
        content: Text(
          result.shared
              ? l10n.exportSuccessAndroidSnack(result.fileName)
              : l10n.exportErrorShareFailed,
        ),
        action: SnackBarAction(
          label: l10n.exportOpenLocallyAction,
          onPressed: openFileWithFeedback,
        ),
      ),
    );
    return;
  }

  // Windows: floating notification with both "打开文件" and "打开所在文件夹" actions.
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      width: 520,
      duration: kToastAttentionDuration,
      content: Row(
        children: [
          Expanded(
            child: Text(
              l10n.exportSuccessWindowsSnack(result.fileName),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: openFileWithFeedback,
            child: Text(l10n.exportOpenFileAction),
          ),
          TextButton(
            onPressed: () async {
              final opened = await exportService.openExportedFolder(savedPath);
              if (!opened && context.mounted) {
                onShowMessage(l10n.exportErrorOpenFolderFailed);
              }
            },
            child: Text(l10n.exportOpenFolderAction),
          ),
        ],
      ),
    ),
  );
}

class ExportExcelDialog extends StatefulWidget {
  const ExportExcelDialog({
    super.key,
    required this.exportService,
    required this.currentWarehouseId,
    required this.isAndroid,
  });

  final ExportService exportService;
  final String currentWarehouseId;
  final bool isAndroid;

  @override
  State<ExportExcelDialog> createState() => _ExportExcelDialogState();
}

class _ExportExcelDialogState extends State<ExportExcelDialog> {
  ExportScope _selectedScope = ExportScope.currentWarehouse;
  ExportAvailabilitySummary? _summary;
  bool _isLoadingSummary = true;
  bool _isExporting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  Future<void> _loadSummary() async {
    try {
      final summary = await widget.exportService.getAvailabilitySummary(
        currentWarehouseId: widget.currentWarehouseId,
      );
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _isLoadingSummary = false;
        _errorMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() {
        _isLoadingSummary = false;
        _errorMessage = l10n.localizeExportError(error);
      });
    }
  }

  Future<void> _confirmExport() async {
    if (_isExporting) return;
    final summary = _summary;
    if (summary == null || !summary.canExport(_selectedScope)) return;

    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _isExporting = true;
      _errorMessage = null;
    });

    try {
      final ExportDeliveryResult result;
      if (widget.isAndroid) {
        result = await widget.exportService.exportToAndroidCacheAndShare(
          scope: _selectedScope,
          currentWarehouseId: widget.currentWarehouseId,
          shareSubject: l10n.exportShareSubject,
        );
      } else {
        result = await widget.exportService.exportToWindows(
          scope: _selectedScope,
          currentWarehouseId: widget.currentWarehouseId,
          dialogTitle: l10n.exportSaveDialogTitle,
        );
      }

      if (!mounted) return;
      Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isExporting = false;
        _errorMessage = l10n.localizeExportError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final summary = _summary;
    final canConfirm = !_isLoadingSummary &&
        !_isExporting &&
        summary != null &&
        summary.canExport(_selectedScope);

    return PopScope(
      canPop: !_isExporting,
      child: AlertDialog(
        key: const Key('export_excel_dialog'),
        title: Text(l10n.exportDialogTitle),
        content: SizedBox(
          width: 420,
          child: _isLoadingSummary
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator()),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (summary != null) ...[
                      _ScopeOptionTile(
                        key: const Key('export_scope_current_warehouse'),
                        title: l10n.exportScopeCurrentWarehouse(
                          summary.currentWarehouseName,
                        ),
                        subtitle: l10n.exportScopeCurrentWarehouseSubtitle(
                          summary.currentWarehouseSkuCount,
                        ),
                        selected:
                            _selectedScope == ExportScope.currentWarehouse,
                        enabled: !_isExporting,
                        onTap: () {
                          setState(() {
                            _selectedScope = ExportScope.currentWarehouse;
                            _errorMessage = null;
                          });
                        },
                      ),
                      const SizedBox(height: 10),
                      _ScopeOptionTile(
                        key: const Key('export_scope_all_warehouses'),
                        title: l10n.exportScopeAllWarehouses(
                          summary.allWarehousesCount,
                        ),
                        subtitle: l10n.exportScopeAllWarehousesSubtitle(
                          summary.allWarehousesSkuCount,
                        ),
                        selected: _selectedScope == ExportScope.allWarehouses,
                        enabled: !_isExporting,
                        onTap: () {
                          setState(() {
                            _selectedScope = ExportScope.allWarehouses;
                            _errorMessage = null;
                          });
                        },
                      ),
                      if (!summary.canExport(_selectedScope)) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.errorContainer.withValues(
                              alpha: 0.6,
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                size: 18,
                                color: colorScheme.onErrorContainer,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  l10n.exportNoDataHint,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onErrorContainer,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _errorMessage!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
        ),
        actions: [
          TextButton(
            key: const Key('export_cancel_button'),
            onPressed: _isExporting ? null : () => Navigator.of(context).pop(),
            child: Text(l10n.cancelButton),
          ),
          FilledButton.icon(
            key: const Key('export_confirm_button'),
            onPressed: canConfirm ? _confirmExport : null,
            icon: _isExporting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.file_download_outlined, size: 18),
            label: Text(
              _isExporting ? l10n.exportingLabel : l10n.exportConfirmButton,
            ),
          ),
        ],
      ),
    );
  }
}

class _ScopeOptionTile extends StatelessWidget {
  const _ScopeOptionTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? colorScheme.primary
                : colorScheme.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
          color: selected
              ? colorScheme.primaryContainer.withValues(alpha: 0.35)
              : colorScheme.surface,
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: selected
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
