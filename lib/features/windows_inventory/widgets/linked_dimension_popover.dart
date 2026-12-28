import 'package:flutter/services.dart';
import 'package:jiumi_inventory/core/theme/app_tokens.dart';
import 'package:jiumi_inventory/features/shared/linked_dimension_picker.dart';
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
    required this.pickerContext,
    required this.onSelected,
  });

  final LinkedPickerContext pickerContext;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return _PopoverCard(
      key: const Key('desktop_linked_color_popover'),
      title: pickerContext.colorPickerTitle(l10n),
      child: LinkedColorPickerBody(
        pickerContext: pickerContext,
        keyPrefix: 'desktop',
        compact: true,
        onSelected: onSelected,
      ),
    );
  }
}

/// Anchored desktop dropdown popover listing existing active Sizes strictly for
/// `(warehouseId, itemCode, color)` or an explicit empty-state hint.
class DesktopLinkedSizePopover extends StatelessWidget {
  const DesktopLinkedSizePopover({
    super.key,
    required this.pickerContext,
    required this.onSelected,
  });

  final LinkedPickerContext pickerContext;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return _PopoverCard(
      key: const Key('desktop_linked_size_popover'),
      title: pickerContext.sizePickerTitle(l10n),
      child: LinkedSizePickerBody(
        pickerContext: pickerContext,
        keyPrefix: 'desktop',
        compact: true,
        onSelected: onSelected,
      ),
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
