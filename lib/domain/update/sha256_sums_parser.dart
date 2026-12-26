/// Parses a `SHA256SUMS-*.txt` payload into a map of `fileName -> lowercaseSha256`.
///
/// Accepts standard `<64-hex>  <filename>`, binary-mode `<64-hex> *<filename>`,
/// and single-space `<64-hex> <filename>` lines. Blank lines, `#` comments,
/// and malformed entries are ignored.
Map<String, String> parseSha256Sums(String content) {
  final result = <String, String>{};
  final linePattern = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$');

  for (final rawLine in content.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) {
      continue;
    }
    final match = linePattern.firstMatch(line);
    if (match == null) {
      continue;
    }
    final hash = match.group(1)!.toLowerCase();
    final fileName = match.group(2)!.trim();
    if (fileName.isNotEmpty) {
      result[fileName] = hash;
    }
  }

  return result;
}
