import 'package:jiumi_inventory/domain/inventory/dimension_normalizer.dart';
import 'package:jiumi_inventory/domain/inventory/natural_sorter.dart';

/// Sorts apparel Sizes in natural order:
/// 1. Standard apparel letter sizes (`XXS`/`2XS`, `XS`, `S`, `M`, `L`, `XL`,
///    `XXL`/`2XL`, `XXXL`/`3XL`, `4XL`, ...)
/// 2. Numeric sizes (`26`, `27`, `28`, `90码`, `100`, `165/84A`, `165/88A`, ...)
/// 3. One-size / Free-size aliases (`均码`, `通码`, `F`, `FREE`, `OS`, `ONE SIZE`)
/// 4. Custom sizes at the end in deterministic order.
abstract final class SizeSorter {
  static final RegExp _multiXSmall = RegExp(r'^(X+)S$');
  static final RegExp _numberedXSmall = RegExp(r'^(\d+)XS$');
  static final RegExp _multiXLarge = RegExp(r'^(X+)L$');
  static final RegExp _numberedXLarge = RegExp(r'^(\d+)XL$');
  static final RegExp _numericSize = RegExp(
    r'^(\d+(?:\.\d+)?)(?:/(\d+(?:\.\d+)?))?(.*)$',
  );

  static const Map<String, int> _oneSizeRanks = {
    '均码': 0,
    '通码': 1,
    'F': 2,
    'FREE': 3,
    'OS': 4,
    'ONE SIZE': 5,
  };

  /// Compares two raw or normalized size strings in natural apparel order.
  static int compare(String a, String b) {
    final keyA = _SizeSortKey.parse(a);
    final keyB = _SizeSortKey.parse(b);
    return keyA.compareTo(keyB);
  }
}

enum _SizeBucket {
  apparelLetter,
  numeric,
  oneSize,
  custom,
}

class _SizeSortKey implements Comparable<_SizeSortKey> {
  const _SizeSortKey({
    required this.bucket,
    required this.primary,
    required this.secondary,
    required this.suffix,
    required this.norm,
  });

  final _SizeBucket bucket;
  final double primary;
  final double secondary;
  final String suffix;
  final String norm;

  factory _SizeSortKey.parse(String raw) {
    final norm = DimensionNormalizer.normalizeSize(raw).norm;

    // One-size / Free-size aliases (check before letter sizes so 'F' is placed
    // in the fixed one-size position).
    final oneSizeRank = SizeSorter._oneSizeRanks[norm];
    if (oneSizeRank != null) {
      return _SizeSortKey(
        bucket: _SizeBucket.oneSize,
        primary: oneSizeRank.toDouble(),
        secondary: 0,
        suffix: '',
        norm: norm,
      );
    }

    // Standard apparel letter sizes.
    final letterKey = _parseLetterSize(norm);
    if (letterKey != null) {
      return letterKey;
    }

    // Numeric sizes (e.g. 26, 28, 90码, 100, 165/84A, 165/88A).
    final numericMatch = SizeSorter._numericSize.firstMatch(norm);
    if (numericMatch != null) {
      final first = double.parse(numericMatch.group(1)!);
      final secondStr = numericMatch.group(2);
      final second = secondStr != null ? double.parse(secondStr) : -1.0;
      final rest = numericMatch.group(3) ?? '';
      return _SizeSortKey(
        bucket: _SizeBucket.numeric,
        primary: first,
        secondary: second,
        suffix: rest,
        norm: norm,
      );
    }

    // Custom sizes at the end.
    return _SizeSortKey(
      bucket: _SizeBucket.custom,
      primary: 0,
      secondary: 0,
      suffix: norm,
      norm: norm,
    );
  }

  static _SizeSortKey? _parseLetterSize(String norm) {
    switch (norm) {
      case 'S':
        return _SizeSortKey(
          bucket: _SizeBucket.apparelLetter,
          primary: 100,
          secondary: 0,
          suffix: '',
          norm: norm,
        );
      case 'M':
        return _SizeSortKey(
          bucket: _SizeBucket.apparelLetter,
          primary: 101,
          secondary: 0,
          suffix: '',
          norm: norm,
        );
      case 'L':
        return _SizeSortKey(
          bucket: _SizeBucket.apparelLetter,
          primary: 102,
          secondary: 0,
          suffix: '',
          norm: norm,
        );
    }

    final multiXs = SizeSorter._multiXSmall.firstMatch(norm);
    if (multiXs != null) {
      final count = multiXs.group(1)!.length;
      return _SizeSortKey(
        bucket: _SizeBucket.apparelLetter,
        primary: (100 - count).toDouble(),
        secondary: 0, // Pure-letter form (XXS) before numbered form (2XS).
        suffix: '',
        norm: norm,
      );
    }

    final numberedXs = SizeSorter._numberedXSmall.firstMatch(norm);
    if (numberedXs != null) {
      final count = int.parse(numberedXs.group(1)!);
      if (count >= 1) {
        return _SizeSortKey(
          bucket: _SizeBucket.apparelLetter,
          primary: (100 - count).toDouble(),
          secondary: 1,
          suffix: '',
          norm: norm,
        );
      }
    }

    final multiXl = SizeSorter._multiXLarge.firstMatch(norm);
    if (multiXl != null) {
      final count = multiXl.group(1)!.length;
      return _SizeSortKey(
        bucket: _SizeBucket.apparelLetter,
        primary: (102 + count).toDouble(),
        secondary: 0, // Pure-letter form (XXL) before numbered form (2XL).
        suffix: '',
        norm: norm,
      );
    }

    final numberedXl = SizeSorter._numberedXLarge.firstMatch(norm);
    if (numberedXl != null) {
      final count = int.parse(numberedXl.group(1)!);
      if (count >= 1) {
        return _SizeSortKey(
          bucket: _SizeBucket.apparelLetter,
          primary: (102 + count).toDouble(),
          secondary: 1,
          suffix: '',
          norm: norm,
        );
      }
    }

    return null;
  }

  @override
  int compareTo(_SizeSortKey other) {
    final bucketCmp = bucket.index.compareTo(other.bucket.index);
    if (bucketCmp != 0) return bucketCmp;

    final primaryCmp = primary.compareTo(other.primary);
    if (primaryCmp != 0) return primaryCmp;

    final secondaryCmp = secondary.compareTo(other.secondary);
    if (secondaryCmp != 0) return secondaryCmp;

    final suffixCmp = NaturalSorter.compare(suffix, other.suffix);
    if (suffixCmp != 0) return suffixCmp;

    return NaturalSorter.compare(norm, other.norm);
  }
}
