import 'dart:async';

import 'package:jiumi_inventory/core/ui/app_toast.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:jiumi_inventory/services/update/update_platform_installer.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the Chinese Android "允许安装未知应用" permission guidance dialog and
/// lets the user open system settings and resume installing the already-verified
/// APK in one tap upon returning, without re-downloading.
Future<void> showAndroidUnknownSourcesDialog({
  required BuildContext context,
  required UpdateController controller,
}) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => _AndroidUnknownSourcesDialog(
      controller: controller,
    ),
  );
}

class _AndroidUnknownSourcesDialog extends StatefulWidget {
  const _AndroidUnknownSourcesDialog({required this.controller});

  final UpdateController controller;

  @override
  State<_AndroidUnknownSourcesDialog> createState() =>
      _AndroidUnknownSourcesDialogState();
}

class _AndroidUnknownSourcesDialogState
    extends State<_AndroidUnknownSourcesDialog> with WidgetsBindingObserver {
  bool _openedSettings = false;
  bool _permissionReady = false;
  bool _stillDenied = false;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _openedSettings) {
      unawaited(_refreshPermissionStatus());
    }
  }

  Future<void> _refreshPermissionStatus() async {
    final granted = await widget.controller.canRequestPackageInstalls();
    if (!mounted) return;
    setState(() {
      _permissionReady = granted;
      if (granted) {
        _stillDenied = false;
      }
    });
  }

  Future<void> _handleOpenSettings() async {
    if (_isBusy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _isBusy = true;
      _stillDenied = false;
    });
    final opened = await widget.controller.openUnknownSourcesSettings();
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      if (opened) {
        _openedSettings = true;
      }
    });
    if (!opened) {
      showAppToast(
        context,
        l10n.updateUnknownSourcesOpenSettingsFailedSnack,
        isError: true,
      );
    }
  }

  Future<void> _handleResumeInstall() async {
    if (_isBusy) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _isBusy = true;
      _stillDenied = false;
    });
    final result = await widget.controller.installVerifiedUpdate();
    if (!mounted) return;
    switch (result.kind) {
      case UpdateInstallOutcomeKind.launched:
        Navigator.of(context).pop();
      case UpdateInstallOutcomeKind.needsUnknownSourcesPermission:
        setState(() {
          _isBusy = false;
          _permissionReady = false;
          _stillDenied = true;
        });
      case UpdateInstallOutcomeKind.failed:
      case UpdateInstallOutcomeKind.unsupported:
        Navigator.of(context).pop();
        showAppToast(
          context,
          l10n.updateErrorInstallFailed,
          isError: true,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final version = widget.controller.verifiedCachedPackage?.version ??
        widget.controller.availableRelease?.version.normalized ??
        '';

    return AlertDialog(
      key: const Key('unknown_sources_guidance_dialog'),
      title: Row(
        children: [
          Icon(
            Icons.admin_panel_settings_outlined,
            color: colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(l10n.updateUnknownSourcesDialogTitle)),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.updateUnknownSourcesDialogBody,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.55),
            ),
            if (_permissionReady) ...[
              const SizedBox(height: 12),
              _StatusHintBox(
                icon: Icons.check_circle_outline,
                backgroundColor: colorScheme.primaryContainer,
                foregroundColor: colorScheme.onPrimaryContainer,
                text: l10n.updateUnknownSourcesPermissionReadyHint(version),
              ),
            ] else if (_stillDenied) ...[
              const SizedBox(height: 12),
              _StatusHintBox(
                icon: Icons.info_outline,
                backgroundColor: colorScheme.errorContainer,
                foregroundColor: colorScheme.onErrorContainer,
                text: l10n.updateUnknownSourcesStillDeniedHint,
              ),
            ] else if (_openedSettings) ...[
              const SizedBox(height: 12),
              _StatusHintBox(
                icon: Icons.touch_app_outlined,
                backgroundColor: colorScheme.secondaryContainer,
                foregroundColor: colorScheme.onSecondaryContainer,
                text: l10n.updateUnknownSourcesDialogReturnHint(version),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('unknown_sources_cancel_button'),
          onPressed: _isBusy ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.updateDialogLaterButton),
        ),
        if (_openedSettings)
          TextButton(
            key: const Key('unknown_sources_reopen_settings_button'),
            onPressed: _isBusy ? null : _handleOpenSettings,
            child: Text(l10n.updateUnknownSourcesReopenSettingsButton),
          ),
        if (!_openedSettings)
          FilledButton(
            key: const Key('unknown_sources_open_settings_button'),
            onPressed: _isBusy ? null : _handleOpenSettings,
            child: Text(l10n.updateUnknownSourcesOpenSettingsButton),
          )
        else
          FilledButton(
            key: const Key('unknown_sources_resume_install_button'),
            onPressed: _isBusy ? null : _handleResumeInstall,
            child: Text(l10n.updateUnknownSourcesResumeInstallButton),
          ),
      ],
    );
  }
}

class _StatusHintBox extends StatelessWidget {
  const _StatusHintBox({
    required this.icon,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.text,
  });

  final IconData icon;
  final Color backgroundColor;
  final Color foregroundColor;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: foregroundColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: foregroundColor,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
