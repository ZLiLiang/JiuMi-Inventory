import 'dart:async';

import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/ui/app_toast.dart';
import 'package:jiumi_inventory/domain/update/release_models.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:material_ui/material_ui.dart';

String formatUpdatePackageSize(int sizeBytes) {
  if (sizeBytes < 1024) {
    return '$sizeBytes B';
  }
  final kb = sizeBytes / 1024;
  if (kb < 1024) {
    return '${kb.toStringAsFixed(1)} KB';
  }
  final mb = kb / 1024;
  return '${mb.toStringAsFixed(1)} MB';
}

/// Shows the "发现新版本" modal dialog with version transition, scrollable
/// release notes, matched package size (when applicable), and actions.
Future<void> showUpdateAvailableDialog({
  required BuildContext context,
  required UpdateController controller,
  required ReleaseInfo release,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final matchedAsset = selectMatchingAsset(
    release,
    controller.storageMode,
    supportedAndroidAbis: controller.supportedAndroidAbis,
  );
  final isIos = controller.storageMode == StorageMode.iosPrivate;

  final action = await showDialog<_UpdateDialogAction>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      final colorScheme = theme.colorScheme;
      final notes = release.releaseNotes.trim().isEmpty
          ? l10n.updateDialogEmptyNotes
          : release.releaseNotes.trim();

      return AlertDialog(
        key: const Key('update_available_dialog'),
        title: Row(
          children: [
            Icon(
              Icons.system_update_alt_outlined,
              color: colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(l10n.updateDialogTitle)),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.updateDialogVersionTransition(
                        controller.currentVersion.normalized,
                        release.version.normalized,
                      ),
                      key: const Key('update_dialog_version_transition'),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onPrimaryContainer,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (matchedAsset != null && matchedAsset.sizeBytes > 0) ...[
                      const SizedBox(height: 4),
                      Text(
                        l10n.updateDialogPackageSize(
                          formatUpdatePackageSize(matchedAsset.sizeBytes),
                        ),
                        key: const Key('update_dialog_package_size'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                l10n.updateDialogNotesLabel,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.7),
                    ),
                  ),
                  child: SingleChildScrollView(
                    key: const Key('update_dialog_notes_scroll'),
                    child: Text(
                      notes,
                      style: theme.textTheme.bodySmall?.copyWith(height: 1.55),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const Key('update_dialog_skip_button'),
            onPressed: () =>
                Navigator.of(dialogContext).pop(_UpdateDialogAction.skip),
            child: Text(l10n.updateDialogSkipButton),
          ),
          TextButton(
            key: const Key('update_dialog_later_button'),
            onPressed: () =>
                Navigator.of(dialogContext).pop(_UpdateDialogAction.later),
            child: Text(l10n.updateDialogLaterButton),
          ),
          FilledButton(
            key: const Key('update_dialog_primary_button'),
            onPressed: () =>
                Navigator.of(dialogContext).pop(_UpdateDialogAction.primary),
            child: Text(
              isIos
                  ? l10n.updateOpenDownloadPageButton
                  : l10n.updatePrimaryActionButton,
            ),
          ),
        ],
      );
    },
  );

  switch (action) {
    case _UpdateDialogAction.skip:
      await controller.skipVersion(release.version);
    case _UpdateDialogAction.primary:
      controller.dismissPromptForSession();
      if (isIos) {
        final opened = await controller.openReleasePageInBrowser(
          release.releasePageUrl,
        );
        if (!opened && context.mounted) {
          showAppToast(
            context,
            l10n.updateErrorOpenBrowserFailed,
            isError: true,
          );
        }
      } else {
        unawaited(controller.startUpdateDownload(release));
      }
    case _UpdateDialogAction.later:
    case null:
      controller.dismissPromptForSession();
  }
}

enum _UpdateDialogAction {
  primary,
  later,
  skip,
}
