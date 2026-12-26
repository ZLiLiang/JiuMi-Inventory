import 'package:jiumi_inventory/core/ui/app_toast.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:jiumi_inventory/services/update/update_platform_installer.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the "下载完成，是否立即替换更新" modal dialog after SHA-256
/// verification succeeds.
Future<void> showUpdateReadyToInstallDialog({
  required BuildContext context,
  required UpdateController controller,
}) async {
  final cached = controller.verifiedCachedPackage;
  if (cached == null) {
    controller.deferInstall();
    return;
  }

  final l10n = AppLocalizations.of(context)!;
  final action = await showDialog<_UpdateReadyAction>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      final colorScheme = theme.colorScheme;
      return AlertDialog(
        key: const Key('update_ready_dialog'),
        title: Row(
          children: [
            Icon(
              Icons.verified_outlined,
              color: colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(l10n.updateReadyDialogTitle)),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(
            l10n.updateReadyDialogBody(cached.version),
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.55),
          ),
        ),
        actions: [
          TextButton(
            key: const Key('update_ready_later_button'),
            onPressed: () =>
                Navigator.of(dialogContext).pop(_UpdateReadyAction.later),
            child: Text(l10n.updateReadyInstallLaterButton),
          ),
          FilledButton(
            key: const Key('update_ready_install_button'),
            onPressed: () =>
                Navigator.of(dialogContext).pop(_UpdateReadyAction.installNow),
            child: Text(l10n.updateReadyInstallNowButton),
          ),
        ],
      );
    },
  );

  switch (action) {
    case _UpdateReadyAction.installNow:
      final result = await controller.installVerifiedUpdate();
      if (!context.mounted) return;
      if (result.kind == UpdateInstallOutcomeKind.failed ||
          result.kind == UpdateInstallOutcomeKind.unsupported) {
        showAppToast(
          context,
          l10n.updateErrorInstallFailed,
          isError: true,
        );
      }
    case _UpdateReadyAction.later:
    case null:
      controller.deferInstall();
  }
}

enum _UpdateReadyAction {
  installNow,
  later,
}
