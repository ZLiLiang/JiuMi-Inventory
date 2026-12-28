import 'package:jiumi_inventory/core/theme/app_tokens.dart';
import 'package:jiumi_inventory/domain/inventory/dimension_normalizer.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Shared state snapshot and label/title resolution for linked Color and Size
/// pickers across Mobile and Windows stock registration forms.
class LinkedPickerContext {
  const LinkedPickerContext({
    required this.linkedStyle,
    required this.currentItemCode,
    required this.currentColor,
    required this.currentSize,
  });

  final LinkedStyleStock? linkedStyle;
  final String currentItemCode;
  final String currentColor;
  final String currentSize;

  String get trimmedItemCode => currentItemCode.trim();
  String get trimmedColor => currentColor.trim();
  String get currentColorNorm =>
      DimensionNormalizer.normalizeColor(currentColor).norm;
  String get currentSizeNorm =>
      DimensionNormalizer.normalizeSize(currentSize).norm;

  List<LinkedColorSummary> get linkedColors =>
      linkedStyle?.colors ?? const <LinkedColorSummary>[];

  List<LinkedSizeEntry> get linkedSizes =>
      linkedStyle == null || trimmedColor.isEmpty
          ? const <LinkedSizeEntry>[]
          : linkedStyle!.sizesForColor(trimmedColor);

  bool get hasLinkedColors => linkedColors.isNotEmpty;
  bool get hasLinkedSizes => linkedSizes.isNotEmpty;

  String colorTriggerLabel(AppLocalizations l10n) {
    if (hasLinkedColors) {
      return l10n.linkedColorCountLabel(linkedColors.length);
    }
    if (linkedStyle != null) {
      return l10n.linkedNoRecordLabel;
    }
    if (trimmedItemCode.isNotEmpty) {
      return l10n.linkedStyleNewBadge;
    }
    return l10n.linkedNoRecordLabel;
  }

  String sizeTriggerLabel(
    AppLocalizations l10n, {
    required bool compact,
  }) {
    if (hasLinkedSizes) {
      return l10n.linkedSizeCountLabel(linkedSizes.length);
    }
    if (linkedStyle != null && trimmedColor.isEmpty) {
      return compact
          ? l10n.linkedPickColorFirstShort
          : l10n.linkedPickColorFirstLabel;
    }
    if (linkedStyle != null && trimmedColor.isNotEmpty) {
      return compact ? l10n.linkedNewColorShort : l10n.linkedNewColorLabel;
    }
    if (trimmedItemCode.isNotEmpty) {
      return compact ? l10n.linkedNewStyleShort : l10n.linkedStyleNewBadge;
    }
    return l10n.linkedNoRecordLabel;
  }

  String colorPickerTitle(AppLocalizations l10n) {
    if (linkedStyle != null) {
      return l10n.linkedColorPickerTitle(linkedStyle!.itemCode);
    }
    if (trimmedItemCode.isNotEmpty) {
      return l10n.linkedColorPickerNewStyleTitle(trimmedItemCode);
    }
    return l10n.linkedColorPickerNoItemCodeTitle;
  }

  String sizePickerTitle(AppLocalizations l10n) {
    if (linkedStyle != null && trimmedColor.isNotEmpty) {
      return l10n.linkedSizePickerTitle(linkedStyle!.itemCode, trimmedColor);
    }
    if (linkedStyle != null) {
      return l10n.linkedSizePickerStyleOnlyTitle(linkedStyle!.itemCode);
    }
    return l10n.linkedSizePickerNoLinkedTitle;
  }

  String colorEmptyMessage(AppLocalizations l10n) {
    return trimmedItemCode.isEmpty
        ? l10n.linkedColorPickerEmptyNoItemCode
        : l10n.linkedColorPickerEmptyNewStyle(trimmedItemCode);
  }

  String sizeEmptyMessage(AppLocalizations l10n) {
    if (linkedStyle == null) {
      return trimmedItemCode.isEmpty
          ? l10n.linkedSizePickerEmptyNoItemCode
          : l10n.linkedSizePickerEmptyNewStyle(trimmedItemCode);
    }
    if (trimmedColor.isEmpty) {
      return l10n.linkedSizePickerEmptyNoColor(linkedStyle!.itemCode);
    }
    return l10n.linkedSizePickerEmptyNewColor(
      linkedStyle!.itemCode,
      trimmedColor,
    );
  }
}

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

/// Shared list or empty-state body for linked Color pickers (Mobile sheet &
/// Desktop popover).
class LinkedColorPickerBody extends StatelessWidget {
  const LinkedColorPickerBody({
    super.key,
    required this.pickerContext,
    required this.keyPrefix,
    required this.onSelected,
    this.compact = false,
  });

  final LinkedPickerContext pickerContext;
  final String keyPrefix;
  final ValueChanged<String> onSelected;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = context.appTokens;
    final colors = pickerContext.linkedColors;

    if (pickerContext.linkedStyle == null || colors.isEmpty) {
      return LinkedPickerEmptyState(
        message: pickerContext.colorEmptyMessage(l10n),
        compact: compact,
      );
    }

    final currentColorNorm = pickerContext.currentColorNorm;
    final labelStyle =
        compact ? theme.textTheme.bodyMedium : theme.textTheme.bodyLarge;

    return ListView.separated(
      shrinkWrap: true,
      padding: compact
          ? EdgeInsets.zero
          : const EdgeInsets.only(bottom: AppSpacing.lg),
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
          key: Key('${keyPrefix}_linked_color_option_${entry.color}'),
          onTap: () => onSelected(entry.color),
          child: Container(
            color: isSelected ? tokens.brandTint : null,
            padding: compact
                ? const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm + 2,
                  )
                : const EdgeInsets.symmetric(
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
                              style: labelStyle?.copyWith(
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
                              size: compact ? 16 : 18,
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
                SizedBox(width: compact ? AppSpacing.sm : AppSpacing.md),
                OnHandQuantityBadge(
                  quantity: entry.totalOnHandQuantity,
                  zeroKey: Key(
                    '${keyPrefix}_linked_zero_stock_badge_${entry.color}',
                  ),
                  compact: compact,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Shared list or empty-state body for linked Size pickers (Mobile sheet &
/// Desktop popover).
class LinkedSizePickerBody extends StatelessWidget {
  const LinkedSizePickerBody({
    super.key,
    required this.pickerContext,
    required this.keyPrefix,
    required this.onSelected,
    this.compact = false,
  });

  final LinkedPickerContext pickerContext;
  final String keyPrefix;
  final ValueChanged<String> onSelected;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = context.appTokens;
    final sizes = pickerContext.linkedSizes;

    if (pickerContext.linkedStyle == null ||
        pickerContext.trimmedColor.isEmpty ||
        sizes.isEmpty) {
      return LinkedPickerEmptyState(
        message: pickerContext.sizeEmptyMessage(l10n),
        compact: compact,
      );
    }

    final currentSizeNorm = pickerContext.currentSizeNorm;
    final labelStyle =
        compact ? theme.textTheme.bodyMedium : theme.textTheme.bodyLarge;

    return ListView.separated(
      shrinkWrap: true,
      padding: compact
          ? EdgeInsets.zero
          : const EdgeInsets.only(bottom: AppSpacing.lg),
      itemCount: sizes.length,
      separatorBuilder: (_, _) => Divider(
        height: 1,
        thickness: 1,
        color: tokens.hairlineBorder,
      ),
      itemBuilder: (context, index) {
        final entry = sizes[index];
        final isSelected =
            currentSizeNorm.isNotEmpty && entry.sizeNorm == currentSizeNorm;
        return InkWell(
          key: Key('${keyPrefix}_linked_size_option_${entry.size}'),
          onTap: () => onSelected(entry.size),
          child: Container(
            color: isSelected ? tokens.brandTint : null,
            padding: compact
                ? const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm + 2,
                  )
                : const EdgeInsets.symmetric(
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
                          style: labelStyle?.copyWith(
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
                          size: compact ? 16 : 18,
                          color: tokens.onBrandTint,
                        ),
                      ],
                    ],
                  ),
                ),
                SizedBox(width: compact ? AppSpacing.sm : AppSpacing.md),
                OnHandQuantityBadge(
                  quantity: entry.onHandQuantity,
                  zeroKey: Key(
                    '${keyPrefix}_linked_zero_stock_badge_${entry.size}',
                  ),
                  compact: compact,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Shared empty-state hint shown when a linked Color or Size picker has no
/// existing records to list.
class LinkedPickerEmptyState extends StatelessWidget {
  const LinkedPickerEmptyState({
    super.key,
    required this.message,
    this.compact = false,
  });

  final String message;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.appTokens;
    return Padding(
      padding: compact
          ? const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.lg,
            )
          : const EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
              vertical: AppSpacing.xxl,
            ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: (compact
                ? theme.textTheme.bodySmall
                : theme.textTheme.bodyMedium)
            ?.copyWith(color: tokens.secondaryLabel),
      ),
    );
  }
}

/// Shared tabular badge displaying an existing Color or Size On-Hand Quantity,
/// highlighted with a warning tint when stock is zero.
class OnHandQuantityBadge extends StatelessWidget {
  const OnHandQuantityBadge({
    super.key,
    required this.quantity,
    required this.zeroKey,
    this.compact = false,
  });

  final int quantity;
  final Key zeroKey;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = context.appTokens;
    final isZero = quantity == 0;

    return Container(
      key: isZero ? zeroKey : null,
      padding: EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: compact ? 3 : AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: isZero ? tokens.warningTint : tokens.subtleFill,
        borderRadius: AppRadius.chipBorder,
        border: isZero ? null : Border.all(color: tokens.hairlineBorder),
      ),
      child: Text(
        l10n.linkedOnHandBadge(quantity),
        style: AppTypography.tabular(
          (compact ? theme.textTheme.labelSmall : theme.textTheme.labelMedium)
              ?.copyWith(
            color: isZero ? tokens.onWarningTint : tokens.secondaryLabel,
            fontWeight: isZero ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
