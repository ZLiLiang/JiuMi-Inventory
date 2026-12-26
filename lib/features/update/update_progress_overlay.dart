import 'dart:async';

import 'package:jiumi_inventory/features/update/update_available_dialog.dart';
import 'package:jiumi_inventory/features/update/update_ready_dialog.dart';
import 'package:jiumi_inventory/features/update/update_ui_helpers.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:material_ui/material_ui.dart';

/// Hosts the global non-blocking download/verification progress overlay above
/// all routes and triggers both the startup "发现新版本" discovery modal and
/// the "下载完成，是否立即替换更新" modal once SHA-256 verification passes.
class UpdateGlobalHost extends StatefulWidget {
  const UpdateGlobalHost({
    super.key,
    required this.controller,
    required this.isMobile,
    required this.child,
    this.navigatorKey,
  });

  final UpdateController? controller;
  final bool isMobile;
  final Widget child;
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  State<UpdateGlobalHost> createState() => _UpdateGlobalHostState();
}

class _UpdateGlobalHostState extends State<UpdateGlobalHost> {
  bool _isShowingUpdateDialog = false;
  bool _isShowingInstallDialog = false;

  @override
  void initState() {
    super.initState();
    widget.controller?.addListener(_handleControllerChanged);
    _schedulePromptsIfNeeded();
  }

  @override
  void didUpdateWidget(covariant UpdateGlobalHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_handleControllerChanged);
      widget.controller?.addListener(_handleControllerChanged);
      _schedulePromptsIfNeeded();
    }
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_handleControllerChanged);
    super.dispose();
  }

  void _handleControllerChanged() {
    if (!mounted) return;
    setState(() {});
    _schedulePromptsIfNeeded();
  }

  BuildContext? _resolveDialogContext() {
    return widget.navigatorKey?.currentState?.overlay?.context ??
        widget.navigatorKey?.currentContext ??
        (mounted ? context : null);
  }

  void _schedulePromptsIfNeeded() {
    _scheduleInstallPromptIfNeeded();
    _schedulePendingUpdatePromptIfNeeded();
  }

  void _schedulePendingUpdatePromptIfNeeded() {
    final controller = widget.controller;
    final pending = controller?.pendingPromptRelease;
    if (controller == null ||
        pending == null ||
        _isShowingUpdateDialog ||
        _isShowingInstallDialog) {
      return;
    }
    _isShowingUpdateDialog = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _isShowingUpdateDialog = false;
        return;
      }
      final currentPending = controller.pendingPromptRelease;
      final dialogContext = _resolveDialogContext();
      if (currentPending == null || dialogContext == null) {
        _isShowingUpdateDialog = false;
        return;
      }
      try {
        await showUpdateAvailableDialog(
          context: dialogContext,
          controller: controller,
          release: currentPending,
        );
      } finally {
        _isShowingUpdateDialog = false;
      }
    });
  }

  void _scheduleInstallPromptIfNeeded() {
    final controller = widget.controller;
    if (controller == null ||
        !controller.hasPendingInstallPrompt ||
        _isShowingInstallDialog) {
      return;
    }
    _isShowingInstallDialog = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _isShowingInstallDialog = false;
        return;
      }
      final dialogContext = _resolveDialogContext();
      if (!controller.hasPendingInstallPrompt || dialogContext == null) {
        _isShowingInstallDialog = false;
        return;
      }
      try {
        await showUpdateReadyToInstallDialog(
          context: dialogContext,
          controller: controller,
        );
      } finally {
        _isShowingInstallDialog = false;
      }
    });
  }

  Future<void> _handleOpenBrowser(UpdateController controller) async {
    final targetContext = _resolveDialogContext();
    if (targetContext == null) return;
    await openReleasePageWithFeedback(
      context: targetContext,
      controller: controller,
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final showProgress = controller != null && controller.isDownloadInProgress;
    final showError = controller != null && controller.hasDownloadError;

    if (!showProgress && !showError) {
      return widget.child;
    }

    return Stack(
      children: [
        widget.child,
        Positioned(
          left: widget.isMobile ? 16 : null,
          right: widget.isMobile ? 16 : 20,
          bottom: widget.isMobile ? 88 : 20,
          width: widget.isMobile ? null : 360,
          child: SafeArea(
            top: false,
            child: showProgress
                ? _UpdateProgressPill(controller: controller)
                : _UpdateDownloadErrorBanner(
                    controller: controller,
                    onOpenBrowser: () => _handleOpenBrowser(controller),
                  ),
          ),
        ),
      ],
    );
  }
}

class _UpdateProgressPill extends StatelessWidget {
  const _UpdateProgressPill({required this.controller});

  final UpdateController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isVerifying = controller.status == UpdateStatus.verifying;
    final progress = controller.downloadProgress;
    final version = controller.downloadingVersion ??
        controller.availableRelease?.version.normalized ??
        '';
    final percent = progress?.percent;
    final sizeDetail = formatUpdateDownloadProgress(l10n, progress);

    return Material(
      key: const Key('update_progress_overlay'),
      elevation: 6,
      borderRadius: BorderRadius.circular(16),
      color: colorScheme.surfaceContainerHigh,
      surfaceTintColor: colorScheme.surfaceTint,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  isVerifying
                      ? Icons.verified_user_outlined
                      : Icons.downloading_outlined,
                  size: 18,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isVerifying
                        ? l10n.updateVerifyingTitle
                        : l10n.updateDownloadingTitle(version),
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (!isVerifying && percent != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    l10n.updateDownloadProgressPercent(percent),
                    key: const Key('update_progress_percent'),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                TextButton(
                  key: const Key('update_progress_cancel_button'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: controller.cancelDownload,
                  child: Text(l10n.updateCancelDownloadButton),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: isVerifying ? null : progress?.ratio,
                minHeight: 5,
              ),
            ),
            if (!isVerifying) ...[
              const SizedBox(height: 4),
              Text(
                sizeDetail,
                key: const Key('update_progress_bytes'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _UpdateDownloadErrorBanner extends StatelessWidget {
  const _UpdateDownloadErrorBanner({
    required this.controller,
    required this.onOpenBrowser,
  });

  final UpdateController controller;
  final VoidCallback onOpenBrowser;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final error = controller.lastError!;

    return Material(
      key: const Key('update_error_overlay'),
      elevation: 6,
      borderRadius: BorderRadius.circular(16),
      color: colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 18,
                  color: colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.localizeUpdateError(error),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onErrorContainer,
                      height: 1.4,
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('update_error_overlay_close_button'),
                  iconSize: 18,
                  visualDensity: VisualDensity.compact,
                  color: colorScheme.onErrorContainer,
                  onPressed: controller.dismissDownloadError,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: const Key('update_error_overlay_browser_button'),
                  style: TextButton.styleFrom(
                    foregroundColor: colorScheme.onErrorContainer,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onOpenBrowser,
                  child: Text(l10n.updateOpenInBrowserFallbackButton),
                ),
                if (controller.availableRelease != null) ...[
                  const SizedBox(width: 4),
                  FilledButton.tonal(
                    key: const Key('update_error_overlay_retry_button'),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () =>
                        unawaited(controller.startUpdateDownload()),
                    child: Text(l10n.updateRetryDownloadButton),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
