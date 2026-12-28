import 'package:flutter/services.dart';
import 'package:jiumi_inventory/core/theme/app_tokens.dart';
import 'package:jiumi_inventory/core/ui/ascii_uppercase_text_input_formatter.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/features/mobile_inventory/widgets/linked_dimension_sheet.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/dialog_components.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/linked_dimension_popover.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:material_ui/material_ui.dart';

enum _DesktopPopoverKind { color, size }

class RegisterStockDialogResult {
  const RegisterStockDialogResult({
    required this.lastResult,
    required this.anySaved,
    this.savedOnClose = false,
  });

  final RegisterStockResult? lastResult;
  final bool anySaved;
  final bool savedOnClose;
}

class RegisterStockDialog extends StatefulWidget {
  const RegisterStockDialog({
    super.key,
    required this.inventoryService,
    required this.warehouses,
    required this.initialWarehouseId,
    this.initialItemCode,
    this.initialNote,
    this.onStockSaved,
  });

  final InventoryService inventoryService;
  final List<Warehouse> warehouses;
  final String initialWarehouseId;
  final String? initialItemCode;
  final String? initialNote;
  final void Function(RegisterStockResult result)? onStockSaved;

  @override
  State<RegisterStockDialog> createState() => _RegisterStockDialogState();
}

class _RegisterStockDialogState extends State<RegisterStockDialog> {
  late String _selectedWarehouseId;
  late final TextEditingController _itemCodeController;
  late final TextEditingController _colorController;
  late final TextEditingController _sizeController;
  late final TextEditingController _qtyController;
  late final TextEditingController _noteController;
  final FocusNode _sizeFocusNode = FocusNode();

  final LayerLink _colorLayerLink = LayerLink();
  final LayerLink _sizeLayerLink = LayerLink();
  final OverlayPortalController _colorPopoverController =
      OverlayPortalController();
  final OverlayPortalController _sizePopoverController =
      OverlayPortalController();
  _DesktopPopoverKind? _activePopover;

  List<StyleSuggestion> _itemCodeSuggestions = const [];
  LinkedStyleStock? _linkedStyle;
  int _linkedLoadSeq = 0;

  bool _isSubmitting = false;
  bool _anySaved = false;
  bool _noteEditedManually = false;
  bool _noteAutoFilled = false;
  RegisterStockResult? _lastResult;
  String? _errorMessage;
  String? _statusBanner;

  @override
  void initState() {
    super.initState();
    _selectedWarehouseId = widget.initialWarehouseId;
    _itemCodeController = TextEditingController(
      text: widget.initialItemCode ?? '',
    );
    _colorController = TextEditingController();
    _sizeController = TextEditingController();
    _qtyController = TextEditingController(text: '1');
    _noteController = TextEditingController(text: widget.initialNote ?? '');
    _noteAutoFilled =
        widget.initialNote != null && widget.initialNote!.isNotEmpty;
    _loadItemCodeSuggestions();
    _refreshLinkedStyle(_selectedWarehouseId, _itemCodeController.text);
  }

  @override
  void dispose() {
    _itemCodeController.dispose();
    _colorController.dispose();
    _sizeController.dispose();
    _qtyController.dispose();
    _noteController.dispose();
    _sizeFocusNode.dispose();
    super.dispose();
  }

  void _closePopover() {
    if (_activePopover == null) return;
    if (_colorPopoverController.isShowing) {
      _colorPopoverController.hide();
    }
    if (_sizePopoverController.isShowing) {
      _sizePopoverController.hide();
    }
    setState(() {
      _activePopover = null;
    });
  }

  void _togglePopover(_DesktopPopoverKind kind) {
    if (_activePopover == kind) {
      _closePopover();
      return;
    }
    if (_colorPopoverController.isShowing) {
      _colorPopoverController.hide();
    }
    if (_sizePopoverController.isShowing) {
      _sizePopoverController.hide();
    }
    setState(() {
      _activePopover = kind;
    });
    if (kind == _DesktopPopoverKind.color) {
      _colorPopoverController.show();
    } else {
      _sizePopoverController.show();
    }
  }

  Future<void> _loadItemCodeSuggestions() async {
    final warehouseId = _selectedWarehouseId;
    final query = _itemCodeController.text;
    final suggestions = await widget.inventoryService.suggestItemCodes(
      warehouseId: warehouseId,
      query: query,
      limit: 8,
    );
    if (!mounted ||
        _selectedWarehouseId != warehouseId ||
        _itemCodeController.text != query) {
      return;
    }
    setState(() {
      _itemCodeSuggestions = suggestions;
    });
  }

  Future<void> _refreshLinkedStyle(String warehouseId, String itemCode) async {
    final seq = ++_linkedLoadSeq;
    final linked = await widget.inventoryService.getLinkedStyleStock(
      warehouseId: warehouseId,
      itemCode: itemCode,
    );
    if (!mounted ||
        seq != _linkedLoadSeq ||
        _selectedWarehouseId != warehouseId ||
        _itemCodeController.text != itemCode) {
      return;
    }
    setState(() {
      _linkedStyle = linked;
    });
    if (_noteEditedManually) return;
    if (linked != null) {
      _noteController.text = linked.note ?? '';
      _noteAutoFilled = true;
    } else if (_noteAutoFilled) {
      _noteController.clear();
      _noteAutoFilled = false;
    }
  }

  Future<void> _onItemCodeChanged(String value) async {
    _closePopover();
    final warehouseId = _selectedWarehouseId;
    await Future.wait([
      _loadItemCodeSuggestions(),
      _refreshLinkedStyle(warehouseId, value),
    ]);
  }

  void _onColorChanged(String _) {
    setState(() {});
  }

  void _selectItemCodeSuggestion(StyleSuggestion suggestion) {
    _itemCodeController.text = suggestion.itemCode;
    _itemCodeController.selection = TextSelection.collapsed(
      offset: suggestion.itemCode.length,
    );
    if (!_noteEditedManually || _noteController.text.trim().isEmpty) {
      _noteController.text = suggestion.note ?? '';
      _noteEditedManually = false;
      _noteAutoFilled = true;
    }
    _onItemCodeChanged(suggestion.itemCode);
  }

  void _selectLinkedColor(String color) {
    _colorController.text = color;
    _colorController.selection = TextSelection.collapsed(offset: color.length);
    _closePopover();
    setState(() {});
  }

  void _selectLinkedSize(String size) {
    _sizeController.text = size;
    _sizeController.selection = TextSelection.collapsed(offset: size.length);
    _closePopover();
    setState(() {});
  }

  Future<void> _submit({required bool continueSameStyle}) async {
    if (_isSubmitting) return;
    _closePopover();
    final l10n = AppLocalizations.of(context)!;
    final qtyText = _qtyController.text.trim();
    final quantity = int.tryParse(qtyText);

    if (quantity == null || quantity < 0) {
      setState(() {
        _errorMessage = l10n.invalidQuantityError;
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final noteToSubmit =
          !_noteEditedManually && _noteController.text.trim().isEmpty
              ? null
              : _noteController.text;
      final result = await widget.inventoryService.registerStock(
        warehouseId: _selectedWarehouseId,
        itemCode: _itemCodeController.text,
        color: _colorController.text,
        size: _sizeController.text,
        quantity: quantity,
        note: noteToSubmit,
      );
      if (!mounted) return;

      _anySaved = true;
      _lastResult = result;
      widget.onStockSaved?.call(result);

      if (!continueSameStyle) {
        Navigator.of(context).pop(
          RegisterStockDialogResult(
            lastResult: result,
            anySaved: true,
            savedOnClose: true,
          ),
        );
        return;
      }

      // Preserve warehouse, itemCode, color, and note; clear size and quantity.
      _itemCodeController.text = result.itemCode;
      _colorController.text = result.color;
      _noteController.text = result.note ?? '';
      _sizeController.clear();
      _qtyController.clear();
      _noteEditedManually = false;
      _noteAutoFilled = result.note != null && result.note!.isNotEmpty;

      setState(() {
        _isSubmitting = false;
        _statusBanner = result.wasSkuMerged
            ? l10n.mergedQuantitySnack(result.onHandQuantity)
            : l10n.savedContinueSnack;
      });
      await Future.wait([
        _loadItemCodeSuggestions(),
        _refreshLinkedStyle(_selectedWarehouseId, _itemCodeController.text),
      ]);
      if (mounted) {
        _sizeFocusNode.requestFocus();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = l10n.localizeInventoryError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);

    final trimmedItemCode = _itemCodeController.text.trim();
    final trimmedColor = _colorController.text.trim();
    final linkedStyle = _linkedStyle;
    final linkedColors = linkedStyle?.colors ?? const <LinkedColorSummary>[];
    final linkedSizes = linkedStyle == null || trimmedColor.isEmpty
        ? const <LinkedSizeEntry>[]
        : linkedStyle.sizesForColor(trimmedColor);

    final hasLinkedColors = linkedColors.isNotEmpty;
    final colorTriggerLabel = hasLinkedColors
        ? l10n.linkedColorCountLabel(linkedColors.length)
        : (trimmedItemCode.isNotEmpty
            ? l10n.linkedStyleNewBadge
            : l10n.linkedNoRecordLabel);

    final hasLinkedSizes = linkedSizes.isNotEmpty;
    final String sizeTriggerLabel;
    if (hasLinkedSizes) {
      sizeTriggerLabel = l10n.linkedSizeCountLabel(linkedSizes.length);
    } else if (linkedStyle != null && trimmedColor.isEmpty) {
      sizeTriggerLabel = l10n.linkedPickColorFirstLabel;
    } else if (linkedStyle != null && trimmedColor.isNotEmpty) {
      sizeTriggerLabel = l10n.linkedNewColorLabel;
    } else if (trimmedItemCode.isNotEmpty) {
      sizeTriggerLabel = l10n.linkedStyleNewBadge;
    } else {
      sizeTriggerLabel = l10n.linkedNoRecordLabel;
    }

    return Actions(
      actions: {
        DismissIntent: _ConditionalDismissPopoverAction(
          canDismiss: () => _activePopover != null,
          onDismiss: _closePopover,
        ),
      },
      child: AlertDialog(
        backgroundColor: tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardBorder,
          side: BorderSide(color: tokens.hairlineBorder),
        ),
        title: Row(
          children: [
            Icon(Icons.add_box_outlined, color: tokens.brandText, size: 22),
            const SizedBox(width: AppSpacing.sm),
            Text(
              l10n.registerDialogTitle,
              style: theme.textTheme.titleMedium?.copyWith(
                color: tokens.primaryLabel,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_errorMessage != null) ...[
                  DialogErrorBanner(message: _errorMessage!),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (_statusBanner != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm + 2,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.successTint,
                      borderRadius: AppRadius.controlBorder,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(
                            Icons.check_circle_outline,
                            size: 16,
                            color: tokens.onSuccessTint,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            _statusBanner!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: tokens.onSuccessTint,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      l10n.targetWarehouseLabel,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: tokens.secondaryLabel,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          for (final w in widget.warehouses)
                            ChoiceChip(
                              key: Key('register_warehouse_${w.id}'),
                              label: Text(w.name),
                              selected: w.id == _selectedWarehouseId,
                              selectedColor: tokens.brandTint,
                              backgroundColor: tokens.subtleFill,
                              side: BorderSide(
                                color: w.id == _selectedWarehouseId
                                    ? tokens.brandFill
                                    : tokens.hairlineBorder,
                              ),
                              shape: const RoundedRectangleBorder(
                                borderRadius: AppRadius.chipBorder,
                              ),
                              labelStyle: theme.textTheme.labelMedium?.copyWith(
                                color: w.id == _selectedWarehouseId
                                    ? tokens.onBrandTint
                                    : tokens.primaryLabel,
                                fontWeight: w.id == _selectedWarehouseId
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                              onSelected: (_) {
                                _closePopover();
                                setState(() {
                                  _selectedWarehouseId = w.id;
                                  _linkedStyle = null;
                                  _noteEditedManually = false;
                                });
                                _loadItemCodeSuggestions();
                                _refreshLinkedStyle(
                                  w.id,
                                  _itemCodeController.text,
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      '${l10n.itemCodeLabel} *',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: tokens.secondaryLabel,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    if (linkedStyle != null || trimmedItemCode.isNotEmpty)
                      Expanded(
                        child: Text(
                          linkedStyle != null
                              ? l10n.linkedStyleSummaryFull(
                                  linkedColors.length,
                                  linkedStyle.totalSkuCount,
                                  linkedStyle.totalOnHandQuantity,
                                )
                              : l10n.linkedStyleNewHint,
                          key: const Key('register_linked_style_summary'),
                          textAlign: TextAlign.end,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.tabular(
                            theme.textTheme.labelMedium?.copyWith(
                              color: linkedStyle != null
                                  ? tokens.brandText
                                  : tokens.secondaryLabel,
                              fontWeight: linkedStyle != null
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                TextField(
                  key: const Key('register_item_code_field'),
                  controller: _itemCodeController,
                  onChanged: _onItemCodeChanged,
                  decoration: InputDecoration(
                    hintText: l10n.itemCodeHint,
                    isDense: true,
                  ),
                ),
                SuggestionChipStrip<StyleSuggestion>(
                  items: _itemCodeSuggestions,
                  labelBuilder: (s) => s.itemCode,
                  keyPrefix: 'suggest_item_code_',
                  onSelected: _selectItemCodeSuggestion,
                ),
                const SizedBox(height: AppSpacing.md),
                LayoutBuilder(
                  builder: (context, constraints) {
                    return OverlayPortal(
                      controller: _colorPopoverController,
                      overlayChildBuilder: (_) => DesktopAnchoredPopoverOverlay(
                        layerLink: _colorLayerLink,
                        width: constraints.maxWidth,
                        onDismiss: _closePopover,
                        child: DesktopLinkedColorPopover(
                          linkedStyle: _linkedStyle,
                          currentItemCode: _itemCodeController.text,
                          currentColor: _colorController.text,
                          onSelected: _selectLinkedColor,
                        ),
                      ),
                      child: CompositedTransformTarget(
                        link: _colorLayerLink,
                        child: TextField(
                          key: const Key('register_color_field'),
                          controller: _colorController,
                          onChanged: _onColorChanged,
                          decoration: InputDecoration(
                            labelText: '${l10n.colorLabel} *',
                            hintText: l10n.colorHint,
                            isDense: true,
                            suffixIconConstraints: const BoxConstraints(
                              minHeight: 34,
                            ),
                            suffixIcon: LinkedPickerTriggerButton(
                              key: const Key('register_color_picker_trigger'),
                              label: colorTriggerLabel,
                              highlighted: hasLinkedColors,
                              isOpen:
                                  _activePopover == _DesktopPopoverKind.color,
                              onPressed: () =>
                                  _togglePopover(_DesktopPopoverKind.color),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          return OverlayPortal(
                            controller: _sizePopoverController,
                            overlayChildBuilder: (_) =>
                                DesktopAnchoredPopoverOverlay(
                              layerLink: _sizeLayerLink,
                              width: constraints.maxWidth,
                              onDismiss: _closePopover,
                              child: DesktopLinkedSizePopover(
                                linkedStyle: _linkedStyle,
                                currentItemCode: _itemCodeController.text,
                                currentColor: _colorController.text,
                                currentSize: _sizeController.text,
                                onSelected: _selectLinkedSize,
                              ),
                            ),
                            child: CompositedTransformTarget(
                              link: _sizeLayerLink,
                              child: TextField(
                                key: const Key('register_size_field'),
                                controller: _sizeController,
                                focusNode: _sizeFocusNode,
                                inputFormatters: const [
                                  AsciiUppercaseTextInputFormatter(),
                                ],
                                decoration: InputDecoration(
                                  labelText: '${l10n.sizeLabel} *',
                                  hintText: l10n.sizeHint,
                                  isDense: true,
                                  suffixIconConstraints: const BoxConstraints(
                                    minHeight: 34,
                                  ),
                                  suffixIcon: LinkedPickerTriggerButton(
                                    key: const Key(
                                      'register_size_picker_trigger',
                                    ),
                                    label: sizeTriggerLabel,
                                    highlighted: hasLinkedSizes,
                                    isOpen: _activePopover ==
                                        _DesktopPopoverKind.size,
                                    onPressed: () =>
                                        _togglePopover(_DesktopPopoverKind.size),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        key: const Key('register_qty_field'),
                        controller: _qtyController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        style: AppTypography.tabular(
                          theme.textTheme.bodyMedium,
                        ),
                        decoration: InputDecoration(
                          labelText: '${l10n.quantityLabel} *',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  key: const Key('register_note_field'),
                  controller: _noteController,
                  onChanged: (_) {
                    _noteEditedManually = true;
                    _noteAutoFilled = false;
                  },
                  decoration: InputDecoration(
                    labelText: l10n.noteLabel,
                    hintText: l10n.noteHint,
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.sm,
          AppSpacing.xl,
          AppSpacing.lg,
        ),
        actions: [
          TextButton(
            onPressed: _isSubmitting
                ? null
                : () {
                    _closePopover();
                    Navigator.of(context).pop(
                      RegisterStockDialogResult(
                        lastResult: _lastResult,
                        anySaved: _anySaved,
                      ),
                    );
                  },
            child: Text(l10n.cancelButton),
          ),
          OutlinedButton(
            key: const Key('register_save_continue_button'),
            onPressed:
                _isSubmitting ? null : () => _submit(continueSameStyle: true),
            child: Text(l10n.saveAndContinueButton),
          ),
          FilledButton(
            key: const Key('register_save_return_button'),
            onPressed:
                _isSubmitting ? null : () => _submit(continueSameStyle: false),
            child: Text(l10n.saveAndReturnButton),
          ),
        ],
      ),
    );
  }
}

class _ConditionalDismissPopoverAction extends Action<DismissIntent> {
  _ConditionalDismissPopoverAction({
    required this.canDismiss,
    required this.onDismiss,
  });

  final bool Function() canDismiss;
  final VoidCallback onDismiss;

  @override
  bool isEnabled(DismissIntent intent) => canDismiss();

  @override
  Object? invoke(DismissIntent intent) {
    onDismiss();
    return null;
  }
}
