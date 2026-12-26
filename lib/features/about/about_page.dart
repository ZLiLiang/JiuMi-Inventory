import 'package:flutter/services.dart';
import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/ui/app_toast.dart';
import 'package:jiumi_inventory/domain/update/semantic_version.dart';
import 'package:jiumi_inventory/features/update/update_available_dialog.dart';
import 'package:jiumi_inventory/features/update/update_ready_dialog.dart';
import 'package:jiumi_inventory/features/update/update_ui_helpers.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/dialog_components.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:material_ui/material_ui.dart';

/// Shared navigation helper for opening Settings → About on Windows, Android,
/// and iOS.
Future<void> openAboutPage({
  required BuildContext context,
  required AppBuildInfo appBuildInfo,
  required int schemaVersion,
  required String deviceId,
  required StorageMode storageMode,
  UpdateController? updateController,
}) async {
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (context) => AboutPage(
        appBuildInfo: appBuildInfo,
        schemaVersion: schemaVersion,
        deviceId: deviceId,
        storageMode: storageMode,
        updateController: updateController,
      ),
    ),
  );
}

/// Dual-platform "Settings → About" page (ADR 0003 & ADR 0004).
///
/// Displays app version (`v<semver> (<build>)`), SQLite `schema_version`,
/// one-tap copyable `device_id`, storage mode, optional release update check
/// controls, and static offline upgrade guidance.
class AboutPage extends StatelessWidget {
  const AboutPage({
    super.key,
    required this.appBuildInfo,
    required this.schemaVersion,
    required this.deviceId,
    required this.storageMode,
    this.updateController,
  });

  final AppBuildInfo appBuildInfo;
  final int schemaVersion;
  final String deviceId;
  final StorageMode storageMode;
  final UpdateController? updateController;

  Future<void> _copyDeviceId(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    await Clipboard.setData(ClipboardData(text: deviceId));
    if (!context.mounted) return;
    showAppToast(context, l10n.aboutDeviceIdCopiedSnack);
  }

  Future<void> _handleManualCheck(
    BuildContext context,
    UpdateController controller,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final outcome = await controller.checkForUpdates(manual: true);
    if (!context.mounted) return;
    switch (outcome.kind) {
      case UpdateCheckOutcomeKind.upToDate:
        showAppToast(context, l10n.updateUpToDateSnack);
      case UpdateCheckOutcomeKind.updateAvailable:
        final release = outcome.release;
        if (release != null) {
          await showUpdateAvailableDialog(
            context: context,
            controller: controller,
            release: release,
          );
        }
      case UpdateCheckOutcomeKind.error:
        // Error banner with browser fallback button is rendered inline in the card.
        break;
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
        title: Text(l10n.aboutPageTitle),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                _buildBrandCard(l10n, theme, colorScheme),
                const SizedBox(height: 16),
                _buildMetadataCard(context, l10n, theme, colorScheme),
                if (updateController != null) ...[
                  const SizedBox(height: 16),
                  _buildUpdateCard(
                    context,
                    updateController!,
                    l10n,
                    theme,
                    colorScheme,
                  ),
                ],
                const SizedBox(height: 16),
                _buildOfflineUpgradeCard(l10n, theme, colorScheme),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBrandCard(
    AppLocalizations l10n,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    return _AboutCard(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.inventory_2_outlined,
                color: colorScheme.onPrimaryContainer,
                size: 24,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                l10n.appTitle,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetadataCard(
    BuildContext context,
    AppLocalizations l10n,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    return _AboutCard(
      child: Column(
        children: [
          _MetadataRow(
            key: const Key('about_app_version_row'),
            label: l10n.aboutAppVersionLabel,
            value: appBuildInfo.formattedVersion,
            tabular: true,
          ),
          _buildDivider(colorScheme),
          _MetadataRow(
            key: const Key('about_schema_version_row'),
            label: l10n.aboutSchemaVersionLabel,
            value: l10n.aboutSchemaVersionValue(schemaVersion),
            tabular: true,
          ),
          _buildDivider(colorScheme),
          _MetadataRow(
            key: const Key('about_storage_mode_row'),
            label: l10n.aboutStorageModeLabel,
            value: l10n.localizeAboutStorageMode(storageMode),
          ),
          _buildDivider(colorScheme),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.aboutDeviceIdLabel,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        deviceId,
                        key: const Key('about_device_id_value'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: l10n.aboutCopyDeviceIdTooltip,
                  child: OutlinedButton.icon(
                    key: const Key('about_copy_device_id_button'),
                    onPressed: () => _copyDeviceId(context),
                    icon: const Icon(Icons.copy_outlined, size: 16),
                    label: Text(l10n.aboutCopyDeviceIdButton),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleInstallCached(
    BuildContext context,
    UpdateController controller,
  ) {
    return performUpdateInstall(
      context: context,
      controller: controller,
    );
  }

  ({
    String statusSummary,
    bool highlightStatus,
    String buttonLabel,
    VoidCallback? onPrimaryPressed,
    bool showSpinner,
    IconData? buttonIcon,
    bool showSecondaryRecheck,
    bool showSecondaryCancel,
  }) _resolveUpdateCardViewModel({
    required BuildContext context,
    required UpdateController controller,
    required AppLocalizations l10n,
    required bool isIos,
  }) {
    final verifiedCached = controller.verifiedCachedPackage;
    final available = controller.hasUnreadUpdateBadge
        ? controller.availableRelease
        : null;
    final cachedVersion = verifiedCached != null
        ? SemanticVersion.tryParse(verifiedCached.version)
        : null;
    final hasNewerAvailableThanCache = available != null &&
        (cachedVersion == null || available.version > cachedVersion);
    final showReadyCacheAsPrimary =
        verifiedCached != null && !isIos && !hasNewerAvailableThanCache;
    final progress = controller.downloadProgress;

    switch (controller.status) {
      case UpdateStatus.checking:
        return (
          statusSummary: l10n.updateCurrentVersionSummary(
            appBuildInfo.formattedVersion,
          ),
          highlightStatus: false,
          buttonLabel: l10n.updateCheckingButton,
          onPrimaryPressed: null,
          showSpinner: true,
          buttonIcon: null,
          showSecondaryRecheck: false,
          showSecondaryCancel: false,
        );
      case UpdateStatus.verifying:
        return (
          statusSummary: l10n.updateVerifyingTitle,
          highlightStatus: true,
          buttonLabel: l10n.updateVerifyingButton,
          onPrimaryPressed: null,
          showSpinner: true,
          buttonIcon: null,
          showSecondaryRecheck: false,
          showSecondaryCancel: true,
        );
      case UpdateStatus.downloading:
        final ver = controller.downloadingVersion ??
            available?.version.normalized ??
            '';
        final percent = progress?.percent;
        return (
          statusSummary: l10n.updateDownloadingTitle(ver),
          highlightStatus: true,
          buttonLabel: percent != null
              ? l10n.updateDownloadingButtonWithPercent(percent)
              : l10n.updateDownloadingButton,
          onPrimaryPressed: null,
          showSpinner: true,
          buttonIcon: null,
          showSecondaryRecheck: false,
          showSecondaryCancel: true,
        );
      case UpdateStatus.installing:
        return (
          statusSummary: verifiedCached != null
              ? l10n.updateReadySummary(verifiedCached.version)
              : l10n.updateCurrentVersionSummary(appBuildInfo.formattedVersion),
          highlightStatus: verifiedCached != null,
          buttonLabel: verifiedCached != null
              ? l10n.updateInstallNowButtonWithVersion(verifiedCached.version)
              : l10n.updateCheckButton,
          onPrimaryPressed: null,
          showSpinner: true,
          buttonIcon: null,
          showSecondaryRecheck: false,
          showSecondaryCancel: false,
        );
      case UpdateStatus.idle:
      case UpdateStatus.available:
      case UpdateStatus.readyToInstall:
      case UpdateStatus.error:
        if (showReadyCacheAsPrimary) {
          return (
            statusSummary: l10n.updateReadySummary(verifiedCached.version),
            highlightStatus: true,
            buttonLabel: l10n.updateInstallNowButtonWithVersion(
              verifiedCached.version,
            ),
            onPrimaryPressed: () => _handleInstallCached(context, controller),
            showSpinner: false,
            buttonIcon: Icons.install_desktop_outlined,
            showSecondaryRecheck: true,
            showSecondaryCancel: false,
          );
        }
        if (available != null) {
          return (
            statusSummary: l10n.updateAvailableSummary(
              available.version.normalized,
            ),
            highlightStatus: true,
            buttonLabel: isIos
                ? l10n.updateOpenDownloadPageButtonWithVersion(
                    available.version.normalized,
                  )
                : l10n.updateActionButtonWithVersion(
                    available.version.normalized,
                  ),
            onPrimaryPressed: () => showUpdateAvailableDialog(
              context: context,
              controller: controller,
              release: available,
            ),
            showSpinner: false,
            buttonIcon: isIos ? Icons.open_in_new : Icons.download_outlined,
            showSecondaryRecheck: true,
            showSecondaryCancel: false,
          );
        }
        return (
          statusSummary: l10n.updateCurrentVersionSummary(
            appBuildInfo.formattedVersion,
          ),
          highlightStatus: false,
          buttonLabel: l10n.updateCheckButton,
          onPrimaryPressed: () => _handleManualCheck(context, controller),
          showSpinner: false,
          buttonIcon: Icons.refresh,
          showSecondaryRecheck: false,
          showSecondaryCancel: false,
        );
    }
  }

  Widget _buildUpdateCard(
    BuildContext context,
    UpdateController controller,
    AppLocalizations l10n,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final isIos = storageMode == StorageMode.iosPrivate;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final isDownloading = controller.status == UpdateStatus.downloading;
        final isVerifying = controller.status == UpdateStatus.verifying;
        final isBusy = controller.status == UpdateStatus.checking ||
            isDownloading ||
            isVerifying ||
            controller.status == UpdateStatus.installing;
        final error = controller.lastError;
        final progress = controller.downloadProgress;
        final vm = _resolveUpdateCardViewModel(
          context: context,
          controller: controller,
          l10n: l10n,
          isIos: isIos,
        );

        return _AboutCard(
          child: Column(
            key: const Key('about_software_update_card'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.system_update_alt_outlined,
                          size: 20,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l10n.updateCardTitle,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (vm.showSecondaryRecheck)
                          TextButton.icon(
                            key: const Key('about_recheck_update_button'),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            onPressed: () =>
                                _handleManualCheck(context, controller),
                            icon: const Icon(Icons.refresh, size: 16),
                            label: Text(l10n.updateRecheckButton),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            vm.statusSummary,
                            key: const Key('about_update_status_text'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: vm.highlightStatus
                                  ? colorScheme.primary
                                  : colorScheme.onSurfaceVariant,
                              fontWeight: vm.highlightStatus
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        if (vm.showSecondaryCancel) ...[
                          TextButton(
                            key: const Key('about_cancel_download_button'),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: controller.cancelDownload,
                            child: Text(l10n.updateCancelDownloadButton),
                          ),
                          const SizedBox(width: 4),
                        ],
                        FilledButton.tonalIcon(
                          key: const Key('about_check_update_button'),
                          onPressed: vm.onPrimaryPressed,
                          icon: vm.showSpinner
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(vm.buttonIcon ?? Icons.refresh, size: 18),
                          label: Text(vm.buttonLabel),
                        ),
                      ],
                    ),
                    if (isDownloading || isVerifying) ...[
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: isVerifying ? null : progress?.ratio,
                          minHeight: 5,
                        ),
                      ),
                      if (isDownloading && progress != null) ...[
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              formatUpdateDownloadProgress(l10n, progress),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            if (progress.percent != null)
                              Text(
                                l10n.updateDownloadProgressPercent(
                                  progress.percent!,
                                ),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.primary,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                    if (error != null && !isBusy) ...[
                      const SizedBox(height: 12),
                      DialogErrorBanner(
                        key: const Key('about_update_error_banner'),
                        message: l10n.localizeUpdateError(error),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: OutlinedButton.icon(
                          key: const Key('about_open_release_page_button'),
                          onPressed: () => openReleasePageWithFeedback(
                            context: context,
                            controller: controller,
                          ),
                          icon: const Icon(Icons.open_in_new, size: 16),
                          label: Text(l10n.updateOpenInBrowserFallbackButton),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              _buildDivider(colorScheme),
              SwitchListTile(
                key: const Key('about_auto_check_switch'),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                title: Text(
                  l10n.updateAutoCheckSwitchTitle,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
                subtitle: Text(
                  l10n.updateAutoCheckSwitchSubtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                value: controller.preferences.autoCheckOnStartup,
                onChanged: (value) => controller.setAutoCheckOnStartup(value),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildOfflineUpgradeCard(
    AppLocalizations l10n,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    return _AboutCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.upgrade_outlined,
                  size: 20,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  l10n.aboutOfflineUpgradeTitle,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              l10n.localizeAboutOfflineUpgradeBody(storageMode),
              key: const Key('about_offline_upgrade_body'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDivider(ColorScheme colorScheme) {
    return Divider(
      height: 1,
      indent: 16,
      endIndent: 16,
      color: colorScheme.outlineVariant.withValues(alpha: 0.5),
    );
  }
}

class _AboutCard extends StatelessWidget {
  const _AboutCard({required this.child});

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
      child: child,
    );
  }
}

class _MetadataRow extends StatelessWidget {
  const _MetadataRow({
    super.key,
    required this.label,
    required this.value,
    this.tabular = false,
  });

  final String label;
  final String value;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                fontFeatures:
                    tabular ? const [FontFeature.tabularFigures()] : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
