import 'dart:async';

import 'package:flutter/services.dart';
import 'package:jiumi_inventory/core/theme/app_tokens.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

enum _StyleCardAction { addToStyle, editStyle }

class MobileStyleCard extends StatelessWidget {
  const MobileStyleCard({
    super.key,
    required this.detail,
    this.isManageMode = false,
    this.dragHandle,
    this.onAddToStyle,
    this.onEditStyle,
    this.onDeleteStyle,
    this.onStepSkuQuantity,
    this.onSetSkuQuantity,
    this.onEditSku,
    this.onDeleteSku,
    this.onSkuQuantityFocusChanged,
  });

  final StyleDetail detail;
  final bool isManageMode;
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
  final void Function(String skuId, bool hasFocus)? onSkuQuantityFocusChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = AppTokens.of(context);
    final style = detail.style;

    return Card(
      key: Key('mobile_style_card_${style.id}'),
      elevation: 0,
      margin: EdgeInsets.zero,
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.cardBorder,
        side: BorderSide(color: tokens.hairlineBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: EdgeInsets.fromLTRB(
              dragHandle != null ? 4 : 14,
              10,
              isManageMode ? 10 : 4,
              10,
            ),
            decoration: detail.skus.isEmpty
                ? null
                : BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: tokens.hairlineBorder),
                    ),
                  ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (dragHandle != null) ...[
                  dragHandle!,
                  const SizedBox(width: 4),
                ],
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
                              color: tokens.primaryLabel,
                            ),
                          ),
                          Container(
                            key: Key('mobile_style_total_${style.id}'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.brandTint,
                              borderRadius: AppRadius.pillBorder,
                            ),
                            child: Text(
                              l10n.styleTotalQuantityLabel(
                                detail.totalQuantity,
                              ),
                              style: AppTypography.tabular(
                                theme.textTheme.labelMedium?.copyWith(
                                  color: tokens.onBrandTint,
                                  fontWeight: FontWeight.w600,
                                ),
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
                            color: tokens.secondaryLabel,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                if (isManageMode)
                  FilledButton.icon(
                    key: Key('mobile_style_delete_mode_btn_${style.id}'),
                    onPressed: onDeleteStyle,
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: Text(l10n.mobileDeleteStyleShortButton),
                    style: FilledButton.styleFrom(
                      backgroundColor: colorScheme.error,
                      foregroundColor: colorScheme.onError,
                      minimumSize: const Size(72, 48),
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
                      color: tokens.hairlineBorder,
                    ),
                  _MobileSkuRow(
                    key: ValueKey(detail.skus[i].sku.id),
                    skuEntry: detail.skus[i],
                    isManageMode: isManageMode,
                    onStepQuantity: onStepSkuQuantity,
                    onSetQuantity: onSetSkuQuantity,
                    onEdit: onEditSku,
                    onDelete: onDeleteSku,
                    onQuantityFocusChanged: onSkuQuantityFocusChanged == null
                        ? null
                        : (hasFocus) => onSkuQuantityFocusChanged!(
                              detail.skus[i].sku.id,
                              hasFocus,
                            ),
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
    this.isManageMode = false,
    this.onStepQuantity,
    this.onSetQuantity,
    this.onEdit,
    this.onDelete,
    this.onQuantityFocusChanged,
  });

  final SkuWithQuantity skuEntry;
  final bool isManageMode;
  final Future<void> Function(SkuWithQuantity skuEntry, int step)?
      onStepQuantity;
  final Future<void> Function(SkuWithQuantity skuEntry, int targetQuantity)?
      onSetQuantity;
  final void Function(SkuWithQuantity skuEntry)? onEdit;
  final void Function(SkuWithQuantity skuEntry)? onDelete;
  final ValueChanged<bool>? onQuantityFocusChanged;

  @override
  State<_MobileSkuRow> createState() => _MobileSkuRowState();
}

class _MobileSkuRowState extends State<_MobileSkuRow> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  bool _isSaving = false;
  bool _suppressNextBlurCommit = false;
  bool _reportedFocused = false;

  void _reportFocusChanged(bool hasFocus) {
    if (_reportedFocused == hasFocus) return;
    _reportedFocused = hasFocus;
    widget.onQuantityFocusChanged?.call(hasFocus);
  }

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
    if (!oldWidget.isManageMode && widget.isManageMode && _focusNode.hasFocus) {
      _suppressNextBlurCommit = true;
      _focusNode.unfocus();
      _reportFocusChanged(false);
    }
    final updatedText = widget.skuEntry.onHandQuantity.toString();
    if (!_focusNode.hasFocus && _controller.text != updatedText) {
      _controller.text = updatedText;
    }
  }

  @override
  void dispose() {
    _reportFocusChanged(false);
    _focusNode.removeListener(_handleFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    if (_focusNode.hasFocus) {
      _reportFocusChanged(true);
      return;
    }
    if (_suppressNextBlurCommit) {
      _suppressNextBlurCommit = false;
      return;
    }
    unawaited(_commitAndReleaseFocus());
  }

  Future<void> _commitAndReleaseFocus() async {
    try {
      await _commitTypedQuantity();
    } finally {
      if (!_focusNode.hasFocus) {
        _reportFocusChanged(false);
      }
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

    var deferredFocusRelease = false;
    if (_focusNode.hasFocus) {
      _suppressNextBlurCommit = true;
      deferredFocusRelease = true;
      _focusNode.unfocus();
      try {
        await _commitTypedQuantity();
      } catch (_) {
        _reportFocusChanged(false);
        rethrow;
      }
      if (!mounted) {
        _reportFocusChanged(false);
        return;
      }
    }
    setState(() => _isSaving = true);
    try {
      await onStep(widget.skuEntry, step);
    } finally {
      if (deferredFocusRelease) {
        _reportFocusChanged(false);
      }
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
    final tokens = AppTokens.of(context);
    final sku = widget.skuEntry.sku;
    final qty = widget.skuEntry.onHandQuantity;
    final isZero = qty == 0;

    return Container(
      key: Key('mobile_sku_row_${sku.id}'),
      padding: const EdgeInsets.fromLTRB(6, 4, 10, 4),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              key: Key('mobile_sku_label_${sku.id}'),
              borderRadius: AppRadius.controlBorder,
              onTap: widget.isManageMode || widget.onEdit == null
                  ? null
                  : () => widget.onEdit!(widget.skuEntry),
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
                              ? tokens.secondaryLabel
                              : tokens.primaryLabel,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (isZero) ...[
                        const SizedBox(height: 4),
                        Container(
                          key: Key('mobile_sku_zero_stock_badge_${sku.id}'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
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
              ),
            ),
          ),
          const SizedBox(width: 6),
          if (widget.isManageMode)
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
                color: tokens.subtleFill,
                borderRadius: AppRadius.controlBorder,
                border: Border.all(color: tokens.hairlineBorder),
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
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 56,
                      maxWidth: 56,
                      minHeight: 48,
                    ),
                    child: Center(
                      child: Semantics(
                        label: l10n.skuQuantityInputSemanticsLabel(
                          sku.color,
                          sku.size,
                        ),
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
                          style: AppTypography.tabular(
                            theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: isZero
                                  ? tokens.secondaryLabel
                                  : tokens.primaryLabel,
                            ),
                          ),
                          decoration: const InputDecoration(
                            isCollapsed: true,
                            filled: false,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 12,
                            ),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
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
