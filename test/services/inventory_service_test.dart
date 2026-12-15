import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_exceptions.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';

import '../support/fake_clock.dart';
import '../support/test_database.dart';

void main() {
  group('InventoryService', () {
    late FakeClock clock;
    late AppDatabase db;
    late InventoryService service;

    setUp(() {
      clock = FakeClock(DateTime.utc(2026, 12, 15, 12, 0, 0));
      db = createInMemoryTestDatabase(clock: clock);
      service = InventoryService(
        db: db,
        deviceId: kTestDeviceId,
        clock: clock,
      );
    });

    tearDown(() async {
      await db.close();
    });

    group('registerStock & two-warehouse isolation', () {
      test('creates a new Style and SKU with normalized display values and records initial quantity', () async {
        final result = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: ' ｋ６１１２ ',
          color: ' 奶白色 ',
          size: ' ｍ ',
          quantity: 12,
          note: ' 十三行３楼 ',
        );

        expect(result.wasStyleCreated, isTrue);
        expect(result.wasStyleRestored, isFalse);
        expect(result.wasSkuCreated, isTrue);
        expect(result.wasSkuMerged, isFalse);
        expect(result.wasSkuRestored, isFalse);
        expect(result.itemCode, 'K6112');
        expect(result.color, '奶白色');
        expect(result.size, 'M');
        expect(result.note, '十三行3楼');
        expect(result.onHandQuantity, 12);
        expect(result.delta, 12);

        final detail = await service.getStyleDetail(result.styleId);
        expect(detail, isNotNull);
        expect(detail!.style.itemCode, 'K6112');
        expect(detail.style.note, '十三行3楼');
        expect(detail.skus, hasLength(1));
        expect(detail.skus.first.sku.color, '奶白色');
        expect(detail.skus.first.sku.size, 'M');
        expect(detail.skus.first.onHandQuantity, 12);
      });

      test('allows registering quantity 0 without writing a zero-delta movement', () async {
        final result = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'L',
          quantity: 0,
        );

        expect(result.onHandQuantity, 0);
        expect(result.delta, 0);

        final detail = await service.getStyleDetail(result.styleId);
        expect(detail, isNotNull);
        expect(detail!.skus, hasLength(1));
        expect(detail.skus.first.onHandQuantity, 0);
      });

      test('auto-merges new SKUs under an existing Style in the same Warehouse and preserves or updates note', () async {
        final first = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'L',
          quantity: 5,
          note: '老档口',
        );

        clock.advance(const Duration(seconds: 5));

        // Omit note -> preserves existing note; matches item code via normalization.
        final second = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '　６１１２ ',
          color: '黑色',
          size: 's',
          quantity: 8,
        );

        expect(second.styleId, first.styleId);
        expect(second.wasStyleCreated, isFalse);
        expect(second.wasSkuCreated, isTrue);
        expect(second.note, '老档口');

        clock.advance(const Duration(seconds: 5));

        // Provide new note -> updates style note.
        final third = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '白色',
          size: 'm',
          quantity: 3,
          note: '新档口',
        );

        expect(third.styleId, first.styleId);
        expect(third.note, '新档口');

        final detail = await service.getStyleDetail(first.styleId);
        expect(detail, isNotNull);
        expect(detail!.style.note, '新档口');
        expect(detail.skus, hasLength(3));
        // SKUs are sorted by color then natural size order (S before L).
        final blackSizes = detail.skus
            .where((s) => s.sku.color == '黑色')
            .map((s) => s.sku.size)
            .toList();
        expect(blackSizes, ['S', 'L']);
      });

      test('accumulates quantity when registering an existing Color + Size under the same Style', () async {
        final first = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: 'Dark Blue',
          size: 'xl',
          quantity: 4,
        );

        clock.advance(const Duration(seconds: 10));

        final merged = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '　ｄａｒｋ  blue ',
          size: 'XL',
          quantity: 6,
        );

        expect(merged.styleId, first.styleId);
        expect(merged.skuId, first.skuId);
        expect(merged.wasSkuCreated, isFalse);
        expect(merged.wasSkuMerged, isTrue);
        expect(merged.wasSkuRestored, isFalse);
        expect(merged.delta, 6);
        expect(merged.onHandQuantity, 10);

        final detail = await service.getStyleDetail(first.styleId);
        expect(detail!.skus, hasLength(1));
        expect(detail.skus.first.onHandQuantity, 10);
      });

      test('keeps Warehouse A and Warehouse B completely isolated for identical item codes', () async {
        final inA = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 10,
          note: 'A仓档口',
        );

        final inB = await service.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 2,
          note: 'B仓档口',
        );

        expect(inA.styleId, isNot(inB.styleId));
        expect(inA.skuId, isNot(inB.skuId));

        final stylesA = await service.listActiveStyles(WarehouseIds.warehouseA);
        final stylesB = await service.listActiveStyles(WarehouseIds.warehouseB);

        expect(stylesA, hasLength(1));
        expect(stylesA.first.style.note, 'A仓档口');
        expect(stylesA.first.skus.single.onHandQuantity, 10);

        expect(stylesB, hasLength(1));
        expect(stylesB.first.style.note, 'B仓档口');
        expect(stylesB.first.skus.single.onHandQuantity, 2);
      });

      test('rejects blank fields, negative quantity, and unknown warehouse with Chinese errors', () async {
        await expectLater(
          service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '   ',
            color: '黑色',
            size: 'M',
            quantity: 1,
          ),
          throwsA(isA<InventoryValidationException>()),
        );

        await expectLater(
          service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6112',
            color: '  ',
            size: 'M',
            quantity: 1,
          ),
          throwsA(isA<InventoryValidationException>()),
        );

        await expectLater(
          service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6112',
            color: '黑色',
            size: '',
            quantity: 1,
          ),
          throwsA(isA<InventoryValidationException>()),
        );

        await expectLater(
          service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6112',
            color: '黑色',
            size: 'M',
            quantity: -1,
          ),
          throwsA(isA<InventoryValidationException>()),
        );

        await expectLater(
          service.registerStock(
            warehouseId: '01900000-0000-7000-8000-999999999999',
            itemCode: '6112',
            color: '黑色',
            size: 'M',
            quantity: 1,
          ),
          throwsA(isA<InventoryNotFoundException>()),
        );
      });
    });

    group('history suggestions', () {
      test('returns recently used item codes, colors, and sizes scoped strictly to the current warehouse', () async {
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A100',
          color: '黑色',
          size: 'S',
          quantity: 2,
          note: '一楼档口',
        );
        clock.advance(const Duration(seconds: 10));

        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A200',
          color: '白色',
          size: 'M',
          quantity: 5,
          note: '二楼档口',
        );
        clock.advance(const Duration(seconds: 10));

        // Warehouse B entries must never leak into Warehouse A suggestions.
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: 'B999',
          color: '酒红色',
          size: '均码',
          quantity: 7,
        );
        clock.advance(const Duration(seconds: 10));

        // Re-touch A100 so it becomes the most recently used in Warehouse A.
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A100',
          color: '黑色',
          size: 'L',
          quantity: 3,
        );

        final itemSuggestions = await service.suggestItemCodes(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(itemSuggestions.map((s) => s.itemCode).toList(), ['A100', 'A200']);
        expect(itemSuggestions.first.note, '一楼档口');

        final filteredItems = await service.suggestItemCodes(
          warehouseId: WarehouseIds.warehouseA,
          query: '20',
        );
        expect(filteredItems.map((s) => s.itemCode).toList(), ['A200']);

        final found = await service.findStyleByItemCode(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: ' ａ１００ ',
        );
        expect(found, isNotNull);
        expect(found!.note, '一楼档口');

        final colors = await service.suggestColors(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(colors, ['黑色', '白色']);

        final sizes = await service.suggestSizes(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(sizes, ['L', 'M', 'S']);
      });
    });

    group('editing & conflict interception', () {
      test('updates style item code and note, and blocks duplicate item code in the same warehouse', () async {
        final s1 = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 5,
          note: '原备注',
        );
        final s2 = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6113',
          color: '黑色',
          size: 'M',
          quantity: 2,
        );
        // Same item code in Warehouse B must NOT block renaming in Warehouse A.
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: '7001',
          color: '白色',
          size: 'L',
          quantity: 1,
        );

        // Renaming s1 to s2's item code (even in fullwidth) must fail with Chinese conflict error.
        await expectLater(
          service.updateStyle(styleId: s1.styleId, itemCode: '　６１１３ '),
          throwsA(
            isA<InventoryConflictException>().having(
              (e) => e.message,
              'message',
              contains('6113'),
            ),
          ),
        );

        // Renaming s1 to 7001 (only exists in Warehouse B) and updating note succeeds.
        final updated = await service.updateStyle(
          styleId: s1.styleId,
          itemCode: ' ７００１ ',
          note: '已更正备注',
        );
        expect(updated.itemCode, '7001');
        expect(updated.itemCodeNorm, '7001');
        expect(updated.note, '已更正备注');

        // Clearing note with empty string sets note to null.
        final cleared = await service.updateStyle(
          styleId: s1.styleId,
          note: '   ',
        );
        expect(cleared.note, isNull);
        expect(s2.itemCode, '6113');
      });

      test('updates SKU color and size, and blocks duplicate (color, size) within the same style', () async {
        final sku1 = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 4,
        );
        final sku2 = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'L',
          quantity: 6,
        );

        // Renaming sku2's size to 'm' collides with sku1.
        await expectLater(
          service.updateSku(skuId: sku2.skuId, size: ' m '),
          throwsA(
            isA<InventoryConflictException>().having(
              (e) => e.message,
              'message',
              contains('已存在'),
            ),
          ),
        );

        // Renaming sku2 to a free (color, size) succeeds and preserves quantity.
        final updated = await service.updateSku(
          skuId: sku2.skuId,
          color: '深蓝色',
          size: '２ｘｌ',
        );
        expect(updated.color, '深蓝色');
        expect(updated.size, '2XL');

        final detail = await service.getStyleDetail(sku1.styleId);
        expect(
          detail!.skus.firstWhere((s) => s.sku.id == sku2.skuId).onHandQuantity,
          6,
        );
      });
    });

    group('soft delete & restore', () {
      test('soft-deleting a SKU hides it from active views and re-registering restores it with the new quantity', () async {
        final created = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 8,
        );

        clock.advance(const Duration(seconds: 5));
        await service.softDeleteSku(created.skuId);

        final detailAfterDelete = await service.getStyleDetail(created.styleId);
        expect(detailAfterDelete, isNotNull);
        expect(detailAfterDelete!.skus, isEmpty);
        expect(detailAfterDelete.totalQuantity, 0);

        clock.advance(const Duration(seconds: 5));
        final restored = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'm',
          quantity: 3,
        );

        expect(restored.skuId, created.skuId);
        expect(restored.wasSkuRestored, isTrue);
        expect(restored.wasSkuMerged, isFalse);
        expect(restored.onHandQuantity, 3);
        expect(restored.delta, -5);

        final detailAfterRestore = await service.getStyleDetail(created.styleId);
        expect(detailAfterRestore!.skus, hasLength(1));
        expect(detailAfterRestore.skus.single.onHandQuantity, 3);
      });

      test('soft-deleting a Style hides the Style and its SKUs; re-registering restores only the newly registered SKU', () async {
        final s1 = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 5,
          note: '旧档口',
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '白色',
          size: 'L',
          quantity: 7,
        );

        clock.advance(const Duration(seconds: 5));
        await service.softDeleteStyle(s1.styleId);

        expect(await service.getStyleDetail(s1.styleId), isNull);
        expect(
          await service.listActiveStyles(WarehouseIds.warehouseA),
          isEmpty,
        );
        expect(
          await service.suggestItemCodes(warehouseId: WarehouseIds.warehouseA),
          isEmpty,
        );

        clock.advance(const Duration(seconds: 5));
        final restored = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 2,
          note: '新档口',
        );

        expect(restored.styleId, s1.styleId);
        expect(restored.wasStyleRestored, isTrue);
        expect(restored.wasSkuRestored, isTrue);
        expect(restored.onHandQuantity, 2);
        expect(restored.note, '新档口');

        final detail = await service.getStyleDetail(s1.styleId);
        expect(detail, isNotNull);
        expect(detail!.skus, hasLength(1));
        expect(detail.skus.single.sku.color, '黑色');
        expect(detail.skus.single.onHandQuantity, 2);
      });
    });

    group('warehouse rename & default switching', () {
      test('renames a warehouse, blocks duplicate names, and switches default warehouse cleanly', () async {
        final initialDefault = await service.getDefaultWarehouse();
        expect(initialDefault.id, WarehouseIds.warehouseA);

        final renamedA = await service.renameWarehouse(
          warehouseId: WarehouseIds.warehouseA,
          name: '  合伙模式一  ',
        );
        expect(renamedA.name, '合伙模式一');

        // Duplicate name collision must be blocked.
        await expectLater(
          service.renameWarehouse(
            warehouseId: WarehouseIds.warehouseB,
            name: '合伙模式一',
          ),
          throwsA(isA<InventoryConflictException>()),
        );

        // Switching default to Warehouse B must succeed under the partial unique index.
        final newDefault = await service.setDefaultWarehouse(
          WarehouseIds.warehouseB,
        );
        expect(newDefault.id, WarehouseIds.warehouseB);
        expect(newDefault.isDefault, 1);

        final currentDefault = await service.getDefaultWarehouse();
        expect(currentDefault.id, WarehouseIds.warehouseB);

        final all = await service.listWarehouses();
        expect(all.where((w) => w.isDefault == 1), hasLength(1));
      });
    });
  });
}
