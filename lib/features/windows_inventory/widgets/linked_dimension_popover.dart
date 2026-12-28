import 'package:flutter/services.dart';
import 'package:jiumi_inventory/core/theme/app_tokens.dart';
import 'package:jiumi_inventory/domain/inventory/dimension_normalizer.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Full-screen overlay wrapper that anchors a desktop dropdown popover directly
/// beneath its target field and dismisses on outside click or Escape key.
class DesktopAnchoredPopoverOverlay extends StatelessWidget {
  const DesktopAnchoredPopoverOverlay({
    super.key,
    required this.layerLink,
    required this.width,
    required this.onDismiss,
    required this.child,
  });

  final LayerLink layerLink;
  final double width;
  final VoidCallback onDismiss;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final effectiveWidth = width < 260 ? 260.0 : width;

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            key: const Key('desktop_linked_popover_barrier'),
            behavior: HitTestBehavior.opaque,
            onTap: onDismiss,
          ),
        ),
        CompositedTransformFollower(
          link: layerLink,
          showWhenUnlinked: false,
          targetAnchor: Alignment.bottomLeft,
          followerAnchor: Alignment.topLeft,
          offset: const Offset(0, 6),
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): onDismiss,
            },
            child: Focus(
              autofocus: true,
              child: SizedBox(
                width: effectiveWidth,
                child: child,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Anchored desktop dropdown popover listing existing active Colors for
/// `(warehouseId, itemCode)` or an explicit empty-state hint.
class DesktopLinkedColorPopover extends StatelessWidget {
  const DesktopLinkedColorPopover({
    super.key,
    required this.linkedStyle,
    required this.currentItemCode,
    required this.currentColor,
    required this.onSelected,
  });

  final LinkedStyleStock? linkedStyle;
  final String currentItemCode;
  final String currentColor;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = context.appTokens;
    final trimmedCode = currentItemCode.trim();
    final currentColorNorm = DimensionNormalizer.normalizeColor(currentColor).norm;
    final colors = linkedStyle?.colors ?? const <LinkedColorSummary>[];

    final String title;
    if (linkedStyle != null) {
      title = l10n.linkedColorPickerTitle(linkedStyle!.itemCode);
    } else if (trimmedCode.isNotEmpty) {
      title = l10n.linkedColorPickerNewStyleTitle(trimmedCode);
    } else {
      title = l10n.linkedColorPickerNoItemCodeTitle;
    }

    final Widget body;
    if (linkedStyle == null || colors.isEmpty) {
      final emptyMessage = trimmedCode.isEmpty
          ? l10n.linkedColorPickerEmptyNoItemCode
          : l10n.linkedColorPickerEmptyNewStyle(trimmedCode);
      body = _PopoverEmptyState(message: emptyMessage);
    } else {
      body = ListView.separated(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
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
            key: Key('desktop_linked_color_option_${entry.color}'),
            onTap: () => onSelected(entry.color),
            child: Container(
              color: isSelected ? tokens.brandTint : null,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm + 2,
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
                                style: theme.textTheme.bodyMedium?.copyWith(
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
                                size: 16,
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
                  const SizedBox(width: AppSpacing.sm),
                  _DesktopOnHandBadge(
                    quantity: entry.totalOnHandQuantity,
                    zeroKey: Key('desktop_linked_zero_stock_badge_${entry.color}'),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    return _PopoverCard(
      key: const Key('desktop_linked_color_popover'),
      title: title,
      child: body,
    );
  }
}

/// Anchored desktop dropdown popover listing existing active Sizes strictly for
/// `(warehouseId, itemCode, color)` or an explicit empty-state hint.
class DesktopLinkedSizePopover extends StatelessWidget {
  const DesktopLinkedSizePopover({
    super.key,
    required this.linkedStyle,
    required this.currentItemCode,
    required this.currentColor,
    required this.currentSize,
    required this.onSelected,
  });

  final LinkedStyleStock? linkedStyle;
  final String currentItemCode;
  final String currentColor;
  final String currentSize;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = context.appTokens;
    final trimmedCode = currentItemCode.trim();
    final trimmedColor = currentColor.trim();
    final currentSizeNorm = DimensionNormalizer.normalizeSize(currentSize).norm;
    final sizes = linkedStyle == null || trimmedColor.isEmpty
        ? const <LinkedSizeEntry>[]
        : linkedStyle!.sizesForColor(trimmedColor);

    final String title;
    if (linkedStyle != null && trimmedColor.isNotEmpty) {
      title = l10n.linkedSizePickerTitle(linkedStyle!.itemCode, trimmedColor);
    } else if (linkedStyle != null) {
      title = l10n.linkedSizePickerStyleOnlyTitle(linkedStyle!.itemCode);
    } else {
      title = l10n.linkedSizePickerNoLinkedTitle;
    }

    final Widget body;
    if (linkedStyle == null) {
      final emptyMessage = trimmedCode.isEmpty
          ? l10n.linkedSizePickerEmptyNoItemCode
          : l10n.linkedSizePickerEmptyNewStyle(trimmedCode);
      body = _PopoverEmptyState(message: emptyMessage);
    } else if (trimmedColor.isEmpty) {
      body = _PopoverEmptyState(
        message: l10n.linkedSizePickerEmptyNoColor(linkedStyle!.itemCode),
      );
    } else if (sizes.isEmpty) {
      body = _PopoverEmptyState(
        message: l10n.linkedSizePickerEmptyNewColor(
          linkedStyle!.itemCode,
          trimmedColor,
        ),
      );
    } else {
      body = ListView.separated(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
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
            key: Key('desktop_linked_size_option_${entry.size}'),
            onTap: () => onSelected(entry.size),
            child: Container(
              color: isSelected ? tokens.brandTint : null,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm + 2,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            entry.size,
                            style: theme.textTheme.bodyMedium?.copyWith(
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
                            size: 16,
                            color: tokens.onBrandTint,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _DesktopOnHandBadge(
                    quantity: entry.onHandQuantity,
                    zeroKey: Key('desktop_linked_zero_stock_badge_${entry.size}'),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    return _PopoverCard(
      key: const Key('desktop_linked_size_popover'),
      title: title,
      child: body,
    );
  }
}

class _PopoverCard extends StatelessWidget {
  const _PopoverCard({
    super.key,
    required this.title,
    required this.child,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.appTokens;

    return Material(
      color: tokens.surface,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.18),
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.cardBorder,
        side: BorderSide(color: tokens.hairlineBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 280),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: tokens.subtleFill,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              child: Text(
                title,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: tokens.secondaryLabel,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),
            Flexible(child: child),
          ],
        ),
      ),
    );
  }
}

class _PopoverEmptyState extends StatelessWidget {
  const _PopoverEmptyState({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.appTokens;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.lg,
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall?.copyWith(
          color: tokens.secondaryLabel,
        ),
      ),
    );
  }
}

class _DesktopOnHandBadge extends StatelessWidget {
  const _DesktopOnHandBadge({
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
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: isZero ? tokens.warningTint : tokens.subtleFill,
        borderRadius: AppRadius.chipBorder,
        border: isZero ? null : Border.all(color: tokens.hairlineBorder),
      ),
      child: Text(
        l10n.linkedOnHandBadge(quantity),
        style: AppTypography.tabular(
          theme.textTheme.labelSmall?.copyWith(
            color: isZero ? tokens.onWarningTint : tokens.secondaryLabel,
            fontWeight: isZero ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
