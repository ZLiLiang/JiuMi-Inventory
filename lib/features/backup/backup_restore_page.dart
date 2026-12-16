import 'package:jiumi_inventory/domain/backup/backup_models.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/dialog_components.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/backup/backup_restore_service.dart';
import 'package:material_ui/material_ui.dart';

/// Shared helper to navigate to [BackupRestorePage] from either Android or
/// Windows Settings.
Future<void> openBackupRestorePage({
  required BuildContext context,
  required BackupRestoreService? backupRestoreService,
  required bool isAndroid,
  required ValueChanged<String> onShowMessage,
}) async {
  final l10n = AppLocalizations.of(context)!;
  if (backupRestoreService == null) {
    onShowMessage(l10n.featureComingSoonBackupRestore);
    return;
  }

  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (context) => BackupRestorePage(
        backupRestoreService: backupRestoreService,
        isAndroid: isAndroid,
      ),
    ),
  );
}

class BackupRestorePage extends StatefulWidget {
  const BackupRestorePage({
    super.key,
    required this.backupRestoreService,
    required this.isAndroid,
  });

  final BackupRestoreService backupRestoreService;
  final bool isAndroid;

  @override
  State<BackupRestorePage> createState() => _BackupRestorePageState();
}

class _BackupRestorePageState extends State<BackupRestorePage> {
  List<BackupSnapshotEntry> _snapshots = const [];
  bool _isLoadingSnapshots = true;
  bool _isBusy = false;
  String? _busyLabel;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadSnapshots();
  }

  Future<void> _loadSnapshots() async {
    setState(() {
      _isLoadingSnapshots = true;
    });
    try {
      final list = await widget.backupRestoreService.listLocalSnapshots();
      if (!mounted) return;
      setState(() {
        _snapshots = list;
        _isLoadingSnapshots = false;
      });
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() {
        _isLoadingSnapshots = false;
        _errorMessage = l10n.localizeBackupError(error);
      });
    }
  }

  void _showSnackBar(String message, {SnackBarAction? action}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        action: action,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handleManualBackupPrimary() async {
    if (_isBusy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _isBusy = true;
      _busyLabel = l10n.backupCreatingLabel;
      _errorMessage = null;
    });

    try {
      if (widget.isAndroid) {
        final result =
            await widget.backupRestoreService.exportManualBackupAndroidShare(
          subject: l10n.backupShareSubject,
        );
        if (!mounted) return;
        _showSnackBar(l10n.backupSuccessAndroidSnack(result.fileName));
      } else {
        final result =
            await widget.backupRestoreService.exportManualBackupWindows(
          dialogTitle: l10n.backupSaveDialogTitle,
        );
        if (!mounted || result == null) return;
        _showSnackBar(
          l10n.backupSuccessWindowsSnack(result.fileName),
          action: SnackBarAction(
            label: l10n.backupOpenFolderAction,
            onPressed: () {
              widget.backupRestoreService.openContainingFolder(result.filePath);
            },
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = l10n.localizeBackupError(error);
      });
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _busyLabel = null;
        });
      }
    }
  }

  Future<void> _handleManualBackupAndroidSaf() async {
    if (_isBusy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _isBusy = true;
      _busyLabel = l10n.backupCreatingLabel;
      _errorMessage = null;
    });

    try {
      final result =
          await widget.backupRestoreService.exportManualBackupAndroidSaf(
        dialogTitle: l10n.backupSaveDialogTitle,
      );
      if (!mounted || result == null) return;
      _showSnackBar(l10n.backupSuccessWindowsSnack(result.fileName));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = l10n.localizeBackupError(error);
      });
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _busyLabel = null;
        });
      }
    }
  }

  Future<void> _handlePickExternalAndRestore() async {
    if (_isBusy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _errorMessage = null;
    });

    try {
      final pickedPath =
          await widget.backupRestoreService.pickExternalBackupFile(
        dialogTitle: l10n.backupPickDialogTitle,
      );
      if (!mounted || pickedPath == null || pickedPath.trim().isEmpty) return;
      await _validateAndConfirmRestore(pickedPath);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = l10n.localizeBackupError(error);
      });
    }
  }

  Future<void> _handleExportSnapshot(BackupSnapshotEntry entry) async {
    if (_isBusy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _errorMessage = null;
    });
    try {
      final savedPath = await widget.backupRestoreService.exportExistingSnapshot(
        snapshotPath: entry.filePath,
        isAndroid: widget.isAndroid,
        dialogTitle: l10n.backupSaveDialogTitle,
        shareSubject: l10n.backupShareSubject,
      );
      if (!mounted || savedPath == null) return;
      if (widget.isAndroid) {
        _showSnackBar(l10n.backupSuccessAndroidSnack(entry.fileName));
      } else {
        _showSnackBar(
          l10n.backupSuccessWindowsSnack(entry.fileName),
          action: SnackBarAction(
            label: l10n.backupOpenFolderAction,
            onPressed: () {
              widget.backupRestoreService.openContainingFolder(savedPath);
            },
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = l10n.localizeBackupError(error);
      });
    }
  }

  Future<void> _validateAndConfirmRestore(String archivePath) async {
    if (_isBusy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _isBusy = true;
      _busyLabel = l10n.backupValidatingLabel;
      _errorMessage = null;
    });

    BackupValidationResult validation;
    try {
      validation =
          await widget.backupRestoreService.validateBackupForRestore(archivePath);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _busyLabel = null;
        _errorMessage = l10n.localizeBackupError(error);
      });
      return;
    }

    if (!mounted) return;
    setState(() {
      _isBusy = false;
      _busyLabel = null;
    });

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => _BackupRestoreConfirmDialog(validation: validation),
    );
    if (!mounted || confirmed != true) return;

    await _executeAtomicRestore(archivePath);
  }

  Future<void> _executeAtomicRestore(String archivePath) async {
    final l10n = AppLocalizations.of(context)!;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    // Non-cancellable modal progress overlay during atomic swap & reload.
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          key: const Key('backup_restoring_overlay'),
          content: Row(
            children: [
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.backupRestoringTitle,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.backupRestoringSubtitle,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      await widget.backupRestoreService.restoreFromBackup(archivePath);
      if (!mounted) return;
      // Pop overlay + BackupRestorePage + Settings back to hot-reloaded home.
      navigator.popUntil((route) => route.isFirst);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(l10n.backupRestoreSuccessSnack),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      navigator.pop(); // Close progress overlay only.
      setState(() {
        _errorMessage = l10n.localizeBackupError(error);
      });
      await _loadSnapshots();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surfaceContainerLowest,
      appBar: AppBar(
        title: Text(l10n.backupPageTitle),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                if (_errorMessage != null) ...[
                  DialogErrorBanner(message: _errorMessage!),
                  const SizedBox(height: 12),
                ],
                if (_isBusy && _busyLabel != null) ...[
                  Card(
                    elevation: 0,
                    color: colorScheme.primaryContainer.withValues(alpha: 0.45),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: 12),
                          Text(_busyLabel!),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                _SectionTitle(title: l10n.backupManualSectionTitle),
                const SizedBox(height: 8),
                _SectionCard(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          l10n.backupManualSubtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            FilledButton.icon(
                              key: const Key('backup_manual_export_button'),
                              onPressed:
                                  _isBusy ? null : _handleManualBackupPrimary,
                              icon: const Icon(Icons.backup_outlined, size: 18),
                              label: Text(l10n.backupNowButton),
                            ),
                            if (widget.isAndroid)
                              OutlinedButton.icon(
                                key: const Key('backup_android_saf_button'),
                                onPressed: _isBusy
                                    ? null
                                    : _handleManualBackupAndroidSaf,
                                icon: const Icon(
                                  Icons.save_alt_outlined,
                                  size: 18,
                                ),
                                label: Text(l10n.backupSaveToFolderButton),
                              ),
                            OutlinedButton.icon(
                              key: const Key('backup_restore_external_button'),
                              onPressed: _isBusy
                                  ? null
                                  : _handlePickExternalAndRestore,
                              icon: const Icon(
                                Icons.restore_page_outlined,
                                size: 18,
                              ),
                              label: Text(l10n.backupRestoreExternalButton),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                _SectionTitle(title: l10n.backupSnapshotsSectionTitle),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    l10n.backupSnapshotsRetentionHint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                _SectionCard(
                  child: _isLoadingSnapshots
                      ? const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : _snapshots.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text(
                                l10n.backupSnapshotsEmpty,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            )
                          : Column(
                              children: [
                                for (var i = 0; i < _snapshots.length; i++) ...[
                                  if (i > 0)
                                    Divider(
                                      height: 1,
                                      indent: 16,
                                      endIndent: 16,
                                      color: colorScheme.outlineVariant
                                          .withValues(alpha: 0.5),
                                    ),
                                  _SnapshotRow(
                                    entry: _snapshots[i],
                                    isAndroid: widget.isAndroid,
                                    enabled: !_isBusy,
                                    onRestore: () => _validateAndConfirmRestore(
                                      _snapshots[i].filePath,
                                    ),
                                    onExport: () =>
                                        _handleExportSnapshot(_snapshots[i]),
                                  ),
                                ],
                              ],
                            ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SnapshotRow extends StatelessWidget {
  const _SnapshotRow({
    required this.entry,
    required this.isAndroid,
    required this.enabled,
    required this.onRestore,
    required this.onExport,
  });

  final BackupSnapshotEntry entry;
  final bool isAndroid;
  final bool enabled;
  final VoidCallback onRestore;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isAuto = entry.kind == BackupSnapshotKind.auto;
    final badgeBg =
        isAuto ? colorScheme.secondaryContainer : colorScheme.tertiaryContainer;
    final badgeFg = isAuto
        ? colorScheme.onSecondaryContainer
        : colorScheme.onTertiaryContainer;

    return Padding(
      key: Key('backup_snapshot_item_${entry.fileName}'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  isAuto
                      ? l10n.backupSnapshotKindAuto
                      : l10n.backupSnapshotKindPreRestore,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: badgeFg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _formatLocalTimestamp(entry.manifest.createdAtUtc.toLocal()),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Text(
                _formatFileSize(entry.fileSizeBytes),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.backupSnapshotCountsSummary(
                    entry.manifest.styleCount,
                    entry.manifest.skuCount,
                    entry.manifest.movementCount,
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              TextButton(
                key: Key('backup_snapshot_export_${entry.fileName}'),
                onPressed: enabled ? onExport : null,
                child: Text(
                  isAndroid
                      ? l10n.backupSnapshotShareButton
                      : l10n.backupSnapshotExportButton,
                ),
              ),
              const SizedBox(width: 4),
              FilledButton.tonal(
                key: Key('backup_snapshot_restore_${entry.fileName}'),
                onPressed: enabled ? onRestore : null,
                child: Text(l10n.backupSnapshotRestoreButton),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BackupRestoreConfirmDialog extends StatefulWidget {
  const _BackupRestoreConfirmDialog({required this.validation});

  final BackupValidationResult validation;

  @override
  State<_BackupRestoreConfirmDialog> createState() =>
      _BackupRestoreConfirmDialogState();
}

class _BackupRestoreConfirmDialogState
    extends State<_BackupRestoreConfirmDialog> {
  bool _confirmedRisk = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final current = widget.validation.currentSummary;
    final backup = widget.validation.manifest;

    return AlertDialog(
      key: const Key('backup_compare_dialog'),
      title: Text(l10n.backupCompareDialogTitle),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  l10n.backupCompareDialogWarning,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onErrorContainer,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _CompareColumnCard(
                      title: l10n.backupCompareCurrentHeading,
                      rows: [
                        (l10n.backupCompareTimeLabel, '—'),
                        (l10n.backupCompareAppVersionLabel, current.appVersion),
                        (l10n.backupCompareStylesLabel, '${current.styleCount}'),
                        (l10n.backupCompareSkusLabel, '${current.skuCount}'),
                        (
                          l10n.backupCompareMovementsLabel,
                          '${current.movementCount}',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _CompareColumnCard(
                      title: l10n.backupCompareBackupHeading,
                      highlighted: true,
                      rows: [
                        (
                          l10n.backupCompareTimeLabel,
                          _formatLocalTimestamp(
                            backup.createdAtUtc.toLocal(),
                          ),
                        ),
                        (l10n.backupCompareAppVersionLabel, backup.appVersion),
                        (l10n.backupCompareStylesLabel, '${backup.styleCount}'),
                        (l10n.backupCompareSkusLabel, '${backup.skuCount}'),
                        (
                          l10n.backupCompareMovementsLabel,
                          '${backup.movementCount}',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              CheckboxListTile(
                key: const Key('backup_restore_confirm_checkbox'),
                value: _confirmedRisk,
                onChanged: (value) {
                  setState(() => _confirmedRisk = value ?? false);
                },
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  l10n.backupCompareConfirmCheckbox,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('backup_restore_cancel_button'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancelButton),
        ),
        FilledButton(
          key: const Key('backup_restore_confirm_button'),
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.error,
            foregroundColor: colorScheme.onError,
          ),
          onPressed:
              _confirmedRisk ? () => Navigator.of(context).pop(true) : null,
          child: Text(l10n.backupCompareConfirmButton),
        ),
      ],
    );
  }
}

class _CompareColumnCard extends StatelessWidget {
  const _CompareColumnCard({
    required this.title,
    required this.rows,
    this.highlighted = false,
  });

  final String title;
  final List<(String, String)> rows;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: highlighted
            ? colorScheme.primaryContainer.withValues(alpha: 0.35)
            : colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: highlighted
              ? colorScheme.primary.withValues(alpha: 0.45)
              : colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: highlighted
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          for (final row in rows) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      row.$1,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      row.$2,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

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

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child});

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

String _formatLocalTimestamp(DateTime dt) {
  final yyyy = dt.year.toString().padLeft(4, '0');
  final mm = dt.month.toString().padLeft(2, '0');
  final dd = dt.day.toString().padLeft(2, '0');
  final hh = dt.hour.toString().padLeft(2, '0');
  final min = dt.minute.toString().padLeft(2, '0');
  final ss = dt.second.toString().padLeft(2, '0');
  return '$yyyy-$mm-$dd $hh:$min:$ss';
}

String _formatFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
  final mb = kb / 1024;
  return '${mb.toStringAsFixed(2)} MB';
}
