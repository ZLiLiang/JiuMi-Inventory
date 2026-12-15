import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/domain/export/sheet_name_sanitizer.dart';

void main() {
  group('SheetNameSanitizer', () {
    test('strips forbidden Excel characters and trims whitespace', () {
      final result = SheetNameSanitizer.sanitizeAll([
        r' 合伙A:主仓\1/2?*[测试] ',
      ]);
      expect(result, ['合伙A主仓12测试']);
    });

    test('truncates names longer than 31 characters', () {
      final longName = 'A' * 40;
      final result = SheetNameSanitizer.sanitizeAll([longName]);
      expect(result.single.length, 31);
      expect(result.single, 'A' * 31);
    });

    test('falls back to default name when sanitized name is empty', () {
      final result = SheetNameSanitizer.sanitizeAll(['  :/\\?*[]  ']);
      expect(result, ['仓库']);
    });

    test('disambiguates duplicate names case-insensitively within 31 chars', () {
      final longBase = '超长仓库名称测试超长仓库名称测试超长仓库名称测试超长仓库名称测试Extra';
      final result = SheetNameSanitizer.sanitizeAll([
        '仓库A',
        '仓库a',
        longBase,
        longBase,
        '???',
        '***',
      ]);

      expect(result[0], '仓库A');
      expect(result[1], '仓库a_2');
      expect(result[2].length, 31);
      expect(result[3].length, lessThanOrEqualTo(31));
      expect(result[3].endsWith('_2'), isTrue);
      expect(result[2], isNot(result[3]));
      expect(result[4], '仓库');
      expect(result[5], '仓库_2');
    });

    test('strips leading and trailing single quotes disallowed by Excel', () {
      final result = SheetNameSanitizer.sanitizeAll(["'合伙仓'"]);
      expect(result, ['合伙仓']);
    });
  });
}
