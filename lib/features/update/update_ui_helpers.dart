import 'package:jiumi_inventory/core/ui/app_toast.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:jiumi_inventory/services/update/update_downloader.dart';
import 'package:material_ui/material_ui.dart';

/// Formats a byte count into a human-readable B / KB / MB string.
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

/// Formats an [UpdateDownloadProgress] snapshot as either `downloaded / total`
/// or just `downloaded` when the total content length is unknown.
String formatUpdateDownloadProgress(
  AppLocalizations l10n,
  UpdateDownloadProgress? progress,
) {
  final downloadedText = formatUpdatePackageSize(progress?.bytesReceived ?? 0);
  final totalBytes = progress?.totalBytes;
  if (totalBytes != null && totalBytes > 0) {
    return l10n.updateDownloadProgressDetail(
      downloadedText,
      formatUpdatePackageSize(totalBytes),
    );
  }
  return downloadedText;
}

/// Opens the release page in the system external browser and shows a localized
/// error toast if the OS launch fails.
Future<bool> openReleasePageWithFeedback({
  required BuildContext context,
  required UpdateController controller,
  Uri? url,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final opened = await controller.openReleasePageInBrowser(url);
  if (!opened && context.mounted) {
    showAppToast(
      context,
      l10n.updateErrorOpenBrowserFailed,
      isError: true,
    );
  }
  return opened;
}
