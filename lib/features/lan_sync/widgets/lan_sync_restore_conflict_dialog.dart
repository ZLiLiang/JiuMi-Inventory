import 'package:jiumi_inventory/core/theme/app_tokens.dart';
import 'package:jiumi_inventory/domain/backup/backup_exceptions.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Persistent non-blocking top banner displayed on `MobileInventoryScreen`
/// whenever a `.jmbak` restore conflict guard pauses automatic LAN sync.
class LanSyncRestoreGuardBanner extends StatelessWidget {
  const LanSyncRestoreGuardBanner({
    super.key,
    required this.onResolve,
  });

  final VoidCallback onResolve;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Material(
      key: const Key('mobile_restore_conflict_banner'),
      color: colorScheme.errorContainer,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: colorScheme.error.withValues(alpha: 0.28),
            ),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              size: 20,
              color: colorScheme.onErrorContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l10n.lanSyncRestoreGuardBannerMessage,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onErrorContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const Key('mobile_restore_conflict_resolve_button'),
              onPressed: onResolve,
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.error,
                foregroundColor: colorScheme.onError,
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(l10n.lanSyncRestoreGuardBannerAction),
            ),
          ],
        ),
      ),
    );
  }
}

/// Resolution outcome returned by [LanSyncRestoreConflictDialog].
sealed class LanSyncRestoreConflictResolution {
  const LanSyncRestoreConflictResolution();
}

class LanSyncRestoreConflictMerged extends LanSyncRestoreConflictResolution {
  const LanSyncRestoreConflictMerged(this.summary);

  final LanSyncSummary summary;
}

class LanSyncRestoreConflictOverwritten
    extends LanSyncRestoreConflictResolution {
  const LanSyncRestoreConflictOverwritten();
}

/// Dialog prompting the user to resolve a `.jmbak` restore sync conflict.
///
/// Supports bidirectional merge directly and exposes [onOverwriteFromHost] so
/// follow-up remote `.jmbak` overwrite support can plug in cleanly.
class LanSyncRestoreConflictDialog extends StatefulWidget {
  const LanSyncRestoreConflictDialog({
    super.key,
    required this.guard,
    required this.onBidirectionalMerge,
    this.onOverwriteFromHost,
    this.onOpenBackupRestore,
  });

  final SyncRestoreConflictGuard guard;
  final Future<LanSyncSummary> Function() onBidirectionalMerge;
  final Future<bool> Function()? onOverwriteFromHost;
  final VoidCallback? onOpenBackupRestore;

  @override
  State<LanSyncRestoreConflictDialog> createState() =>
      _LanSyncRestoreConflictDialogState();
}

enum _ConflictResolvingAction { none, merge, overwrite }

class _LanSyncRestoreConflictDialogState
    extends State<LanSyncRestoreConflictDialog> {
  _ConflictResolvingAction _resolvingAction = _ConflictResolvingAction.none;
  String? _errorMessage;

  bool get _isResolving => _resolvingAction != _ConflictResolvingAction.none;

  Future<void> _handleBidirectionalMerge() async {
    if (_isResolving) return;
    setState(() {
      _resolvingAction = _ConflictResolvingAction.merge;
      _errorMessage = null;
    });
    try {
      final summary = await widget.onBidirectionalMerge();
      if (!mounted) return;
      Navigator.of(context).pop(LanSyncRestoreConflictMerged(summary));
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() {
        _resolvingAction = _ConflictResolvingAction.none;
        _errorMessage = l10n.localizeLanSyncError(error);
      });
    }
  }

  Future<void> _handleOverwriteFromHost() async {
    final handler = widget.onOverwriteFromHost;
    if (_isResolving || handler == null) return;
    setState(() {
      _resolvingAction = _ConflictResolvingAction.overwrite;
      _errorMessage = null;
    });
    try {
      final succeeded = await handler();
      if (!mounted) return;
      if (succeeded) {
        Navigator.of(context).pop(const LanSyncRestoreConflictOverwritten());
      } else {
        setState(() {
          _resolvingAction = _ConflictResolvingAction.none;
        });
      }
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      final localized = error is BackupException
          ? l10n.localizeBackupError(error)
          : l10n.localizeLanSyncError(error);
      setState(() {
        _resolvingAction = _ConflictResolvingAction.none;
        _errorMessage = localized;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = AppTokens.of(context);

    final peerName = (widget.guard.peerName?.trim().isNotEmpty ?? false)
        ? widget.guard.peerName!.trim()
        : l10n.lanSyncDefaultWindowsDeviceName;
    final description = switch (widget.guard.reason) {
      SyncRestoreConflictReason.hostEpochMismatch =>
        l10n.lanSyncRestoreConflictHostBody(peerName),
      SyncRestoreConflictReason.localBackupRestored =>
        l10n.lanSyncRestoreConflictLocalBody,
    };

    return PopScope(
      canPop: !_isResolving,
      child: AlertDialog(
        key: const Key('lan_sync_restore_conflict_dialog'),
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: colorScheme.error),
            const SizedBox(width: 8),
            Expanded(
              child: Text(l10n.lanSyncRestoreConflictDialogTitle),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                description,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: tokens.primaryLabel,
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: AppRadius.controlBorder,
                  ),
                  child: Text(
                    _errorMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (widget.onOverwriteFromHost != null) ...[
                FilledButton(
                  key: const Key('lan_sync_conflict_overwrite_button'),
                  onPressed: _isResolving ? null : _handleOverwriteFromHost,
                  child: _resolvingAction == _ConflictResolvingAction.overwrite
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 8),
                            Text(l10n.lanSyncRestoreConflictOverwritingLabel),
                          ],
                        )
                      : Text(l10n.lanSyncRestoreConflictOverwriteButton),
                ),
                const SizedBox(height: 10),
              ],
              FilledButton.tonal(
                key: const Key('lan_sync_conflict_merge_button'),
                onPressed: _isResolving ? null : _handleBidirectionalMerge,
                child: _resolvingAction == _ConflictResolvingAction.merge
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: 8),
                          Text(l10n.lanSyncRestoreConflictMergingLabel),
                        ],
                      )
                    : Text(l10n.lanSyncRestoreConflictMergeButton),
              ),
            if (widget.onOverwriteFromHost == null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.subtleFill,
                  borderRadius: AppRadius.controlBorder,
                  border: Border.all(color: tokens.hairlineBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.lanSyncRestoreConflictManualGuideTitle,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: tokens.primaryLabel,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.lanSyncRestoreConflictManualGuideBody,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: tokens.secondaryLabel,
                      ),
                    ),
                    if (widget.onOpenBackupRestore != null) ...[
                      const SizedBox(height: 6),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton(
                          key: const Key(
                            'lan_sync_conflict_open_backup_button',
                          ),
                          onPressed: _isResolving
                              ? null
                              : () {
                                  Navigator.of(context).pop();
                                  widget.onOpenBackupRestore!.call();
                                },
                          child: Text(
                            l10n.lanSyncRestoreConflictOpenBackupButton,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('lan_sync_conflict_later_button'),
          onPressed: _isResolving ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.lanSyncRestoreConflictLaterButton),
        ),
      ],
      ),
    );
  }
}
