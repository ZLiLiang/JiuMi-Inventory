import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/dialog_components.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:material_ui/material_ui.dart';

class EditStyleDialog extends StatefulWidget {
  const EditStyleDialog({
    super.key,
    required this.inventoryService,
    required this.style,
  });

  final InventoryService inventoryService;
  final Style style;

  @override
  State<EditStyleDialog> createState() => _EditStyleDialogState();
}

class _EditStyleDialogState extends State<EditStyleDialog> {
  late final TextEditingController _itemCodeController;
  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    _itemCodeController = TextEditingController(text: widget.style.itemCode);
    _noteController = TextEditingController(text: widget.style.note ?? '');
  }

  @override
  void dispose() {
    _itemCodeController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return _InventoryFormDialog(
      title: l10n.editStyleDialogTitle,
      saveButtonKey: const Key('edit_style_save_button'),
      onSubmit: () => widget.inventoryService.updateStyle(
        styleId: widget.style.id,
        itemCode: _itemCodeController.text,
        note: _noteController.text,
      ),
      fields: [
        TextField(
          key: const Key('edit_style_item_code_field'),
          controller: _itemCodeController,
          decoration: InputDecoration(
            labelText: '${l10n.itemCodeLabel} *',
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const Key('edit_style_note_field'),
          controller: _noteController,
          decoration: InputDecoration(
            labelText: l10n.noteLabel,
            hintText: l10n.noteHint,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
      ],
    );
  }
}

class EditSkuDialog extends StatefulWidget {
  const EditSkuDialog({
    super.key,
    required this.inventoryService,
    required this.sku,
  });

  final InventoryService inventoryService;
  final SkusData sku;

  @override
  State<EditSkuDialog> createState() => _EditSkuDialogState();
}

class _EditSkuDialogState extends State<EditSkuDialog> {
  late final TextEditingController _colorController;
  late final TextEditingController _sizeController;

  @override
  void initState() {
    super.initState();
    _colorController = TextEditingController(text: widget.sku.color);
    _sizeController = TextEditingController(text: widget.sku.size);
  }

  @override
  void dispose() {
    _colorController.dispose();
    _sizeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return _InventoryFormDialog(
      title: l10n.editSkuDialogTitle,
      saveButtonKey: const Key('edit_sku_save_button'),
      onSubmit: () => widget.inventoryService.updateSku(
        skuId: widget.sku.id,
        color: _colorController.text,
        size: _sizeController.text,
      ),
      fields: [
        TextField(
          key: const Key('edit_sku_color_field'),
          controller: _colorController,
          decoration: InputDecoration(
            labelText: '${l10n.colorLabel} *',
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const Key('edit_sku_size_field'),
          controller: _sizeController,
          decoration: InputDecoration(
            labelText: '${l10n.sizeLabel} *',
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
      ],
    );
  }
}

class ConfirmDeleteDialog extends StatelessWidget {
  const ConfirmDeleteDialog({
    super.key,
    required this.title,
    required this.message,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 400,
        child: Text(message),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancelButton),
        ),
        FilledButton(
          key: const Key('confirm_delete_button'),
          onPressed: () => Navigator.of(context).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.error,
            foregroundColor: colorScheme.onError,
          ),
          child: Text(l10n.deleteButton),
        ),
      ],
    );
  }
}

class _InventoryFormDialog extends StatefulWidget {
  const _InventoryFormDialog({
    required this.title,
    required this.saveButtonKey,
    required this.onSubmit,
    required this.fields,
  });

  final String title;
  final Key saveButtonKey;
  final Future<void> Function() onSubmit;
  final List<Widget> fields;

  @override
  State<_InventoryFormDialog> createState() => _InventoryFormDialogState();
}

class _InventoryFormDialogState extends State<_InventoryFormDialog> {
  bool _isSaving = false;
  String? _errorMessage;

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      await widget.onSubmit();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() {
        _isSaving = false;
        _errorMessage = l10n.localizeInventoryError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_errorMessage != null) ...[
              DialogErrorBanner(message: _errorMessage!),
              const SizedBox(height: 12),
            ],
            ...widget.fields,
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.cancelButton),
        ),
        FilledButton(
          key: widget.saveButtonKey,
          onPressed: _isSaving ? null : _save,
          child: Text(l10n.saveButton),
        ),
      ],
    );
  }
}

class CreateWarehouseDialog extends StatefulWidget {
  const CreateWarehouseDialog({
    super.key,
    required this.inventoryService,
  });

  final InventoryService inventoryService;

  @override
  State<CreateWarehouseDialog> createState() => _CreateWarehouseDialogState();
}

class _CreateWarehouseDialogState extends State<CreateWarehouseDialog> {
  final TextEditingController _nameController = TextEditingController();
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final created = await widget.inventoryService.createWarehouse(
        name: _nameController.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() {
        _isSaving = false;
        _errorMessage = l10n.localizeInventoryError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return AlertDialog(
      title: Text(l10n.addWarehouseDialogTitle),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_errorMessage != null) ...[
              DialogErrorBanner(message: _errorMessage!),
              const SizedBox(height: 12),
            ],
            TextField(
              key: const Key('create_warehouse_field'),
              controller: _nameController,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(
                labelText: '${l10n.warehouseNameLabel} *',
                hintText: l10n.addWarehouseNameHint,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(null),
          child: Text(l10n.cancelButton),
        ),
        FilledButton(
          key: const Key('create_warehouse_save_button'),
          onPressed: _isSaving ? null : _save,
          child: Text(l10n.saveButton),
        ),
      ],
    );
  }
}
