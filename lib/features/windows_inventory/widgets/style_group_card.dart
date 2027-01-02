import 'package:flutter/services.dart';
import 'package:jiumi_inventory/core/theme/app_tokens.dart';
import 'package:jiumi_inventory/core/ui/app_toast.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/features/shared/sku_step_queue.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class StyleGroupCard extends StatelessWidget {
  const StyleGroupCard({
    super.key,
    required this.detail,
    this.dragHandle,
    this.onAddToStyle,
    this.onEditStyle,
    this.onDeleteStyle,
    this.onStepSkuQuantity,
    this.onSetSkuQuantity,
    this.onEditSku,
    this.onDeleteSku,
  });

  final StyleDetail detail;
  final Widget? dragHandle;
  final VoidCallback? onAddToStyle;
  final VoidCallback? onEditStyle;
  final VoidCallback? onDeleteStyle;
  final Future<void> Function(SkuWithQuantity skuEntry, int step)?
      onStepSkuQuantity;
  final Future<void> Function(SkuWithQuantity skuEntry, int targetQuantity)?
      onSetSkuQuantity;
  final void Function(SkuWithQuantity skuEntry)? onEditSku;
  final void Function(SkuWithQuantity skuEntry)? onDeleteSku;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final style = detail.style;

    return Card(
      key: Key('style_card_${style.id}'),
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.cardBorder,
        side: BorderSide(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
              vertical: AppSpacing.md,
            ),
            child: Row(
              children: [
                if (dragHandle != null) ...[
                  dragHandle!,
                  const SizedBox(width: AppSpacing.sm),
                ],
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      Text(
                        style.itemCode,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                          color: tokens.primaryLabel,
                        ),
                      ),
                      Container(
                        key: Key('style_total_${style.id}'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md - 2,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.brandTint,
                          borderRadius: AppRadius.pillBorder,
                        ),
                        child: Text(
                          l10n.styleTotalQuantityLabel(detail.totalQuantity),
                          style: AppTypography.tabular(
                            theme.textTheme.labelMedium?.copyWith(
                              color: tokens.onBrandTint,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      if (style.note != null && style.note!.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.subtleFill,
                            borderRadius: AppRadius.chipBorder,
                          ),
                          child: Text(
                            style.note!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: tokens.secondaryLabel,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                if (onAddToStyle != null)
                  TextButton.icon(
                    key: Key('style_add_${style.id}'),
                    onPressed: onAddToStyle,
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(l10n.addToThisStyleButton),
                    style: TextButton.styleFrom(
                      foregroundColor: tokens.brandText,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                if (onEditStyle != null)
                  IconButton(
                    key: Key('style_edit_${style.id}'),
                    onPressed: onEditStyle,
                    tooltip: l10n.editStyleTooltip,
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: tokens.secondaryLabel,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                if (onDeleteStyle != null)
                  IconButton(
                    key: Key('style_delete_${style.id}'),
                    onPressed: onDeleteStyle,
                    tooltip: l10n.deleteStyleTooltip,
                    icon: Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: tokens.destructiveText,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ),
          if (detail.skus.isNotEmpty) ...[
            Divider(height: 1, thickness: 1, color: tokens.hairlineBorder),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Column(
                children: [
                  for (var i = 0; i < detail.skus.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        thickness: 1,
                        indent: AppSpacing.xl,
                        endIndent: AppSpacing.xl,
                        color: tokens.hairlineBorder,
                      ),
                    _SkuRow(
                      key: ValueKey(detail.skus[i].sku.id),
                      skuEntry: detail.skus[i],
                      onStepQuantity: onStepSkuQuantity,
                      onSetQuantity: onSetSkuQuantity,
                      onEdit: onEditSku,
                      onDelete: onDeleteSku,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SkuRow extends StatefulWidget {
  const _SkuRow({
    super.key,
    required this.skuEntry,
    this.onStepQuantity,
    this.onSetQuantity,
    this.onEdit,
    this.onDelete,
  });

  final SkuWithQuantity skuEntry;
  final Future<void> Function(SkuWithQuantity skuEntry, int step)?
      onStepQuantity;
  final Future<void> Function(SkuWithQuantity skuEntry, int targetQuantity)?
      onSetQuantity;
  final void Function(SkuWithQuantity skuEntry)? onEdit;
  final void Function(SkuWithQuantity skuEntry)? onDelete;

  @override
  State<_SkuRow> createState() => _SkuRowState();
}

class _SkuRowState extends State<_SkuRow> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  late final SkuStepQueue _stepQueue;
  bool _isSettingQuantity = false;
  bool _suppressNextBlurCommit = false;
  bool _isHovered = false;

  void _syncControllerText(int quantity) {
    final text = quantity.toString();
    if (!_focusNode.hasFocus && _controller.text != text) {
      _controller.text = text;
    }
  }

  void _handleQueueDisplayChanged(int displayedQuantity) {
    if (!mounted) return;
    _syncControllerText(displayedQuantity);
    setState(() {});
  }

  void _handleQueueError(Object error, int rolledBackQuantity) {
    if (!mounted) return;
    _syncControllerText(rolledBackQuantity);
    setState(() {});
    final l10n = AppLocalizations.of(context)!;
    showAppToast(context, l10n.localizeInventoryError(error), isError: true);
  }

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.skuEntry.onHandQuantity.toString(),
    );
    _focusNode = FocusNode()..addListener(_handleFocusChange);
    _stepQueue = SkuStepQueue(
      initialEntry: widget.skuEntry,
      onDisplayChanged: _handleQueueDisplayChanged,
      onError: _handleQueueError,
    );
  }

  @override
  void didUpdateWidget(covariant _SkuRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_stepQueue.syncFromWidget(widget.skuEntry)) {
      return;
    }
    final updatedText = widget.skuEntry.onHandQuantity.toString();
    if (!_focusNode.hasFocus && _controller.text != updatedText) {
      _controller.text = updatedText;
    } else if (oldWidget.skuEntry.onHandQuantity !=
            widget.skuEntry.onHandQuantity &&
        _controller.text != updatedText) {
      _controller.text = updatedText;
      _controller.selection = TextSelection.collapsed(
        offset: updatedText.length,
      );
    }
  }

  @override
  void dispose() {
    _stepQueue.dispose();
    _focusNode.removeListener(_handleFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    if (!_focusNode.hasFocus) {
      if (_suppressNextBlurCommit) {
        _suppressNextBlurCommit = false;
        return;
      }
      _commitTypedQuantity();
    }
  }

  Future<void> _commitTypedQuantity() async {
    if (_isSettingQuantity) return;
    if (_stepQueue.hasPendingWork) {
      await _stepQueue.waitForIdle();
      if (!mounted) return;
    }
    final raw = _controller.text.trim();
    final parsed = int.tryParse(raw);
    final current = _stepQueue.displayedQuantity;

    if (parsed == null || parsed < 0) {
      _controller.text = current.toString();
      return;
    }
    if (parsed == current) {
      if (_controller.text != current.toString()) {
        _controller.text = current.toString();
      }
      return;
    }

    final onSet = widget.onSetQuantity;
    if (onSet == null) return;

    setState(() => _isSettingQuantity = true);
    try {
      await onSet(widget.skuEntry, parsed);
      _stepQueue.recordConfirmedQuantity(parsed);
    } catch (error) {
      if (mounted) {
        final fallback = _stepQueue.displayedQuantity;
        _controller.text = fallback.toString();
        final l10n = AppLocalizations.of(context)!;
        showAppToast(
          context,
          l10n.localizeInventoryError(error),
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSettingQuantity = false);
      }
    }
  }

  Future<void> _handleStep(int step) async {
    if (_isSettingQuantity) return;
    final onStep = widget.onStepQuantity;
    if (onStep == null) return;

    if (_focusNode.hasFocus) {
      _suppressNextBlurCommit = true;
      _focusNode.unfocus();
      await _commitTypedQuantity();
      if (!mounted) return;
    }

    _stepQueue.enqueueStep(step, onStep);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final sku = widget.skuEntry.sku;
    final qty = _stepQueue.displayedQuantity;
    final isZero = qty == 0;
    final editIconColor = _isHovered
        ? tokens.primaryLabel
        : tokens.secondaryLabel.withValues(alpha: 0.65);
    final deleteIconColor = _isHovered
        ? tokens.destructiveText
        : tokens.destructiveText.withValues(alpha: 0.65);

    return MouseRegion(
      key: Key('sku_row_${sku.id}'),
      onEnter: (_) {
        if (!_isHovered) setState(() => _isHovered = true);
      },
      onExit: (_) {
        if (_isHovered) setState(() => _isHovered = false);
      },
      child: AnimatedContainer(
        duration: disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: _isHovered ? tokens.subtleFill : Colors.transparent,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xl,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      '${sku.color} · ${sku.size}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: isZero
                            ? tokens.secondaryLabel
                            : tokens.primaryLabel,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (isZero) ...[
                    const SizedBox(width: AppSpacing.sm),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.warningTint,
                        borderRadius: AppRadius.chipBorder,
                      ),
                      child: Text(
                        l10n.zeroStockBadge,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: tokens.onWarningTint,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Container(
              decoration: BoxDecoration(
                color: _isHovered ? tokens.surface : tokens.subtleFill,
                borderRadius: AppRadius.controlBorder,
                border: Border.all(color: tokens.hairlineBorder),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: Key('sku_dec_${sku.id}'),
                    onPressed:
                        _isSettingQuantity || qty <= 0 ? null : () => _handleStep(-1),
                    tooltip: l10n.decrementQtyTooltip,
                    icon: const Icon(Icons.remove, size: 18),
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 68,
                      maxWidth: 80,
                      minHeight: 36,
                    ),
                    child: Semantics(
                      label: l10n.skuQuantityInputSemanticsLabel(
                        sku.color,
                        sku.size,
                      ),
                      child: TextField(
                        key: Key('sku_qty_input_${sku.id}'),
                        controller: _controller,
                        focusNode: _focusNode,
                        enabled: !_isSettingQuantity,
                        textAlign: TextAlign.center,
                        textAlignVertical: TextAlignVertical.center,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        onSubmitted: (_) => _commitTypedQuantity(),
                        style: AppTypography.tabular(
                          theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: isZero
                                ? tokens.secondaryLabel
                                : tokens.primaryLabel,
                          ),
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          filled: false,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                            vertical: AppSpacing.sm,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    key: Key('sku_inc_${sku.id}'),
                    onPressed: _isSettingQuantity ? null : () => _handleStep(1),
                    tooltip: l10n.incrementQtyTooltip,
                    icon: const Icon(Icons.add, size: 18),
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            if (widget.onEdit != null) ...[
              const SizedBox(width: AppSpacing.sm),
              IconButton(
                key: Key('sku_edit_${sku.id}'),
                onPressed: () => widget.onEdit!(widget.skuEntry),
                tooltip: l10n.editSkuTooltip,
                icon: Icon(
                  Icons.edit_outlined,
                  size: 17,
                  color: editIconColor,
                ),
                visualDensity: VisualDensity.compact,
              ),
            ],
            if (widget.onDelete != null)
              IconButton(
                key: Key('sku_delete_${sku.id}'),
                onPressed: () => widget.onDelete!(widget.skuEntry),
                tooltip: l10n.deleteSkuTooltip,
                icon: Icon(
                  Icons.delete_outline,
                  size: 17,
                  color: deleteIconColor,
                ),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
      ),
    );
  }
}
