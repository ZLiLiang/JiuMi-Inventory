import 'package:flutter/services.dart';
import 'package:jiumi_inventory/domain/inventory/dimension_normalizer.dart';

/// Converts ASCII lowercase letters (`a-z`) to uppercase (`A-Z`) in real time
/// while skipping edits during an active IME composition range (e.g. Chinese
/// pinyin input) and preserving cursor selection.
class AsciiUppercaseTextInputFormatter extends TextInputFormatter {
  const AsciiUppercaseTextInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.composing.isValid && !newValue.composing.isCollapsed) {
      return newValue;
    }

    final text = newValue.text;
    var hasLowercaseAscii = false;
    for (var i = 0; i < text.length; i++) {
      final unit = text.codeUnitAt(i);
      if (unit >= 0x61 && unit <= 0x7A) {
        hasLowercaseAscii = true;
        break;
      }
    }
    if (!hasLowercaseAscii) {
      return newValue;
    }

    return newValue.copyWith(text: DimensionNormalizer.toAsciiUpperCase(text));
  }
}
