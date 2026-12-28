import 'package:flutter/services.dart';
import 'package:jiumi_inventory/core/theme/app_tokens.dart';
import 'package:jiumi_inventory/core/ui/ascii_uppercase_text_input_formatter.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/features/mobile_inventory/widgets/linked_dimension_sheet.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/dialog_components.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:material_ui/material_ui.dart';

class RegisterStockPageResult {
  const RegisterStockPageResult({
    required this.lastResult,
    required this.anySaved,
    this.savedOnClose = false,
  });

  final RegisterStockResult? lastResult;
  final bool anySaved;
  final bool savedOnClose;
}

class RegisterStockPage extends StatefulWidget {
  const RegisterStockPage({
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
  State<RegisterStockPage> createState() => _RegisterStockPageState();
}

class _RegisterStockPageState extends State<RegisterStockPage> {
  late String _selectedWarehouseId;
  late final TextEditingController _itemCodeController;
  late final TextEditingController _colorController;
  late final TextEditingController _sizeController;
  late final TextEditingController _qtyController;
  late final TextEditingController _noteController;
  final FocusNode _sizeFocusNode = FocusNode();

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

  Future<void> _openColorPicker() async {
    FocusScope.of(context).unfocus();
    final picked = await showLinkedColorSheet(
      context: context,
      linkedStyle: _linkedStyle,
      currentItemCode: _itemCodeController.text,
      currentColor: _colorController.text,
    );
    if (!mounted || picked == null) return;
    _colorController.text = picked;
    _colorController.selection = TextSelection.collapsed(offset: picked.length);
    setState(() {});
  }

  Future<void> _openSizePicker() async {
    FocusScope.of(context).unfocus();
    final picked = await showLinkedSizeSheet(
      context: context,
      linkedStyle: _linkedStyle,
      currentItemCode: _itemCodeController.text,
      currentColor: _colorController.text,
      currentSize: _sizeController.text,
    );
    if (!mounted || picked == null) return;
    _sizeController.text = picked;
    _sizeController.selection = TextSelection.collapsed(offset: picked.length);
    setState(() {});
  }

  Future<void> _submit({required bool continueSameStyle}) async {
    if (_isSubmitting) return;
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
          RegisterStockPageResult(
            lastResult: result,
            anySaved: true,
            savedOnClose: true,
          ),
        );
        return;
      }

      _itemCodeController.text = result.itemCode;
      _colorController.text = result.color;
      _noteController.text = result.note ?? '';
      _sizeController.clear();
      _qtyController.clear();
      _noteEditedManually = false;
      _noteAutoFilled = result.note != null && result.note!.isNotEmpty;

      final feedbackMessage = result.wasSkuMerged
          ? l10n.mergedQuantitySnack(result.onHandQuantity)
          : l10n.savedContinueSnack;

      setState(() {
        _isSubmitting = false;
        _statusBanner = feedbackMessage;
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

  Widget _buildSectionCard({
    required Key key,
    required AppTokens tokens,
    required List<Widget> children,
  }) {
    return Container(
      key: key,
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: AppRadius.cardBorder,
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = context.appTokens;

    final isLargeText = MediaQuery.textScalerOf(context).scale(14) >= 19.0;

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
      sizeTriggerLabel = l10n.linkedPickColorFirstShort;
    } else if (linkedStyle != null && trimmedColor.isNotEmpty) {
      sizeTriggerLabel = l10n.linkedNewColorShort;
    } else if (trimmedItemCode.isNotEmpty) {
      sizeTriggerLabel = l10n.linkedNewStyleShort;
    } else {
      sizeTriggerLabel = l10n.linkedNoRecordLabel;
    }

    final sizeField = TextField(
      key: const Key('mobile_register_size_field'),
      controller: _sizeController,
      focusNode: _sizeFocusNode,
      textInputAction: TextInputAction.next,
      inputFormatters: const [
        AsciiUppercaseTextInputFormatter(),
      ],
      decoration: InputDecoration(
        labelText: '${l10n.sizeLabel} *',
        hintText: l10n.sizeHint,
        suffixIconConstraints: const BoxConstraints(minHeight: 36),
        suffixIcon: LinkedPickerTriggerButton(
          key: const Key('mobile_register_size_picker_trigger'),
          label: sizeTriggerLabel,
          highlighted: hasLinkedSizes,
          compact: true,
          onPressed: _openSizePicker,
        ),
      ),
    );
    final qtyField = TextField(
      key: const Key('mobile_register_qty_field'),
      controller: _qtyController,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.next,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
      ],
      style: AppTypography.tabular(theme.textTheme.bodyLarge),
      decoration: InputDecoration(
        labelText: '${l10n.quantityLabel} *',
      ),
    );

    final saveContinueButton = OutlinedButton(
      key: const Key('mobile_register_save_continue'),
      onPressed: _isSubmitting ? null : () => _submit(continueSameStyle: true),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
      ),
      child: Text(
        l10n.saveAndContinueButton,
        textAlign: TextAlign.center,
        softWrap: true,
      ),
    );
    final saveReturnButton = FilledButton(
      key: const Key('mobile_register_save_return'),
      onPressed: _isSubmitting ? null : () => _submit(continueSameStyle: false),
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
      ),
      child: Text(
        l10n.saveAndReturnButton,
        textAlign: TextAlign.center,
        softWrap: true,
      ),
    );

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(
        title: Text(l10n.registerDialogTitle),
        backgroundColor: tokens.surface,
        foregroundColor: tokens.primaryLabel,
        surfaceTintColor: Colors.transparent,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(
            height: 1,
            thickness: 1,
            color: tokens.hairlineBorder,
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: _isSubmitting
              ? null
              : () => Navigator.of(context).pop(
                    RegisterStockPageResult(
                      lastResult: _lastResult,
                      anySaved: _anySaved,
                    ),
                  ),
        ),
      ),
      body: Column(
        children: [
          if (_statusBanner != null)
            Container(
              key: const Key('mobile_register_status_banner'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ),
              decoration: BoxDecoration(
                color: tokens.successTint,
                border: Border(
                  bottom: BorderSide(color: tokens.hairlineBorder),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.check_circle_outline,
                      size: 18,
                      color: tokens.onSuccessTint,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      _statusBanner!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: tokens.onSuccessTint,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                AppSpacing.xxl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_errorMessage != null) ...[
                    DialogErrorBanner(
                      key: const Key('mobile_register_error_banner'),
                      message: _errorMessage!,
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  _buildSectionCard(
                    key: const Key('mobile_register_style_section'),
                    tokens: tokens,
                    children: [
                      Text(
                        l10n.targetWarehouseLabel,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: tokens.secondaryLabel,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          for (final w in widget.warehouses)
                            ChoiceChip(
                              key: Key('mobile_register_warehouse_${w.id}'),
                              label: Text(w.name),
                              selected: w.id == _selectedWarehouseId,
                              selectedColor: tokens.brandTint,
                              backgroundColor: tokens.subtleFill,
                              checkmarkColor: tokens.onBrandTint,
                              labelStyle: theme.textTheme.labelLarge?.copyWith(
                                color: w.id == _selectedWarehouseId
                                    ? tokens.onBrandTint
                                    : tokens.primaryLabel,
                                fontWeight: w.id == _selectedWarehouseId
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                              side: BorderSide(
                                color: w.id == _selectedWarehouseId
                                    ? tokens.brandFill
                                    : tokens.hairlineBorder,
                              ),
                              shape: const RoundedRectangleBorder(
                                borderRadius: AppRadius.chipBorder,
                              ),
                              onSelected: (_) {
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
                      const SizedBox(height: AppSpacing.lg),
                      TextField(
                        key: const Key('mobile_register_item_code_field'),
                        controller: _itemCodeController,
                        onChanged: _onItemCodeChanged,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: '${l10n.itemCodeLabel} *',
                          hintText: l10n.itemCodeHint,
                        ),
                      ),
                      if (linkedStyle != null || trimmedItemCode.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          linkedStyle != null
                              ? l10n.linkedStyleSummaryCompact(
                                  linkedColors.length,
                                  linkedStyle.totalOnHandQuantity,
                                )
                              : l10n.linkedStyleNewBadge,
                          key: const Key(
                            'mobile_register_linked_style_summary',
                          ),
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
                      ],
                      SuggestionChipStrip<StyleSuggestion>(
                        items: _itemCodeSuggestions,
                        labelBuilder: (s) => s.itemCode,
                        keyPrefix: 'suggest_item_code_',
                        onSelected: _selectItemCodeSuggestion,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _buildSectionCard(
                    key: const Key('mobile_register_sku_section'),
                    tokens: tokens,
                    children: [
                      TextField(
                        key: const Key('mobile_register_color_field'),
                        controller: _colorController,
                        onChanged: _onColorChanged,
                        textInputAction: TextInputAction.next,
                        decoration: InputDecoration(
                          labelText: '${l10n.colorLabel} *',
                          hintText: l10n.colorHint,
                          suffixIconConstraints: const BoxConstraints(
                            minHeight: 36,
                          ),
                          suffixIcon: LinkedPickerTriggerButton(
                            key: const Key(
                              'mobile_register_color_picker_trigger',
                            ),
                            label: colorTriggerLabel,
                            highlighted: hasLinkedColors,
                            onPressed: _openColorPicker,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      if (isLargeText) ...[
                        sizeField,
                        const SizedBox(height: AppSpacing.md),
                        qtyField,
                      ] else ...[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 3, child: sizeField),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(flex: 2, child: qtyField),
                          ],
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      TextField(
                        key: const Key('mobile_register_note_field'),
                        controller: _noteController,
                        onChanged: (_) {
                          _noteEditedManually = true;
                          _noteAutoFilled = false;
                        },
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          labelText: l10n.noteLabel,
                          hintText: l10n.noteHint,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Material(
            color: tokens.surface,
            elevation: 0,
            child: Container(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: tokens.hairlineBorder),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.lg,
                    AppSpacing.md,
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      if (isLargeText || constraints.maxWidth < 320) {
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            saveContinueButton,
                            const SizedBox(height: AppSpacing.sm),
                            saveReturnButton,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: saveContinueButton),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(child: saveReturnButton),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
