import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/domain/inventory/size_sorter.dart';

void main() {
  group('SizeSorter', () {
    test('sorts apparel letter sizes in natural order while preserving aliases', () {
      final sizes = ['3XL', 'M', 'XXS', '2XL', 'XL', 'S', 'XS', 'L', 'XXL', '4XL'];
      sizes.sort(SizeSorter.compare);

      expect(
        sizes,
        ['XXS', 'XS', 'S', 'M', 'L', 'XL', 'XXL', '2XL', '3XL', '4XL'],
      );
    });

    test('sorts numeric sizes numerically rather than lexicographically', () {
      final sizes = ['100', '28', '165/88A', '26', '160/84A', '27', '165/84A', '90码', '100码'];
      sizes.sort(SizeSorter.compare);

      expect(
        sizes,
        ['26', '27', '28', '90码', '100', '100码', '160/84A', '165/84A', '165/88A'],
      );
    });

    test('places one-size aliases at a fixed position before custom sizes', () {
      final sizes = ['加肥', '均码', 'L', '28', 'F', '特大', 'S', 'FREE'];
      sizes.sort(SizeSorter.compare);

      expect(
        sizes,
        ['S', 'L', '28', '均码', 'F', 'FREE', '加肥', '特大'],
      );
    });

    test('handles unnormalized fullwidth and lowercase inputs consistently', () {
      final sizes = [' ｌ ', 'ｓ', 'ｍ', '２ｘｌ'];
      sizes.sort(SizeSorter.compare);

      expect(sizes, ['ｓ', 'ｍ', ' ｌ ', '２ｘｌ']);
    });

    test('sorts custom sizes and numeric suffixes with embedded numbers naturally', () {
      final customSizes = ['A10', 'A2', 'A1', '特大10号', '特大2号', '特大1号'];
      customSizes.sort(SizeSorter.compare);
      expect(customSizes, ['A1', 'A2', 'A10', '特大1号', '特大2号', '特大10号']);

      final suffixedNumeric = ['165/84A10', '165/84A2', '90码10', '90码2'];
      suffixedNumeric.sort(SizeSorter.compare);
      expect(suffixedNumeric, ['90码2', '90码10', '165/84A2', '165/84A10']);
    });

    test('satisfies antisymmetry across mixed size categories', () {
      final samples = [
        'XXS',
        'S',
        'M',
        'XXL',
        '2XL',
        '26',
        '100',
        '165/84A2',
        '165/84A10',
        '均码',
        'F',
        'A2',
        'A10',
        '特大2号',
        '特大10号',
        '加肥',
        '特大',
      ];
      for (final a in samples) {
        expect(SizeSorter.compare(a, a), 0);
        for (final b in samples) {
          final ab = SizeSorter.compare(a, b);
          final ba = SizeSorter.compare(b, a);
          expect(ab.sign, -ba.sign, reason: 'antisymmetry failed for ($a, $b)');
        }
      }
    });
  });
}
