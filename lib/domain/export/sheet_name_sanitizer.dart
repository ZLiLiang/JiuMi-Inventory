/// Sanitizes and deduplicates Excel worksheet tab names according to Excel's
/// workbook constraints (no `: \ / ? * [ ]`, max 31 characters, non-empty,
/// case-insensitively unique, no leading/trailing single quotes).
abstract final class SheetNameSanitizer {
  static const int maxLength = 31;
  static const String fallbackBaseName = '仓库';

  static final RegExp _forbiddenChars = RegExp(r'[:\\/?*\[\]]');
  static final RegExp _edgeApostrophes = RegExp(r"^'+|'+$");

  /// Sanitizes a single raw warehouse name without cross-sheet deduplication.
  static String sanitizeSingle(String rawName) {
    var cleaned = rawName.replaceAll(_forbiddenChars, '').trim();
    cleaned = cleaned.replaceAll(_edgeApostrophes, '').trim();
    if (cleaned.isEmpty) {
      return fallbackBaseName;
    }
    if (cleaned.length > maxLength) {
      cleaned = cleaned.substring(0, maxLength).trimRight();
      cleaned = cleaned.replaceAll(_edgeApostrophes, '').trim();
      if (cleaned.isEmpty) {
        return fallbackBaseName;
      }
    }
    return cleaned;
  }

  /// Sanitizes a list of raw sheet names and disambiguates collisions using
  /// `_2`, `_3`, ... suffixes while preserving the 31-character limit.
  static List<String> sanitizeAll(List<String> rawNames) {
    final usedLower = <String>{};
    final result = <String>[];

    for (final raw in rawNames) {
      final base = sanitizeSingle(raw);
      var candidate = base;
      var suffixIndex = 2;

      while (usedLower.contains(candidate.toLowerCase())) {
        final suffix = '_$suffixIndex';
        final maxBaseLen = maxLength - suffix.length;
        final truncatedBase = base.length > maxBaseLen
            ? base.substring(0, maxBaseLen).trimRight()
            : base;
        final safeBase = truncatedBase.isEmpty ? fallbackBaseName : truncatedBase;
        candidate = '$safeBase$suffix';
        suffixIndex++;
      }

      usedLower.add(candidate.toLowerCase());
      result.add(candidate);
    }

    return result;
  }
}
