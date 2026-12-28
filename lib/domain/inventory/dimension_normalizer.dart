/// Normalized display text paired with its deduplication key (`norm`).
class NormalizedText {
  const NormalizedText({
    required this.display,
    required this.norm,
  });

  final String display;
  final String norm;

  bool get isEmpty => norm.isEmpty;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is NormalizedText &&
            other.display == display &&
            other.norm == norm);
  }

  @override
  int get hashCode => Object.hash(display, norm);

  @override
  String toString() => 'NormalizedText(display: $display, norm: $norm)';
}

/// Normalizes Item Codes, Colors, Sizes, Warehouse names, and optional Style
/// notes for consistent display and case-/width-/whitespace-insensitive matching.
abstract final class DimensionNormalizer {
  static final RegExp _whitespaceRun = RegExp(r'\s+');

  /// Normalizes an Item Code: converts fullwidth characters to halfwidth,
  /// trims and collapses whitespace, and uppercases ASCII letters for both
  /// display and deduplication.
  static NormalizedText normalizeItemCode(String raw) {
    final base = _normalizeBase(raw);
    final upper = toAsciiUpperCase(base);
    return NormalizedText(display: upper, norm: upper);
  }

  /// Normalizes a Color: converts fullwidth characters to halfwidth, trims and
  /// collapses whitespace, preserves display casing, and uppercases ASCII
  /// letters in [NormalizedText.norm] for deduplication.
  static NormalizedText normalizeColor(String raw) {
    final base = _normalizeBase(raw);
    return NormalizedText(
      display: base,
      norm: toAsciiUpperCase(base),
    );
  }

  /// Normalizes a Size: converts fullwidth characters to halfwidth, trims and
  /// collapses whitespace, and uppercases ASCII letters across pure letter,
  /// numbered letter, and mixed formats (e.g. `m` → `M`, `2xl` → `2XL`,
  /// `160/84a` → `160/84A`, `m码` → `M码`), while preserving non-ASCII text and
  /// native tag aliases (`XXL` vs `2XL`, `均码` vs `F`) without rewriting them
  /// into each other.
  static NormalizedText normalizeSize(String raw) {
    final base = _normalizeBase(raw);
    final upper = toAsciiUpperCase(base);
    return NormalizedText(display: upper, norm: upper);
  }

  /// Normalizes a Warehouse display name.
  static NormalizedText normalizeWarehouseName(String raw) {
    final base = _normalizeBase(raw);
    return NormalizedText(
      display: base,
      norm: toAsciiUpperCase(base),
    );
  }

  /// Normalizes an optional Style note; returns `null` when empty/blank.
  static String? normalizeNote(String? raw) {
    if (raw == null) return null;
    final base = _normalizeBase(raw);
    return base.isEmpty ? null : base;
  }

  /// Normalizes a search or filter token for case-/width-/whitespace-insensitive
  /// comparisons.
  static String normalizeQueryToken(String raw) {
    return toAsciiUpperCase(_normalizeBase(raw));
  }

  /// Uppercases ASCII lowercase letters (`a-z` → `A-Z`) while leaving all
  /// non-ASCII characters untouched.
  static String toAsciiUpperCase(String input) {
    final buffer = StringBuffer();
    for (final codeUnit in input.codeUnits) {
      if (codeUnit >= 0x61 && codeUnit <= 0x7A) {
        buffer.writeCharCode(codeUnit - 32);
      } else {
        buffer.writeCharCode(codeUnit);
      }
    }
    return buffer.toString();
  }

  static String _normalizeBase(String raw) {
    final halfwidth = _toHalfwidth(raw);
    return halfwidth.trim().replaceAll(_whitespaceRun, ' ');
  }

  static String _toHalfwidth(String input) {
    final buffer = StringBuffer();
    for (final codeUnit in input.codeUnits) {
      if (codeUnit == 0x3000) {
        // Ideographic fullwidth space -> ASCII space.
        buffer.writeCharCode(0x20);
      } else if (codeUnit >= 0xFF01 && codeUnit <= 0xFF5E) {
        // Fullwidth ASCII variants -> standard halfwidth ASCII.
        buffer.writeCharCode(codeUnit - 0xFEE0);
      } else {
        buffer.writeCharCode(codeUnit);
      }
    }
    return buffer.toString();
  }
}
