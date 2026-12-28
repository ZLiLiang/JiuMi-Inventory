import 'package:jiumi_inventory/core/theme/app_tokens.dart';
import 'package:jiumi_inventory/domain/inventory/dimension_normalizer.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Trailing dropdown trigger embedded inside a Color or Size text field.
class LinkedPickerTriggerButton extends StatelessWidget {
  const LinkedPickerTriggerButton({
    super.key,
    required this.label,
    required this.highlighted,
    required this.onPressed,
    this.compact = false,
    this.isOpen = false,
  });

  final String label;
  final bool highlighted;
  final VoidCallback onPressed;
  final bool compact;
  final bool isOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.appTokens;

    final backgroundColor = highlighted ? tokens.brandTint : tokens.subtleFill;
    final foregroundColor =
        highlighted ? tokens.onBrandTint : tokens.secondaryLabel;
    final borderColor = highlighted
        ? tokens.brandFill.withValues(alpha: 0.35)
        : tokens.hairlineBorder;

    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.xs,
        right: compact ? 6 : AppSpacing.sm,
      ),
      child: Material(
        color: backgroundColor,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.chipBorder,
          side: BorderSide(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 6 : AppSpacing.sm,
              vertical: 6,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: foregroundColor,
                    fontWeight: highlighted ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  isOpen
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down,
                  size: 16,
                  color: foregroundColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens a Bottom Sheet listing existing active Colors for `(warehouseId, itemCode)`
/// or a clear empty-state hint when no linked Colors exist.
Future<String?> showLinkedColorSheet({
  required BuildContext context,
  required LinkedStyleStock? linkedStyle,
  required String currentItemCode,
  required String currentColor,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final l10n = AppLocalizations.of(sheetContext)!;
      final theme = Theme.of(sheetContext);
      final tokens = sheetContext.appTokens;
      final trimmedCode = currentItemCode.trim();
      final currentColorNorm = DimensionNormalizer.normalizeColor(currentColor).norm;
      final colors = linkedStyle?.colors ?? const <LinkedColorSummary>[];

      final String title;
      if (linkedStyle != null) {
        title = l10n.linkedColorPickerTitle(linkedStyle.itemCode);
      } else if (trimmedCode.isNotEmpty) {
        title = l10n.linkedColorPickerNewStyleTitle(trimmedCode);
      } else {
        title = l10n.linkedColorPickerNoItemCodeTitle;
      }

      Widget body;
      if (linkedStyle == null || colors.isEmpty) {
        final emptyMessage = trimmedCode.isEmpty
            ? l10n.linkedColorPickerEmptyNoItemCode
            : l10n.linkedColorPickerEmptyNewStyle(trimmedCode);
        body = _SheetEmptyState(message: emptyMessage);
      } else {
        body = ListView.separated(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          itemCount: colors.length,
          separatorBuilder: (_, _) => Divider(
            height: 1,
            thickness: 1,
            color: tokens.hairlineBorder,
          ),
          itemBuilder: (context, index) {
            final entry = colors[index];
            final isSelected =
                currentColorNorm.isNotEmpty && entry.colorNorm == currentColorNorm;
            return InkWell(
              key: Key('mobile_linked_color_option_${entry.color}'),
              onTap: () => Navigator.of(sheetContext).pop(entry.color),
              child: Container(
                color: isSelected ? tokens.brandTint : null,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.md,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  entry.color,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    color: isSelected
                                        ? tokens.onBrandTint
                                        : tokens.primaryLabel,
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (isSelected) ...[
                                const SizedBox(width: AppSpacing.xs),
                                Icon(
                                  Icons.check,
                                  size: 18,
                                  color: tokens.onBrandTint,
                                ),
                              ],
                            ],
                          ),
                          if (entry.sizes.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              l10n.linkedColorSizesPreview(
                                entry.sizes.join(' / '),
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: tokens.secondaryLabel,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    _OnHandQuantityBadge(
                      quantity: entry.totalOnHandQuantity,
                      zeroKey: Key(
                        'mobile_linked_zero_stock_badge_${entry.color}',
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      }

      return _LinkedSheetContainer(
        key: const Key('mobile_linked_color_sheet'),
        title: title,
        child: body,
      );
    },
  );
}

/// Opens a Bottom Sheet listing existing active Sizes strictly for
/// `(warehouseId, itemCode, color)`, or a clear empty-state hint.
Future<String?> showLinkedSizeSheet({
  required BuildContext context,
  required LinkedStyleStock? linkedStyle,
  required String currentItemCode,
  required String currentColor,
  required String currentSize,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final l10n = AppLocalizations.of(sheetContext)!;
      final theme = Theme.of(sheetContext);
      final tokens = sheetContext.appTokens;
      final trimmedCode = currentItemCode.trim();
      final trimmedColor = currentColor.trim();
      final currentSizeNorm = DimensionNormalizer.normalizeSize(currentSize).norm;
      final sizes = linkedStyle == null || trimmedColor.isEmpty
          ? const <LinkedSizeEntry>[]
          : linkedStyle.sizesForColor(trimmedColor);

      final String title;
      if (linkedStyle != null && trimmedColor.isNotEmpty) {
        title = l10n.linkedSizePickerTitle(linkedStyle.itemCode, trimmedColor);
      } else if (linkedStyle != null) {
        title = l10n.linkedSizePickerStyleOnlyTitle(linkedStyle.itemCode);
      } else {
        title = l10n.linkedSizePickerNoLinkedTitle;
      }

      Widget body;
      if (linkedStyle == null) {
        final emptyMessage = trimmedCode.isEmpty
            ? l10n.linkedSizePickerEmptyNoItemCode
            : l10n.linkedSizePickerEmptyNewStyle(trimmedCode);
        body = _SheetEmptyState(message: emptyMessage);
      } else if (trimmedColor.isEmpty) {
        body = _SheetEmptyState(
          message: l10n.linkedSizePickerEmptyNoColor(linkedStyle.itemCode),
        );
      } else if (sizes.isEmpty) {
        body = _SheetEmptyState(
          message: l10n.linkedSizePickerEmptyNewColor(
            linkedStyle.itemCode,
            trimmedColor,
          ),
        );
      } else {
        body = ListView.separated(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          itemCount: sizes.length,
          separatorBuilder: (_, _) => Divider(
            height: 1,
            thickness: 1,
            color: tokens.hairlineBorder,
          ),
          itemBuilder: (context, index) {
            final entry = sizes[index];
            final entrySizeNorm =
                DimensionNormalizer.normalizeSize(entry.size).norm;
            final isSelected =
                currentSizeNorm.isNotEmpty && entrySizeNorm == currentSizeNorm;
            return InkWell(
              key: Key('mobile_linked_size_option_${entry.size}'),
              onTap: () => Navigator.of(sheetContext).pop(entry.size),
              child: Container(
                color: isSelected ? tokens.brandTint : null,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.md,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              entry.size,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: isSelected
                                    ? tokens.onBrandTint
                                    : tokens.primaryLabel,
                                fontWeight: isSelected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                          if (isSelected) ...[
                            const SizedBox(width: AppSpacing.xs),
                            Icon(
                              Icons.check,
                              size: 18,
                              color: tokens.onBrandTint,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    _OnHandQuantityBadge(
                      quantity: entry.onHandQuantity,
                      zeroKey: Key(
                        'mobile_linked_zero_stock_badge_${entry.size}',
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      }

      return _LinkedSheetContainer(
        key: const Key('mobile_linked_size_sheet'),
        title: title,
        child: body,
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
            padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xs),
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

class _SheetEmptyState extends StatelessWidget {
  const _SheetEmptyState({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.appTokens;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xl,
        vertical: AppSpacing.xxl,
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: tokens.secondaryLabel,
        ),
      ),
    );
  }
}

class _OnHandQuantityBadge extends StatelessWidget {
  const _OnHandQuantityBadge({
    required this.quantity,
    required this.zeroKey,
  });

  final int quantity;
  final Key zeroKey;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = context.appTokens;
    final isZero = quantity == 0;

    return Container(
      key: isZero ? zeroKey : null,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: isZero ? tokens.warningTint : tokens.subtleFill,
        borderRadius: AppRadius.chipBorder,
        border: isZero ? null : Border.all(color: tokens.hairlineBorder),
      ),
      child: Text(
        l10n.linkedOnHandBadge(quantity),
        style: AppTypography.tabular(
          theme.textTheme.labelMedium?.copyWith(
            color: isZero ? tokens.onWarningTint : tokens.secondaryLabel,
            fontWeight: isZero ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
