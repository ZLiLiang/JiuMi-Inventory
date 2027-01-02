import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:jiumi_inventory/core/theme/app_tokens.dart';
import 'package:jiumi_inventory/core/ui/app_toast.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/features/shared/sku_step_queue.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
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
  static const double _kMinInputWidth = 56;
  static const double _kMaxInputWidth = 124;
  static const double _kInputHorizontalPadding = 4;
  static const double _kInputCaretBuffer = 8;
  static const double _kMinAdaptedFontSize = 11;

  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  late final SkuStepQueue _stepQueue;
  bool _isSettingQuantity = false;
  bool _suppressNextBlurCommit = false;
  bool _reportedFocused = false;
  int _lastInputLength = 0;

  void _reportFocusChanged(bool hasFocus) {
    if (_reportedFocused == hasFocus) return;
    _reportedFocused = hasFocus;
    widget.onQuantityFocusChanged?.call(hasFocus);
  }

  void _syncControllerText(int quantity) {
    final text = quantity.toString();
    if (!_focusNode.hasFocus && _controller.text != text) {
      _controller.text = text;
    }
    _lastInputLength = _controller.text.length;
  }

  ({double inputWidth, double buttonMinWidth, TextStyle? textStyle})
      _resolveStepperMetrics(
    BuildContext context,
    TextStyle? baseStyle,
  ) {
    final activeText = _controller.text.isEmpty ? '0' : _controller.text;
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);

    double measure(String text, TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: textDirection,
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    final measuredWidth = math.max(
      measure('8' * activeText.length, baseStyle),
      measure(activeText, baseStyle),
    );
    final requiredWidth = measuredWidth.ceilToDouble() +
        _kInputHorizontalPadding * 2 +
        _kInputCaretBuffer;
    final inputWidth = requiredWidth.clamp(_kMinInputWidth, _kMaxInputWidth);
    final buttonMinWidth = inputWidth > _kMinInputWidth ? 44.0 : 48.0;

    var resolvedStyle = baseStyle;
    if (requiredWidth > _kMaxInputWidth && measuredWidth > 0) {
      final availableTextWidth = _kMaxInputWidth -
          _kInputHorizontalPadding * 2 -
          _kInputCaretBuffer;
      final baseFontSize = baseStyle?.fontSize ?? 16.0;
      final adaptedFontSize = (baseFontSize *
              (availableTextWidth / measuredWidth))
          .clamp(_kMinAdaptedFontSize, baseFontSize);
      resolvedStyle = baseStyle?.copyWith(fontSize: adaptedFontSize);
    }

    return (
      inputWidth: inputWidth,
      buttonMinWidth: buttonMinWidth,
      textStyle: resolvedStyle,
    );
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
    _lastInputLength = _controller.text.length;
    _focusNode = FocusNode()..addListener(_handleFocusChange);
    _stepQueue = SkuStepQueue(
      initialEntry: widget.skuEntry,
      onDisplayChanged: _handleQueueDisplayChanged,
      onError: _handleQueueError,
    );
  }

  @override
  void didUpdateWidget(covariant _MobileSkuRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isManageMode && widget.isManageMode && _focusNode.hasFocus) {
      _suppressNextBlurCommit = true;
      _focusNode.unfocus();
      _reportFocusChanged(false);
    }
    if (_stepQueue.syncFromWidget(widget.skuEntry)) {
      _syncControllerText(widget.skuEntry.onHandQuantity);
    }
  }

  @override
  void dispose() {
    _stepQueue.dispose();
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
      _lastInputLength = _controller.text.length;
      return;
    }
    if (parsed == current) {
      if (_controller.text != current.toString()) {
        _controller.text = current.toString();
      }
      _lastInputLength = _controller.text.length;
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
        _lastInputLength = _controller.text.length;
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
      try {
        await _commitTypedQuantity();
      } finally {
        _reportFocusChanged(false);
      }
      if (!mounted) return;
    }

    _stepQueue.enqueueStep(step, onStep);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = AppTokens.of(context);
    final sku = widget.skuEntry.sku;
    final qty = _stepQueue.displayedQuantity;
    final isZero = qty == 0;
    final baseQuantityStyle = AppTypography.tabular(
      theme.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
        color: isZero ? tokens.secondaryLabel : tokens.primaryLabel,
      ),
    );
    final stepperMetrics = _resolveStepperMetrics(context, baseQuantityStyle);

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
                    onPressed: _isSettingQuantity || qty <= 0
                        ? null
                        : () => _handleStep(-1),
                    tooltip: l10n.decrementQtyTooltip,
                    icon: const Icon(Icons.remove, size: 20),
                    constraints: BoxConstraints(
                      minWidth: stepperMetrics.buttonMinWidth,
                      minHeight: 48,
                    ),
                    padding: EdgeInsets.zero,
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: stepperMetrics.inputWidth,
                      maxWidth: stepperMetrics.inputWidth,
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
                          enabled: !_isSettingQuantity,
                          textAlign: TextAlign.center,
                          textAlignVertical: TextAlignVertical.center,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.done,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          onChanged: (value) {
                            if (value.length != _lastInputLength) {
                              setState(() => _lastInputLength = value.length);
                            }
                          },
                          onSubmitted: (_) => _commitTypedQuantity(),
                          style: stepperMetrics.textStyle,
                          decoration: const InputDecoration(
                            isCollapsed: true,
                            filled: false,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: _kInputHorizontalPadding,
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
                    onPressed: _isSettingQuantity ? null : () => _handleStep(1),
                    tooltip: l10n.incrementQtyTooltip,
                    icon: const Icon(Icons.add, size: 20),
                    constraints: BoxConstraints(
                      minWidth: stepperMetrics.buttonMinWidth,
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
