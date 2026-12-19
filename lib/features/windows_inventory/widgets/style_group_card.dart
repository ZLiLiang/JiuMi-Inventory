import 'package:flutter/services.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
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
    final colorScheme = theme.colorScheme;
    final style = detail.style;

    return Card(
      key: Key('style_card_${style.id}'),
      elevation: 0,
      margin: EdgeInsets.zero,
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLowest,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(13),
              ),
              border: Border(
                bottom: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
            ),
            child: Row(
              children: [
                if (dragHandle != null) ...[
                  dragHandle!,
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      Text(
                        style.itemCode,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                        ),
                      ),
                      Container(
                        key: Key('style_total_${style.id}'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          l10n.styleTotalQuantityLabel(detail.totalQuantity),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      if (style.note != null && style.note!.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            style.note!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (onAddToStyle != null)
                  TextButton.icon(
                    key: Key('style_add_${style.id}'),
                    onPressed: onAddToStyle,
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(l10n.addToThisStyleButton),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                if (onEditStyle != null)
                  IconButton(
                    key: Key('style_edit_${style.id}'),
                    onPressed: onEditStyle,
                    tooltip: l10n.editStyleTooltip,
                    icon: const Icon(Icons.edit_outlined, size: 18),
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
                      color: colorScheme.error,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ),
          if (detail.skus.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (var i = 0; i < detail.skus.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 20,
                        endIndent: 20,
                        color:
                            colorScheme.outlineVariant.withValues(alpha: 0.4),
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
  bool _isSaving = false;
  bool _suppressNextBlurCommit = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.skuEntry.onHandQuantity.toString(),
    );
    _focusNode = FocusNode()..addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(covariant _SkuRow oldWidget) {
    super.didUpdateWidget(oldWidget);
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
    if (_isSaving) return;
    final raw = _controller.text.trim();
    final parsed = int.tryParse(raw);
    final current = widget.skuEntry.onHandQuantity;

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

    setState(() => _isSaving = true);
    try {
      await onSet(widget.skuEntry, parsed);
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _handleStep(int step) async {
    if (_isSaving) return;
    final onStep = widget.onStepQuantity;
    if (onStep == null) return;

    if (_focusNode.hasFocus) {
      _suppressNextBlurCommit = true;
      _focusNode.unfocus();
      await _commitTypedQuantity();
      if (!mounted) return;
    }
    setState(() => _isSaving = true);
    try {
      await onStep(widget.skuEntry, step);
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final sku = widget.skuEntry.sku;
    final qty = widget.skuEntry.onHandQuantity;
    final isZero = qty == 0;

    return Padding(
      key: Key('sku_row_${sku.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    '${sku.color} · ${sku.size}',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w500,
                      color: isZero
                          ? colorScheme.onSurfaceVariant
                          : colorScheme.onSurface,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isZero) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      l10n.zeroStockBadge,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.7),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: Key('sku_dec_${sku.id}'),
                  onPressed:
                      _isSaving || qty <= 0 ? null : () => _handleStep(-1),
                  tooltip: l10n.decrementQtyTooltip,
                  icon: const Icon(Icons.remove, size: 18),
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
                SizedBox(
                  width: 64,
                  height: 36,
                  child: TextField(
                    key: Key('sku_qty_input_${sku.id}'),
                    controller: _controller,
                    focusNode: _focusNode,
                    enabled: !_isSaving,
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    onSubmitted: (_) => _commitTypedQuantity(),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: isZero
                          ? colorScheme.onSurfaceVariant
                          : colorScheme.onSurface,
                    ),
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 8,
                      ),
                      border: InputBorder.none,
                    ),
                  ),
                ),
                IconButton(
                  key: Key('sku_inc_${sku.id}'),
                  onPressed: _isSaving ? null : () => _handleStep(1),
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
            const SizedBox(width: 8),
            IconButton(
              key: Key('sku_edit_${sku.id}'),
              onPressed: () => widget.onEdit!(widget.skuEntry),
              tooltip: l10n.editSkuTooltip,
              icon: const Icon(Icons.edit_outlined, size: 17),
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
                color: colorScheme.error,
              ),
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }
}
