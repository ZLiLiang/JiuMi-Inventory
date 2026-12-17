import 'package:flutter/services.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

enum _StyleCardAction { addToStyle, editStyle, deleteStyle }

enum _SkuRowAction { edit, delete }

class MobileStyleCard extends StatelessWidget {
  const MobileStyleCard({
    super.key,
    required this.detail,
    this.isDeleteMode = false,
    this.onAddToStyle,
    this.onEditStyle,
    this.onDeleteStyle,
    this.onStepSkuQuantity,
    this.onSetSkuQuantity,
    this.onEditSku,
    this.onDeleteSku,
  });

  final StyleDetail detail;
  final bool isDeleteMode;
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
      key: Key('mobile_style_card_${style.id}'),
      elevation: 0,
      margin: EdgeInsets.zero,
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: EdgeInsets.fromLTRB(14, 10, isDeleteMode ? 10 : 4, 10),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              border: Border(
                bottom: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            style.itemCode,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.2,
                            ),
                          ),
                          Container(
                            key: Key('mobile_style_total_${style.id}'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              l10n.styleTotalQuantityLabel(
                                detail.totalQuantity,
                              ),
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colorScheme.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (style.note != null && style.note!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          style.note!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                if (isDeleteMode)
                  FilledButton.icon(
                    key: Key('mobile_style_delete_mode_btn_${style.id}'),
                    onPressed: onDeleteStyle,
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: Text(l10n.mobileDeleteStyleShortButton),
                    style: FilledButton.styleFrom(
                      backgroundColor: colorScheme.error,
                      foregroundColor: colorScheme.onError,
                      minimumSize: const Size(72, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      tapTargetSize: MaterialTapTargetSize.padded,
                    ),
                  )
                else
                  PopupMenuButton<_StyleCardAction>(
                  key: Key('mobile_style_menu_${style.id}'),
                  tooltip: l10n.styleActionsTooltip,
                  icon: const Icon(Icons.more_horiz),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onSelected: (action) {
                    switch (action) {
                      case _StyleCardAction.addToStyle:
                        onAddToStyle?.call();
                      case _StyleCardAction.editStyle:
                        onEditStyle?.call();
                      case _StyleCardAction.deleteStyle:
                        onDeleteStyle?.call();
                    }
                  },
                  itemBuilder: (context) => [
                    if (onAddToStyle != null)
                      PopupMenuItem(
                        key: Key('mobile_style_add_${style.id}'),
                        value: _StyleCardAction.addToStyle,
                        child: Row(
                          children: [
                            const Icon(Icons.add, size: 18),
                            const SizedBox(width: 10),
                            Text(l10n.addToThisStyleButton),
                          ],
                        ),
                      ),
                    if (onEditStyle != null)
                      PopupMenuItem(
                        key: Key('mobile_style_edit_${style.id}'),
                        value: _StyleCardAction.editStyle,
                        child: Row(
                          children: [
                            const Icon(Icons.edit_outlined, size: 18),
                            const SizedBox(width: 10),
                            Text(l10n.editStyleTooltip),
                          ],
                        ),
                      ),
                    if (onDeleteStyle != null)
                      PopupMenuItem(
                        key: Key('mobile_style_delete_${style.id}'),
                        value: _StyleCardAction.deleteStyle,
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline,
                              size: 18,
                              color: colorScheme.error,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              l10n.deleteStyleTooltip,
                              style: TextStyle(color: colorScheme.error),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (detail.skus.isNotEmpty)
            Column(
              children: [
                for (var i = 0; i < detail.skus.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: 14,
                      endIndent: 14,
                      color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                    ),
                  _MobileSkuRow(
                    key: ValueKey(detail.skus[i].sku.id),
                    skuEntry: detail.skus[i],
                    isDeleteMode: isDeleteMode,
                    onStepQuantity: onStepSkuQuantity,
                    onSetQuantity: onSetSkuQuantity,
                    onEdit: onEditSku,
                    onDelete: onDeleteSku,
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

class _MobileSkuRow extends StatefulWidget {
  const _MobileSkuRow({
    super.key,
    required this.skuEntry,
    this.isDeleteMode = false,
    this.onStepQuantity,
    this.onSetQuantity,
    this.onEdit,
    this.onDelete,
  });

  final SkuWithQuantity skuEntry;
  final bool isDeleteMode;
  final Future<void> Function(SkuWithQuantity skuEntry, int step)?
      onStepQuantity;
  final Future<void> Function(SkuWithQuantity skuEntry, int targetQuantity)?
      onSetQuantity;
  final void Function(SkuWithQuantity skuEntry)? onEdit;
  final void Function(SkuWithQuantity skuEntry)? onDelete;

  @override
  State<_MobileSkuRow> createState() => _MobileSkuRowState();
}

class _MobileSkuRowState extends State<_MobileSkuRow> {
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
  void didUpdateWidget(covariant _MobileSkuRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isDeleteMode && widget.isDeleteMode && _focusNode.hasFocus) {
      _suppressNextBlurCommit = true;
      _focusNode.unfocus();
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

  Future<void> _openSkuActionsSheet() async {
    if (widget.onEdit == null && widget.onDelete == null) return;
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final sku = widget.skuEntry.sku;

    final action = await showModalBottomSheet<_SkuRowAction>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                '${sku.color} · ${sku.size}',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (widget.onEdit != null)
              ListTile(
                key: Key('mobile_sku_edit_${sku.id}'),
                leading: const Icon(Icons.edit_outlined),
                title: Text(l10n.editSkuTooltip),
                minTileHeight: 52,
                onTap: () => Navigator.of(context).pop(_SkuRowAction.edit),
              ),
            if (widget.onDelete != null)
              ListTile(
                key: Key('mobile_sku_delete_${sku.id}'),
                leading: Icon(Icons.delete_outline, color: colorScheme.error),
                title: Text(
                  l10n.deleteSkuTooltip,
                  style: TextStyle(color: colorScheme.error),
                ),
                minTileHeight: 52,
                onTap: () => Navigator.of(context).pop(_SkuRowAction.delete),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (!mounted) return;
    switch (action) {
      case _SkuRowAction.edit:
        widget.onEdit?.call(widget.skuEntry);
      case _SkuRowAction.delete:
        widget.onDelete?.call(widget.skuEntry);
      case null:
        break;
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

    return Container(
      key: Key('mobile_sku_row_${sku.id}'),
      color: isZero
          ? colorScheme.surfaceContainerLowest.withValues(alpha: 0.65)
          : null,
      padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              key: Key('mobile_sku_label_${sku.id}'),
              borderRadius: BorderRadius.circular(10),
              onTap: _openSkuActionsSheet,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${sku.color} · ${sku.size}',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w500,
                          color: isZero
                              ? colorScheme.onSurfaceVariant
                              : colorScheme.onSurface,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (isZero) ...[
                        const SizedBox(height: 3),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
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
              ),
            ),
          ),
          const SizedBox(width: 6),
          if (widget.isDeleteMode)
            FilledButton.icon(
              key: Key('mobile_sku_delete_mode_btn_${sku.id}'),
              onPressed: widget.onDelete == null
                  ? null
                  : () => widget.onDelete!(widget.skuEntry),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: Text(l10n.deleteButton),
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.error,
                foregroundColor: colorScheme.onError,
                minimumSize: const Size(76, 44),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
            )
          else
            Container(
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.7),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: Key('mobile_sku_dec_${sku.id}'),
                  onPressed:
                      _isSaving || qty <= 0 ? null : () => _handleStep(-1),
                  tooltip: l10n.decrementQtyTooltip,
                  icon: const Icon(Icons.remove, size: 20),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  padding: EdgeInsets.zero,
                ),
                SizedBox(
                  width: 56,
                  height: 48,
                  child: Center(
                    child: TextField(
                      key: Key('mobile_sku_qty_input_${sku.id}'),
                      controller: _controller,
                      focusNode: _focusNode,
                      enabled: !_isSaving,
                      textAlign: TextAlign.center,
                      textAlignVertical: TextAlignVertical.center,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      onSubmitted: (_) => _commitTypedQuantity(),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: isZero
                            ? colorScheme.onSurfaceVariant
                            : colorScheme.onSurface,
                      ),
                      decoration: const InputDecoration(
                        isCollapsed: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 12,
                        ),
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: Key('mobile_sku_inc_${sku.id}'),
                  onPressed: _isSaving ? null : () => _handleStep(1),
                  tooltip: l10n.incrementQtyTooltip,
                  icon: const Icon(Icons.add, size: 20),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  padding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
