import 'package:flutter/services.dart';
import 'package:jiumi_inventory/core/theme/app_tokens.dart';
import 'package:jiumi_inventory/core/ui/ascii_uppercase_text_input_formatter.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/dialog_components.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:material_ui/material_ui.dart';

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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);

    return AlertDialog(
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
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              TextField(
                key: const Key('register_item_code_field'),
                controller: _itemCodeController,
                onChanged: _onItemCodeChanged,
                decoration: InputDecoration(
                  labelText: '${l10n.itemCodeLabel} *',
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
              TextField(
                key: const Key('register_color_field'),
                controller: _colorController,
                onChanged: _onColorChanged,
                decoration: InputDecoration(
                  labelText: '${l10n.colorLabel} *',
                  hintText: l10n.colorHint,
                  isDense: true,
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
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      key: const Key('register_size_field'),
                      controller: _sizeController,
                      focusNode: _sizeFocusNode,
                      onChanged: _onSizeChanged,
                      inputFormatters: const [
                        AsciiUppercaseTextInputFormatter(),
                      ],
                      decoration: InputDecoration(
                        labelText: '${l10n.sizeLabel} *',
                        hintText: l10n.sizeHint,
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      key: const Key('register_qty_field'),
                      controller: _qtyController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: AppTypography.tabular(theme.textTheme.bodyMedium),
                      decoration: InputDecoration(
                        labelText: '${l10n.quantityLabel} *',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              SuggestionChipStrip<String>(
                items: _sizeSuggestions,
                labelBuilder: (s) => s,
                keyPrefix: 'suggest_size_',
                onSelected: (s) => _selectDimensionSuggestion(
                  _sizeController,
                  s,
                  _onSizeChanged,
                ),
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
              : () => Navigator.of(context).pop(
                    RegisterStockDialogResult(
                      lastResult: _lastResult,
                      anySaved: _anySaved,
                    ),
                  ),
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
    );
  }
}
