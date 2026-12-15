import 'package:material_ui/material_ui.dart';

class DialogErrorBanner extends StatelessWidget {
  const DialogErrorBanner({
    super.key,
    required this.message,
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        message,
        style: theme.textTheme.bodySmall?.copyWith(
          color: colorScheme.onErrorContainer,
        ),
      ),
    );
  }
}

class SuggestionChipStrip<T> extends StatelessWidget {
  const SuggestionChipStrip({
    super.key,
    required this.items,
    required this.labelBuilder,
    required this.keyPrefix,
    required this.onSelected,
  });

  final List<T> items;
  final String Function(T item) labelBuilder;
  final String keyPrefix;
  final void Function(T item) onSelected;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final item in items)
            ActionChip(
              key: Key('$keyPrefix${labelBuilder(item)}'),
              label: Text(labelBuilder(item)),
              visualDensity: VisualDensity.compact,
              onPressed: () => onSelected(item),
            ),
        ],
      ),
    );
  }
}
