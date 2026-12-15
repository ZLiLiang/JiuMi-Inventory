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
  static final RegExp _pureAsciiLetters = RegExp(r'^[A-Za-z]+$');
  static final RegExp _numberedLetterSize = RegExp(r'^\d+[Xx]+[LlSs]$');

  /// Normalizes an Item Code: converts fullwidth characters to halfwidth,
  /// trims and collapses whitespace, and uppercases ASCII letters for both
  /// display and deduplication.
  static NormalizedText normalizeItemCode(String raw) {
    final base = _normalizeBase(raw);
    final upper = _toAsciiUpperCase(base);
    return NormalizedText(display: upper, norm: upper);
  }

  /// Normalizes a Color: converts fullwidth characters to halfwidth, trims and
  /// collapses whitespace, preserves display casing, and uppercases ASCII
  /// letters in [NormalizedText.norm] for deduplication.
  static NormalizedText normalizeColor(String raw) {
    final base = _normalizeBase(raw);
    return NormalizedText(
      display: base,
      norm: _toAsciiUpperCase(base),
    );
  }

  /// Normalizes a Size: converts fullwidth characters to halfwidth, trims and
  /// collapses whitespace, uppercases pure English letter sizes (e.g. `m` → `M`,
  /// `xxl` → `XXL`, `f` → `F`) and numbered letter sizes (e.g. `2xl` → `2XL`),
  /// while preserving native tag aliases (`XXL` vs `2XL`, `均码` vs `F`) without
  /// rewriting them into each other.
  static NormalizedText normalizeSize(String raw) {
    final base = _normalizeBase(raw);
    final upper = _toAsciiUpperCase(base);
    final display =
        (_pureAsciiLetters.hasMatch(base) || _numberedLetterSize.hasMatch(base))
            ? upper
            : base;
    return NormalizedText(display: display, norm: upper);
  }

  /// Normalizes a Warehouse display name.
  static NormalizedText normalizeWarehouseName(String raw) {
    final base = _normalizeBase(raw);
    return NormalizedText(
      display: base,
      norm: _toAsciiUpperCase(base),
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
    return _toAsciiUpperCase(_normalizeBase(raw));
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

  static String _toAsciiUpperCase(String input) {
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
}
