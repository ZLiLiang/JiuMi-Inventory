import 'package:jiumi_inventory/core/bootstrap/migration_guard.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/core/ui/app_toast.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Full-screen blocking page shown when [MigrationGuard] refuses startup due to:
/// - a newer database opened by an older client (downgrade guard), or
/// - a failed schema upgrade / post-migration integrity check (recovery page
///   with one-click export of the pre-migration `.jmbak` snapshot).
///
/// Intentionally provides no way to dismiss or enter the main inventory UI.
class MigrationBlockedScreen extends StatefulWidget {
  const MigrationBlockedScreen({
    super.key,
    required this.error,
    required this.isAndroid,
    this.isIOS = false,
    this.platformIO = const DartPlatformIO(),
  });

  final MigrationBlockedException error;
  final bool isAndroid;
  final bool isIOS;
  final PlatformIO platformIO;

  bool get isMobile => isAndroid || isIOS;

  @override
  State<MigrationBlockedScreen> createState() => _MigrationBlockedScreenState();
}

class _MigrationBlockedScreenState extends State<MigrationBlockedScreen> {
  bool _isExporting = false;

  Future<void> _exportSnapshot() async {
    final snapshotPath = widget.error.preMigrationSnapshotPath;
    if (snapshotPath == null || _isExporting) return;

    final l10n = AppLocalizations.of(context)!;
    setState(() => _isExporting = true);
    try {
      final exportedPath = await MigrationGuard.exportPreMigrationSnapshot(
        snapshotPath: snapshotPath,
        platformIO: widget.platformIO,
        isAndroid: widget.isMobile,
        dialogTitle: l10n.migrationExportSnapshotDialogTitle,
        shareSubject: l10n.migrationExportSnapshotShareSubject,
      );
      if (!mounted) return;
      if (exportedPath != null) {
        final fileName = p.basename(exportedPath);
        _showSnackBar(
          widget.isMobile
              ? l10n.migrationExportSnapshotSuccessAndroid(fileName)
              : l10n.migrationExportSnapshotSuccessWindows(fileName),
        );
      }
    } catch (error) {
      if (!mounted) return;
      _showSnackBar(
        l10n.migrationExportSnapshotFailed(error.toString()),
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  void _showSnackBar(String message, {bool isError = false}) {
    showAppToast(context, message, isError: isError);
  }

  String? _combinedTechnicalDetails() {
    final parts = <String>[
      if (widget.error.detail != null && widget.error.detail!.trim().isNotEmpty)
        widget.error.detail!.trim(),
      if (widget.error.rollbackDetail != null &&
          widget.error.rollbackDetail!.trim().isNotEmpty)
        widget.error.rollbackDetail!.trim(),
    ];
    if (parts.isEmpty) return null;
    return parts.join('\n\n');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDowngrade = widget.error.isDowngrade;
    final showRollbackBanner =
        widget.error.reason != MigrationBlockReason.preMigrationSnapshotFailed;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: colorScheme.surfaceContainerLowest,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Text(
            isDowngrade
                ? l10n.migrationDowngradeTitle
                : l10n.migrationRecoveryTitle,
          ),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  _buildHeaderBanner(
                    l10n: l10n,
                    theme: theme,
                    colorScheme: colorScheme,
                    isDowngrade: isDowngrade,
                  ),
                  const SizedBox(height: 16),
                  if (isDowngrade)
                    _buildInfoCard(
                      theme: theme,
                      colorScheme: colorScheme,
                      icon: Icons.system_update_alt_outlined,
                      title: l10n.migrationDowngradeGuidanceTitle,
                      body: widget.isIOS
                          ? l10n.migrationDowngradeGuidanceBodyIos
                          : widget.isAndroid
                              ? l10n.migrationDowngradeGuidanceBodyAndroid
                              : l10n.migrationDowngradeGuidanceBodyWindows,
                    )
                  else ...[
                    if (showRollbackBanner) ...[
                      _buildRollbackStatusBanner(
                        l10n: l10n,
                        theme: theme,
                        colorScheme: colorScheme,
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (widget.error.preMigrationSnapshotPath != null) ...[
                      FilledButton.icon(
                        key: const Key('migration_export_snapshot_button'),
                        onPressed: _isExporting ? null : _exportSnapshot,
                        icon: _isExporting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.download_outlined),
                        label: Text(l10n.migrationExportSnapshotButton),
                      ),
                      const SizedBox(height: 16),
                    ],
                    _buildInfoCard(
                      theme: theme,
                      colorScheme: colorScheme,
                      icon: Icons.history_outlined,
                      title: l10n.migrationRollbackGuidanceTitle,
                      body: widget.error.reason ==
                              MigrationBlockReason.preMigrationSnapshotFailed
                          ? l10n.migrationSnapshotAbortedGuidanceBody
                          : l10n.migrationRollbackGuidanceBody,
                    ),
                    if (_combinedTechnicalDetails() case final detail?) ...[
                      const SizedBox(height: 16),
                      _buildDetailBox(
                        l10n: l10n,
                        theme: theme,
                        colorScheme: colorScheme,
                        detail: detail,
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderBanner({
    required AppLocalizations l10n,
    required ThemeData theme,
    required ColorScheme colorScheme,
    required bool isDowngrade,
  }) {
    final containerColor = isDowngrade
        ? colorScheme.tertiaryContainer
        : colorScheme.errorContainer;
    final foregroundColor = isDowngrade
        ? colorScheme.onTertiaryContainer
        : colorScheme.onErrorContainer;

    return Container(
      key: Key(
        isDowngrade
            ? 'migration_downgrade_banner'
            : 'migration_recovery_banner',
      ),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: containerColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isDowngrade
                    ? Icons.block_outlined
                    : Icons.error_outline_rounded,
                color: foregroundColor,
                size: 28,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  isDowngrade
                      ? l10n.migrationDowngradeHeadline
                      : l10n.migrationRecoveryHeadline,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: foregroundColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (!isDowngrade) ...[
            Text(
              l10n.migrationRecoveryVersionSummary(
                widget.error.databaseSchemaVersion,
                widget.error.appSchemaVersion,
              ),
              style: theme.textTheme.labelLarge?.copyWith(
                color: foregroundColor,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
          ],
          Text(
            l10n.localizeMigrationBlockReason(widget.error),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: foregroundColor,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRollbackStatusBanner({
    required AppLocalizations l10n,
    required ThemeData theme,
    required ColorScheme colorScheme,
  }) {
    final safe = widget.error.databaseRestored;
    final bgColor = safe
        ? colorScheme.primaryContainer.withValues(alpha: 0.65)
        : colorScheme.errorContainer.withValues(alpha: 0.7);
    final fgColor = safe
        ? colorScheme.onPrimaryContainer
        : colorScheme.onErrorContainer;
    final noticeText = widget.error.databaseRestored
        ? l10n.migrationRollbackRestoredNotice
        : l10n.migrationRollbackFailedNotice;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            safe ? Icons.verified_user_outlined : Icons.warning_amber_rounded,
            color: fgColor,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              noticeText,
              style: theme.textTheme.bodySmall?.copyWith(
                color: fgColor,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoCard({
    required ThemeData theme,
    required ColorScheme colorScheme,
    required IconData icon,
    required String title,
    required String body,
  }) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              body,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.55,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailBox({
    required AppLocalizations l10n,
    required ThemeData theme,
    required ColorScheme colorScheme,
    required String detail,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.migrationTechnicalDetailLabel,
            style: theme.textTheme.labelMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          SelectableText(
            detail,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontFamily: 'monospace',
            ),
          ),
        ],
      ),
    );
  }
}
