import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/domain/inventory/dimension_normalizer.dart';

void main() {
  group('DimensionNormalizer', () {
    test('normalizes item code by trimming, collapsing spaces, converting fullwidth, and uppercasing ASCII', () {
      final result = DimensionNormalizer.normalizeItemCode('　ａｂｃ　　６１１２－a  ');

      expect(result.display, 'ABC 6112-A');
      expect(result.norm, 'ABC 6112-A');
    });

    test('produces identical norm keys for equivalent item codes differing in case, width, and whitespace', () {
      final a = DimensionNormalizer.normalizeItemCode('  k6112 ');
      final b = DimensionNormalizer.normalizeItemCode('Ｋ６１１２');
      final c = DimensionNormalizer.normalizeItemCode('K6112');

      expect(a.norm, b.norm);
      expect(b.norm, c.norm);
      expect(a.display, 'K6112');
      expect(b.display, 'K6112');
    });

    test('normalizes color preserving display case while deduplicating ASCII case and fullwidth', () {
      final a = DimensionNormalizer.normalizeColor('  奶白　色  ');
      expect(a.display, '奶白 色');
      expect(a.norm, '奶白 色');

      final b = DimensionNormalizer.normalizeColor('  Dark   Blue ');
      final c = DimensionNormalizer.normalizeColor('ｄａｒｋ blue');
      expect(b.display, 'Dark Blue');
      expect(c.display, 'dark blue');
      expect(b.norm, 'DARK BLUE');
      expect(c.norm, 'DARK BLUE');
    });

    test('uppercases pure English letter sizes and numbered XL sizes while preserving native tag aliases', () {
      final m = DimensionNormalizer.normalizeSize(' ｍ ');
      expect(m.display, 'M');
      expect(m.norm, 'M');

      final xxl = DimensionNormalizer.normalizeSize('xxl');
      final twoXl = DimensionNormalizer.normalizeSize('２ｘｌ');
      expect(xxl.display, 'XXL');
      expect(xxl.norm, 'XXL');
      expect(twoXl.display, '2XL');
      expect(twoXl.norm, '2XL');
      expect(xxl.norm, isNot(twoXl.norm));

      final freeZh = DimensionNormalizer.normalizeSize(' 均码 ');
      final freeEn = DimensionNormalizer.normalizeSize(' f ');
      expect(freeZh.display, '均码');
      expect(freeZh.norm, '均码');
      expect(freeEn.display, 'F');
      expect(freeEn.norm, 'F');
      expect(freeZh.norm, isNot(freeEn.norm));
    });

    test('uppercases ASCII letters in numeric and mixed sizes while preserving non-letter text', () {
      final numeric = DimensionNormalizer.normalizeSize('　１６５／８８ａ　');
      expect(numeric.display, '165/88A');
      expect(numeric.norm, '165/88A');

      final slashMixed = DimensionNormalizer.normalizeSize('160/84a');
      expect(slashMixed.display, '160/84A');
      expect(slashMixed.norm, '160/84A');

      final zhMixed = DimensionNormalizer.normalizeSize(' m码 ');
      expect(zhMixed.display, 'M码');
      expect(zhMixed.norm, 'M码');

      final numberedZhMixed = DimensionNormalizer.normalizeSize('  2xl加长 ');
      expect(numberedZhMixed.display, '2XL加长');
      expect(numberedZhMixed.norm, '2XL加长');

      final custom = DimensionNormalizer.normalizeSize('  加肥　加大 ');
      expect(custom.display, '加肥 加大');
      expect(custom.norm, '加肥 加大');
    });

    test('normalizes optional notes to null when empty or whitespace-only', () {
      expect(DimensionNormalizer.normalizeNote(null), isNull);
      expect(DimensionNormalizer.normalizeNote('   　\t '), isNull);
      expect(DimensionNormalizer.normalizeNote('  十三行３楼  '), '十三行3楼');
    });

    test('normalizes warehouse names by trimming, collapsing whitespace, and converting fullwidth', () {
      final result = DimensionNormalizer.normalizeWarehouseName('　仓库　　Ａ　');
      expect(result.display, '仓库 A');
      expect(result.norm, '仓库 A');
    });
  });
}
