/// Natural alphanumeric comparator that orders embedded digit runs by numeric
/// value (e.g. `A2 < A10`, `9 < 10 < 100`, `2号黑 < 10号黑`).
abstract final class NaturalSorter {
  static final RegExp _chunkPattern = RegExp(r'(\d+|\D+)');

  /// Compares [a] and [b] in deterministic natural order.
  static int compare(String a, String b) {
    if (a == b) return 0;

    final chunksA = _chunkPattern.allMatches(a).map((m) => m.group(0)!).toList();
    final chunksB = _chunkPattern.allMatches(b).map((m) => m.group(0)!).toList();

    final minLen =
        chunksA.length < chunksB.length ? chunksA.length : chunksB.length;
    for (var i = 0; i < minLen; i++) {
      final partA = chunksA[i];
      final partB = chunksB[i];
      if (partA == partB) continue;

      final isNumA = _isAsciiDigit(partA.codeUnitAt(0));
      final isNumB = _isAsciiDigit(partB.codeUnitAt(0));

      if (isNumA && isNumB) {
        final numCmp = BigInt.parse(partA).compareTo(BigInt.parse(partB));
        if (numCmp != 0) return numCmp;
        // Equal numeric value (e.g. "1" vs "01"): shorter representation first.
        final lenCmp = partA.length.compareTo(partB.length);
        if (lenCmp != 0) return lenCmp;
      }

      return partA.compareTo(partB);
    }

    return chunksA.length.compareTo(chunksB.length);
  }

  static bool _isAsciiDigit(int codeUnit) => codeUnit >= 0x30 && codeUnit <= 0x39;
}
