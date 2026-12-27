import 'package:flutter/services.dart';
import 'package:jiumi_inventory/core/theme/app_tokens.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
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
  List<String> _colorSuggestions = const [];
  List<String> _sizeSuggestions = const [];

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
    _loadAllSuggestions();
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

  Future<void> _loadAllSuggestions() async {
    final warehouseId = _selectedWarehouseId;
    final results = await Future.wait([
      widget.inventoryService.suggestItemCodes(
        warehouseId: warehouseId,
        query: _itemCodeController.text,
        limit: 8,
      ),
      widget.inventoryService.suggestColors(
        warehouseId: warehouseId,
        query: _colorController.text,
        limit: 8,
      ),
      widget.inventoryService.suggestSizes(
        warehouseId: warehouseId,
        query: _sizeController.text,
        limit: 8,
      ),
    ]);
    if (!mounted || _selectedWarehouseId != warehouseId) return;
    setState(() {
      _itemCodeSuggestions = results[0] as List<StyleSuggestion>;
      _colorSuggestions = results[1] as List<String>;
      _sizeSuggestions = results[2] as List<String>;
    });
  }

  Future<void> _syncNoteForItemCode(String warehouseId, String itemCode) async {
    final exactStyle = await widget.inventoryService.findStyleByItemCode(
      warehouseId: warehouseId,
      itemCode: itemCode,
    );
    if (!mounted ||
        _selectedWarehouseId != warehouseId ||
        _itemCodeController.text != itemCode) {
      return;
    }
    if (_noteEditedManually) return;
    if (exactStyle != null) {
      _noteController.text = exactStyle.note ?? '';
      _noteAutoFilled = true;
    } else if (_noteAutoFilled) {
      _noteController.clear();
      _noteAutoFilled = false;
    }
  }

  Future<void> _onItemCodeChanged(String value) async {
    final warehouseId = _selectedWarehouseId;
    final suggestions = await widget.inventoryService.suggestItemCodes(
      warehouseId: warehouseId,
      query: value,
      limit: 8,
    );
    if (!mounted || _selectedWarehouseId != warehouseId) return;
    setState(() {
      _itemCodeSuggestions = suggestions;
    });
    await _syncNoteForItemCode(warehouseId, value);
  }

  Future<void> _onColorChanged(String value) async {
    final warehouseId = _selectedWarehouseId;
    final suggestions = await widget.inventoryService.suggestColors(
      warehouseId: warehouseId,
      query: value,
      limit: 8,
    );
    if (!mounted || _selectedWarehouseId != warehouseId) return;
    setState(() {
      _colorSuggestions = suggestions;
    });
  }

  Future<void> _onSizeChanged(String value) async {
    final warehouseId = _selectedWarehouseId;
    final suggestions = await widget.inventoryService.suggestSizes(
      warehouseId: warehouseId,
      query: value,
      limit: 8,
    );
    if (!mounted || _selectedWarehouseId != warehouseId) return;
    setState(() {
      _sizeSuggestions = suggestions;
    });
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

  void _selectDimensionSuggestion(
    TextEditingController controller,
    String value,
    Future<void> Function(String) onChanged,
  ) {
    controller.text = value;
    controller.selection = TextSelection.collapsed(offset: value.length);
    onChanged(value);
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
      await _loadAllSuggestions();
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
    required String title,
    required AppTokens tokens,
    required ThemeData theme,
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
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: theme.textTheme.labelLarge?.copyWith(
                color: tokens.secondaryLabel,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          ...children,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = context.appTokens;

    final suggestionChipTheme = theme.chipTheme.copyWith(
      backgroundColor: tokens.subtleFill,
      side: BorderSide(color: tokens.hairlineBorder),
      shape: const RoundedRectangleBorder(
        borderRadius: AppRadius.chipBorder,
      ),
      labelStyle: theme.textTheme.labelMedium?.copyWith(
        color: tokens.primaryLabel,
      ),
    );

    final isLargeText = MediaQuery.textScalerOf(context).scale(14) >= 19.0;

    final sizeField = TextField(
      key: const Key('mobile_register_size_field'),
      controller: _sizeController,
      focusNode: _sizeFocusNode,
      onChanged: _onSizeChanged,
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(
        labelText: '${l10n.sizeLabel} *',
        hintText: l10n.sizeHint,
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
    final sizeSuggestionsStrip = SuggestionChipStrip<String>(
      items: _sizeSuggestions,
      labelBuilder: (s) => s,
      keyPrefix: 'suggest_size_',
      onSelected: (s) => _selectDimensionSuggestion(
        _sizeController,
        s,
        _onSizeChanged,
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
              child: ChipTheme(
                data: suggestionChipTheme,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_errorMessage != null) ...[
                      Container(
                        key: const Key('mobile_register_error_banner'),
                        padding: const EdgeInsets.all(AppSpacing.md),
                        decoration: BoxDecoration(
                          color: tokens.destructiveTint,
                          borderRadius: AppRadius.controlBorder,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.error_outline,
                                size: 18,
                                color: tokens.onDestructiveTint,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Text(
                                _errorMessage!,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: tokens.onDestructiveTint,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    _buildSectionCard(
                      key: const Key('mobile_register_style_section'),
                      title:
                          '${l10n.targetWarehouseLabel} · ${l10n.itemCodeLabel}',
                      tokens: tokens,
                      theme: theme,
                      children: [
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
                                    _noteEditedManually = false;
                                  });
                                  _loadAllSuggestions();
                                  _syncNoteForItemCode(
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
                      title:
                          '${l10n.colorLabel} · ${l10n.sizeLabel} · ${l10n.quantityLabel}',
                      tokens: tokens,
                      theme: theme,
                      children: [
                        TextField(
                          key: const Key('mobile_register_color_field'),
                          controller: _colorController,
                          onChanged: _onColorChanged,
                          textInputAction: TextInputAction.next,
                          decoration: InputDecoration(
                            labelText: '${l10n.colorLabel} *',
                            hintText: l10n.colorHint,
                          ),
                        ),
                        SuggestionChipStrip<String>(
                          items: _colorSuggestions,
                          labelBuilder: (c) => c,
                          keyPrefix: 'suggest_color_',
                          onSelected: (c) => _selectDimensionSuggestion(
                            _colorController,
                            c,
                            _onColorChanged,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        if (isLargeText) ...[
                          sizeField,
                          sizeSuggestionsStrip,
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
                          sizeSuggestionsStrip,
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
