import 'package:jiumi_inventory/core/theme/app_tokens.dart';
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
    final tokens = AppTokens.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + 2,
      ),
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
              size: 16,
              color: tokens.onDestructiveTint,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.onDestructiveTint,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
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
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs + 2,
        children: [
          for (final item in items)
            ActionChip(
              key: Key('$keyPrefix${labelBuilder(item)}'),
              label: Text(
                labelBuilder(item),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: tokens.primaryLabel,
                ),
              ),
              backgroundColor: tokens.subtleFill,
              side: BorderSide(color: tokens.hairlineBorder),
              shape: const RoundedRectangleBorder(
                borderRadius: AppRadius.chipBorder,
              ),
              visualDensity: VisualDensity.compact,
              onPressed: () => onSelected(item),
            ),
        ],
      ),
    );
  }
}
