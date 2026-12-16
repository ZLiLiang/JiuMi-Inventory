import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/domain/inventory/natural_sorter.dart';

void main() {
  group('NaturalSorter', () {
    test('orders numeric runs by numeric value rather than lexicographically', () {
      final codes = ['A10', 'A2', 'A1', 'A20', 'A3'];
      codes.sort(NaturalSorter.compare);
      expect(codes, ['A1', 'A2', 'A3', 'A10', 'A20']);
    });

    test('handles pure numeric item codes and arbitrarily long numbers without overflow', () {
      final codes = ['100', '9', '10', '202612150000000000002', '202612150000000000001'];
      codes.sort(NaturalSorter.compare);
      expect(codes, [
        '9',
        '10',
        '100',
        '202612150000000000001',
        '202612150000000000002',
      ]);
    });

    test('breaks equal-value numeric ties deterministically and handles mixed Chinese text', () {
      final items = ['10号黑', '2号黑', '1号黑', '01号黑', '黑色'];
      items.sort(NaturalSorter.compare);
      expect(items, ['1号黑', '01号黑', '2号黑', '10号黑', '黑色']);
    });
  });
}
