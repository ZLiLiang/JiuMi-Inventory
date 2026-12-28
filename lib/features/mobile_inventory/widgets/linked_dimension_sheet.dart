import 'package:jiumi_inventory/core/theme/app_tokens.dart';
import 'package:jiumi_inventory/features/shared/linked_dimension_picker.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Opens a Bottom Sheet listing existing active Colors for `(warehouseId, itemCode)`
/// or a clear empty-state hint when no linked Colors exist.
Future<String?> showLinkedColorSheet({
  required BuildContext context,
  required LinkedPickerContext pickerContext,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final l10n = AppLocalizations.of(sheetContext)!;
      return _LinkedSheetContainer(
        key: const Key('mobile_linked_color_sheet'),
        title: pickerContext.colorPickerTitle(l10n),
        child: LinkedColorPickerBody(
          pickerContext: pickerContext,
          keyPrefix: 'mobile',
          onSelected: (color) => Navigator.of(sheetContext).pop(color),
        ),
      );
    },
  );
}

/// Opens a Bottom Sheet listing existing active Sizes strictly for
/// `(warehouseId, itemCode, color)`, or a clear empty-state hint.
Future<String?> showLinkedSizeSheet({
  required BuildContext context,
  required LinkedPickerContext pickerContext,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final l10n = AppLocalizations.of(sheetContext)!;
      return _LinkedSheetContainer(
        key: const Key('mobile_linked_size_sheet'),
        title: pickerContext.sizePickerTitle(l10n),
        child: LinkedSizePickerBody(
          pickerContext: pickerContext,
          keyPrefix: 'mobile',
          onSelected: (size) => Navigator.of(sheetContext).pop(size),
        ),
      );
    },
  );
}

class _LinkedSheetContainer extends StatelessWidget {
  const _LinkedSheetContainer({
    super.key,
    required this.title,
    required this.child,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = context.appTokens;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        border: Border(top: BorderSide(color: tokens.hairlineBorder)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(
              top: AppSpacing.sm,
              bottom: AppSpacing.xs,
            ),
            child: Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: tokens.hairlineBorder,
                  borderRadius: AppRadius.pillBorder,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.xs,
              AppSpacing.sm,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: tokens.primaryLabel,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.closeButton),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),
          Flexible(child: child),
        ],
      ),
    );
  }
}
