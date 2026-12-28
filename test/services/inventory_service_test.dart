import 'package:drift/drift.dart' show OrderingTerm, Value;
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

      test('merging an existing active SKU with quantity 0 writes no zero-delta movement', () async {
        final first = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 5,
        );

        clock.advance(const Duration(seconds: 5));
        final zeroMerge = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'm',
          quantity: 0,
        );

        expect(zeroMerge.skuId, first.skuId);
        expect(zeroMerge.wasSkuMerged, isTrue);
        expect(zeroMerge.delta, 0);
        expect(zeroMerge.onHandQuantity, 5);

        final movements = await (db.select(db.stockMovements)
              ..where((t) => t.skuId.equals(first.skuId)))
            .get();
        expect(movements.map((m) => m.delta).toList(), [5]);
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

      test('rejects blank fields, negative quantity, and unknown warehouse with typed error codes', () async {
        await expectLater(
          service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '   ',
            color: '黑色',
            size: 'M',
            quantity: 1,
          ),
          throwsA(
            isA<InventoryValidationException>().having(
              (e) => e.code,
              'code',
              InventoryErrorCode.itemCodeRequired,
            ),
          ),
        );

        await expectLater(
          service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6112',
            color: '  ',
            size: 'M',
            quantity: 1,
          ),
          throwsA(
            isA<InventoryValidationException>().having(
              (e) => e.code,
              'code',
              InventoryErrorCode.colorRequired,
            ),
          ),
        );

        await expectLater(
          service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6112',
            color: '黑色',
            size: '',
            quantity: 1,
          ),
          throwsA(
            isA<InventoryValidationException>().having(
              (e) => e.code,
              'code',
              InventoryErrorCode.sizeRequired,
            ),
          ),
        );

        await expectLater(
          service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6112',
            color: '黑色',
            size: 'M',
            quantity: -1,
          ),
          throwsA(
            isA<InventoryValidationException>().having(
              (e) => e.code,
              'code',
              InventoryErrorCode.negativeQuantity,
            ),
          ),
        );

        await expectLater(
          service.registerStock(
            warehouseId: '01900000-0000-7000-8000-999999999999',
            itemCode: '6112',
            color: '黑色',
            size: 'M',
            quantity: 1,
          ),
          throwsA(
            isA<InventoryNotFoundException>().having(
              (e) => e.code,
              'code',
              InventoryErrorCode.warehouseNotFound,
            ),
          ),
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

        // Renaming s1 to s2's item code (even in fullwidth) must fail with typed conflict error.
        await expectLater(
          service.updateStyle(styleId: s1.styleId, itemCode: '　６１１３ '),
          throwsA(
            isA<InventoryConflictException>()
                .having(
                  (e) => e.code,
                  'code',
                  InventoryErrorCode.styleAlreadyExists,
                )
                .having((e) => e.itemCode, 'itemCode', '6113'),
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
            isA<InventoryConflictException>()
                .having(
                  (e) => e.code,
                  'code',
                  InventoryErrorCode.skuAlreadyExists,
                )
                .having((e) => e.color, 'color', '黑色')
                .having((e) => e.size, 'size', 'M'),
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

      test('blocks renaming Style or SKU onto a soft-deleted tombstone key', () async {
        final activeStyle = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 3,
        );
        final deletedStyle = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6113',
          color: '黑色',
          size: 'M',
          quantity: 2,
        );
        final deletedSku = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'L',
          quantity: 1,
        );

        await service.softDeleteStyle(deletedStyle.styleId);
        await service.softDeleteSku(deletedSku.skuId);

        await expectLater(
          service.updateStyle(styleId: activeStyle.styleId, itemCode: '6113'),
          throwsA(
            isA<InventoryConflictException>()
                .having(
                  (e) => e.code,
                  'code',
                  InventoryErrorCode.styleDeletedConflict,
                )
                .having((e) => e.itemCode, 'itemCode', '6113'),
          ),
        );

        await expectLater(
          service.updateSku(skuId: activeStyle.skuId, size: 'L'),
          throwsA(
            isA<InventoryConflictException>()
                .having(
                  (e) => e.code,
                  'code',
                  InventoryErrorCode.skuDeletedConflict,
                )
                .having((e) => e.color, 'color', '黑色')
                .having((e) => e.size, 'size', 'L'),
          ),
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

      test('rejects blank warehouse name and unknown warehouse id for rename and setDefault', () async {
        const unknownId = '01900000-0000-7000-8000-999999999999';

        await expectLater(
          service.renameWarehouse(
            warehouseId: WarehouseIds.warehouseA,
            name: '   ',
          ),
          throwsA(
            isA<InventoryValidationException>().having(
              (e) => e.code,
              'code',
              InventoryErrorCode.warehouseNameRequired,
            ),
          ),
        );

        await expectLater(
          service.renameWarehouse(
            warehouseId: unknownId,
            name: '新仓库',
          ),
          throwsA(
            isA<InventoryNotFoundException>().having(
              (e) => e.code,
              'code',
              InventoryErrorCode.warehouseNotFound,
            ),
          ),
        );

        await expectLater(
          service.setDefaultWarehouse(unknownId),
          throwsA(
            isA<InventoryNotFoundException>().having(
              (e) => e.code,
              'code',
              InventoryErrorCode.warehouseNotFound,
            ),
          ),
        );
      });
    });

    group('inline quantity auto-save (setSkuQuantity / stepSkuQuantity)', () {
      test('setSkuQuantity computes exact delta, skips zero-delta writes, retains 0-stock SKU, and rejects negative or deleted targets', () async {
        final reg = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 10,
        );

        clock.advance(const Duration(seconds: 5));
        final lowered = await service.setSkuQuantity(
          skuId: reg.skuId,
          targetQuantity: 6,
        );
        expect(lowered.skuId, reg.skuId);
        expect(lowered.previousQuantity, 10);
        expect(lowered.onHandQuantity, 6);
        expect(lowered.delta, -4);
        expect(lowered.movementRecorded, isTrue);

        clock.advance(const Duration(seconds: 5));
        final unchanged = await service.setSkuQuantity(
          skuId: reg.skuId,
          targetQuantity: 6,
        );
        expect(unchanged.previousQuantity, 6);
        expect(unchanged.onHandQuantity, 6);
        expect(unchanged.delta, 0);
        expect(unchanged.movementRecorded, isFalse);

        // Lowering to 0 must keep the SKU active and visible under its Style.
        clock.advance(const Duration(seconds: 5));
        final zeroed = await service.setSkuQuantity(
          skuId: reg.skuId,
          targetQuantity: 0,
        );
        expect(zeroed.previousQuantity, 6);
        expect(zeroed.onHandQuantity, 0);
        expect(zeroed.delta, -6);
        expect(zeroed.movementRecorded, isTrue);

        final detailAtZero = await service.getStyleDetail(reg.styleId);
        expect(detailAtZero, isNotNull);
        expect(detailAtZero!.skus, hasLength(1));
        expect(detailAtZero.skus.single.sku.id, reg.skuId);
        expect(detailAtZero.skus.single.onHandQuantity, 0);
        expect(detailAtZero.totalQuantity, 0);

        // Raising from 0 works cleanly.
        clock.advance(const Duration(seconds: 5));
        final restocked = await service.setSkuQuantity(
          skuId: reg.skuId,
          targetQuantity: 15,
        );
        expect(restocked.previousQuantity, 0);
        expect(restocked.onHandQuantity, 15);
        expect(restocked.delta, 15);
        expect(restocked.movementRecorded, isTrue);

        // Verify append-only stock_movements ledger has exact non-zero deltas: +10, -4, -6, +15.
        final movements = await (db.select(db.stockMovements)
              ..where((t) => t.skuId.equals(reg.skuId))
              ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
            .get();
        expect(movements.map((m) => m.delta).toList(), [10, -4, -6, 15]);

        // Negative target is rejected.
        await expectLater(
          service.setSkuQuantity(skuId: reg.skuId, targetQuantity: -1),
          throwsA(isA<InventoryValidationException>()),
        );

        // Soft-deleted SKU is rejected.
        await service.softDeleteSku(reg.skuId);
        await expectLater(
          service.setSkuQuantity(skuId: reg.skuId, targetQuantity: 5),
          throwsA(isA<InventoryNotFoundException>()),
        );
      });

      test('stepSkuQuantity handles +1/-1, floors at 0 without writing movement, and preserves 0-stock SKU', () async {
        final reg = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'S',
          quantity: 1,
        );

        clock.advance(const Duration(seconds: 5));
        final plusOne = await service.stepSkuQuantity(
          skuId: reg.skuId,
          step: 1,
        );
        expect(plusOne.previousQuantity, 1);
        expect(plusOne.onHandQuantity, 2);
        expect(plusOne.delta, 1);
        expect(plusOne.movementRecorded, isTrue);

        clock.advance(const Duration(seconds: 5));
        final minusOne = await service.stepSkuQuantity(
          skuId: reg.skuId,
          step: -1,
        );
        expect(minusOne.previousQuantity, 2);
        expect(minusOne.onHandQuantity, 1);
        expect(minusOne.delta, -1);
        expect(minusOne.movementRecorded, isTrue);

        clock.advance(const Duration(seconds: 5));
        final toZero = await service.stepSkuQuantity(
          skuId: reg.skuId,
          step: -1,
        );
        expect(toZero.previousQuantity, 1);
        expect(toZero.onHandQuantity, 0);
        expect(toZero.delta, -1);
        expect(toZero.movementRecorded, isTrue);

        // Clicking '-' again at 0 floors at 0 and writes no movement.
        clock.advance(const Duration(seconds: 5));
        final clamped = await service.stepSkuQuantity(
          skuId: reg.skuId,
          step: -1,
        );
        expect(clamped.previousQuantity, 0);
        expect(clamped.onHandQuantity, 0);
        expect(clamped.delta, 0);
        expect(clamped.movementRecorded, isFalse);

        // Large negative step from positive clamps cleanly to 0.
        clock.advance(const Duration(seconds: 5));
        await service.setSkuQuantity(skuId: reg.skuId, targetQuantity: 3);
        clock.advance(const Duration(seconds: 5));
        final clampedFromThree = await service.stepSkuQuantity(
          skuId: reg.skuId,
          step: -10,
        );
        expect(clampedFromThree.previousQuantity, 3);
        expect(clampedFromThree.onHandQuantity, 0);
        expect(clampedFromThree.delta, -3);
        expect(clampedFromThree.movementRecorded, isTrue);

        // SKU still exists with 0 quantity.
        final detail = await service.getStyleDetail(reg.styleId);
        expect(detail, isNotNull);
        expect(detail!.skus.single.onHandQuantity, 0);

        final movements = await (db.select(db.stockMovements)
              ..where((t) => t.skuId.equals(reg.skuId))
              ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
            .get();
        expect(movements.map((m) => m.delta).toList(), [1, 1, -1, -1, 3, -3]);
      });

      test('handles negative aggregated quantity from offline sync without going lower on -1 and recovers via setSkuQuantity', () async {
        final reg = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'L',
          quantity: 1,
        );

        // Simulate an offline peer movement that drove aggregated qty to -2.
        clock.advance(const Duration(seconds: 5));
        await db.into(db.stockMovements).insert(
              StockMovementsCompanion.insert(
                id: '01900000-0000-7000-8000-000000000001',
                skuId: reg.skuId,
                delta: -3,
                deviceId: 'remote-device',
                createdAt: clock.nowUtcEpochMs(),
              ),
            );

        clock.advance(const Duration(seconds: 5));
        final minusAtNeg = await service.stepSkuQuantity(
          skuId: reg.skuId,
          step: -1,
        );
        expect(minusAtNeg.previousQuantity, -2);
        expect(minusAtNeg.onHandQuantity, -2);
        expect(minusAtNeg.delta, 0);
        expect(minusAtNeg.movementRecorded, isFalse);

        clock.advance(const Duration(seconds: 5));
        final recovered = await service.setSkuQuantity(
          skuId: reg.skuId,
          targetQuantity: 5,
        );
        expect(recovered.previousQuantity, -2);
        expect(recovered.onHandQuantity, 5);
        expect(recovered.delta, 7);
        expect(recovered.movementRecorded, isTrue);
      });

      test('rejects quantity updates when parent Style is soft-deleted even if SKU row is active', () async {
        final reg = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 5,
        );

        // Simulate an orphaned active SKU under a soft-deleted parent Style.
        await (db.update(db.styles)..where((t) => t.id.equals(reg.styleId)))
            .write(
          StylesCompanion(
            deletedAt: Value(clock.nowUtcEpochMs()),
          ),
        );

        await expectLater(
          service.setSkuQuantity(skuId: reg.skuId, targetQuantity: 10),
          throwsA(
            isA<InventoryNotFoundException>().having(
              (e) => e.code,
              'code',
              InventoryErrorCode.skuParentStyleNotFound,
            ),
          ),
        );

        await expectLater(
          service.stepSkuQuantity(skuId: reg.skuId, step: 1),
          throwsA(
            isA<InventoryNotFoundException>().having(
              (e) => e.code,
              'code',
              InventoryErrorCode.skuParentStyleNotFound,
            ),
          ),
        );
      });
    });

    group('warehouse inventory aggregation & sorting (listWarehouseInventory)', () {
      test('places newly registered styles at the top, sorts SKUs by color and natural size, retains 0-stock, and isolates warehouses', () async {
        // Warehouse A registration order: A10 -> A2 -> 6112 -> Z99 -> DEL (soft-deleted).
        // Each new Style is inserted at the top (min(sort_order) - 1000),
        // so active order is Z99, 6112, A2, A10 regardless of total quantity.
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A10',
          color: '黑色',
          size: 'L',
          quantity: 5,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A10',
          color: '黑色',
          size: 'S',
          quantity: 3,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A2',
          color: '白色',
          size: 'M',
          quantity: 8,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '2号黑',
          size: 'XL',
          quantity: 4,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '10号黑',
          size: 'S',
          quantity: 8,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '2号黑',
          size: 'S',
          quantity: 0,
        );
        final delSku = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '2号黑',
          size: 'M',
          quantity: 50,
        );
        await service.softDeleteSku(delSku.skuId);

        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'Z99',
          color: '灰色',
          size: '均码',
          quantity: 0,
        );
        final delStyle = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'DEL',
          color: '红色',
          size: 'M',
          quantity: 99,
        );
        await service.softDeleteStyle(delStyle.styleId);

        // Warehouse B: same item code 6112 with huge quantity must NOT affect Warehouse A.
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 500,
        );

        final listA = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(
          listA.map((d) => (d.style.itemCode, d.totalQuantity)).toList(),
          [
            ('Z99', 0),
            ('6112', 12),
            ('A2', 8),
            ('A10', 8),
          ],
        );
        expect(
          listA.map((d) => d.style.sortOrder).toList(),
          [-3000, -2000, -1000, 0],
        );

        // Inside 6112: 2号黑 comes before 10号黑 (natural color order),
        // and within 2号黑, S (qty 0) comes before XL (qty 4); soft-deleted M is excluded.
        final skus6112 = listA[1]
            .skus
            .map((s) => (s.sku.color, s.sku.size, s.onHandQuantity))
            .toList();
        expect(skus6112, [
          ('2号黑', 'S', 0),
          ('2号黑', 'XL', 4),
          ('10号黑', 'S', 8),
        ]);

        // Warehouse B only sees its own 6112.
        final listB = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseB,
        );
        expect(
          listB.map((d) => (d.style.itemCode, d.totalQuantity)).toList(),
          [('6112', 500)],
        );
      });

      test('supports space-tokenized cross-field AND search and lists all colors/sizes for a single item code', () async {
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'S',
          quantity: 5,
          note: '十三行3楼',
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 3,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '6112',
          color: '奶白色',
          size: 'M',
          quantity: 0,
        );

        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '7200',
          color: '黑色',
          size: 'M',
          quantity: 20,
          note: '沙河档口',
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '7200',
          color: '酒红色',
          size: 'L',
          quantity: 4,
        );

        // Warehouse B has a matching record that must remain isolated.
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: '6112',
          color: '黑色',
          size: 'M',
          quantity: 99,
          note: '十三行3楼',
        );

        // 1. Single item code returns ALL colors & sizes under that style (including 0-stock).
        final byCode = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
          query: '6112',
        );
        expect(byCode, hasLength(1));
        expect(byCode.single.style.itemCode, '6112');
        expect(byCode.single.totalQuantity, 8);
        expect(
          byCode.single.skus.map((s) => (s.sku.color, s.sku.size, s.onHandQuantity)).toList(),
          [
            ('奶白色', 'M', 0),
            ('黑色', 'S', 5),
            ('黑色', 'M', 3),
          ],
        );

        // 2. Item code + color narrows to matching SKUs under that style.
        final byCodeAndColor = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
          query: '6112 黑色',
        );
        expect(byCodeAndColor, hasLength(1));
        expect(
          byCodeAndColor.single.skus.map((s) => (s.sku.color, s.sku.size)).toList(),
          [
            ('黑色', 'S'),
            ('黑色', 'M'),
          ],
        );

        // 3. Note + color + size with fullwidth space & lowercase size (AND across fields).
        final byNoteColorSize = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
          query: '　十三行３楼　奶白  m ',
        );
        expect(byNoteColorSize, hasLength(1));
        expect(byNoteColorSize.single.style.itemCode, '6112');
        expect(byNoteColorSize.single.skus, hasLength(1));
        expect(byNoteColorSize.single.skus.single.sku.color, '奶白色');
        expect(byNoteColorSize.single.skus.single.sku.size, 'M');

        // 4. Color + size across styles returns matching styles sorted by matched total descending.
        final byColorAndSize = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
          query: '黑色 M',
        );
        expect(
          byColorAndSize.map((d) => (d.style.itemCode, d.totalQuantity)).toList(),
          [
            ('7200', 20),
            ('6112', 3),
          ],
        );

        // 5. Unmatched AND combination returns empty.
        final noMatch = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
          query: '6112 沙河',
        );
        expect(noMatch, isEmpty);
      });

      test('keeps style order stable when SKU on-hand quantities change', () async {
        final first = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '1001',
          color: '黑色',
          size: 'M',
          quantity: 2,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: '1002',
          color: '白色',
          size: 'L',
          quantity: 5,
        );

        // Top-insertion places 1002 first, 1001 second.
        var list = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(list.map((d) => d.style.itemCode).toList(), ['1002', '1001']);

        // Boost 1001 from 2 -> 10 via setSkuQuantity, then +1 via stepSkuQuantity -> 11.
        await service.setSkuQuantity(skuId: first.skuId, targetQuantity: 10);
        await service.stepSkuQuantity(skuId: first.skuId, step: 1);

        // Order MUST remain ['1002', '1001'] despite 1001 now having higher quantity.
        list = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(
          list.map((d) => (d.style.itemCode, d.totalQuantity)).toList(),
          [('1002', 5), ('1001', 11)],
        );
      });

      test('places soft-deleted style at the top (min - 1000) when restored via re-registration', () async {
        final s1 = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'S-1',
          color: '黑',
          size: 'M',
          quantity: 5,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'S-2',
          color: '黑',
          size: 'M',
          quantity: 5,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'S-3',
          color: '黑',
          size: 'M',
          quantity: 5,
        );
        // Active order: S-3 (-2000), S-2 (-1000), S-1 (0).
        await service.softDeleteStyle(s1.styleId);

        // Restore S-1 via re-registration -> must jump to top (-2000 - 1000 = -3000).
        final restored = await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'S-1',
          color: '白',
          size: 'L',
          quantity: 3,
        );
        expect(restored.wasStyleRestored, isTrue);

        final list = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(list.map((d) => d.style.itemCode).toList(), ['S-1', 'S-3', 'S-2']);
        expect(list.map((d) => d.style.sortOrder).toList(), [-3000, -2000, -1000]);
      });

      test('reorders a style using single-row midpoint update and only touches moved style metadata', () async {
        var mutationCount = 0;
        final trackedService = InventoryService(
          db: db,
          deviceId: 'device-reorder',
          clock: clock,
          onDataMutated: () => mutationCount++,
        );

        await trackedService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'S-3',
          color: '黑',
          size: 'M',
          quantity: 1,
        );
        await trackedService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'S-2',
          color: '黑',
          size: 'M',
          quantity: 1,
        );
        await trackedService.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'S-1',
          color: '黑',
          size: 'M',
          quantity: 1,
        );
        // Order: S-1 (-2000), S-2 (-1000), S-3 (0).
        final before = await trackedService.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        final beforeUpdatedAt = {
          for (final d in before) d.style.itemCode: d.style.updatedAt,
        };
        mutationCount = 0;

        clock.advance(const Duration(seconds: 10));
        // Move S-1 (index 0) between S-2 (-1000) and S-3 (0) -> index 1.
        await trackedService.reorderStyles(
          warehouseId: WarehouseIds.warehouseA,
          oldIndex: 0,
          newIndex: 1,
        );

        expect(mutationCount, 1);
        final after = await trackedService.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(after.map((d) => d.style.itemCode).toList(), ['S-2', 'S-1', 'S-3']);
        expect(after.map((d) => d.style.sortOrder).toList(), [-1000, -500, 0]);

        // Only S-1's updatedAt changed; S-2 and S-3 remain untouched.
        expect(after[0].style.updatedAt, beforeUpdatedAt['S-2']);
        expect(after[1].style.updatedAt, greaterThan(beforeUpdatedAt['S-1']!));
        expect(after[1].style.updatedByDeviceId, 'device-reorder');
        expect(after[2].style.updatedAt, beforeUpdatedAt['S-3']);

        // Move S-3 (index 2) to top (index 0) -> -1000 - 1000 = -2000.
        await trackedService.reorderStyles(
          warehouseId: WarehouseIds.warehouseA,
          oldIndex: 2,
          newIndex: 0,
        );
        final afterTop = await trackedService.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(afterTop.map((d) => d.style.itemCode).toList(), ['S-3', 'S-2', 'S-1']);
        expect(afterTop.map((d) => d.style.sortOrder).toList(), [-2000, -1000, -500]);

        // Move S-3 (index 0) to bottom (index 2) -> -500 + 1000 = 500.
        await trackedService.reorderStyles(
          warehouseId: WarehouseIds.warehouseA,
          oldIndex: 0,
          newIndex: 2,
        );
        final afterBottom = await trackedService.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(afterBottom.map((d) => d.style.itemCode).toList(), ['S-2', 'S-1', 'S-3']);
        expect(afterBottom.map((d) => d.style.sortOrder).toList(), [-1000, -500, 500]);
      });

      test('rebalances warehouse styles at 1000-step intervals when adjacent gap <= 1', () async {
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'C',
          color: '黑',
          size: 'M',
          quantity: 1,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'B',
          color: '黑',
          size: 'M',
          quantity: 1,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A',
          color: '黑',
          size: 'M',
          quantity: 1,
        );
        // Force adjacent gap <= 1: A=0, B=1, C=1000.
        final initial = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        await db.customStatement(
          'UPDATE styles SET sort_order = 0 WHERE id = ?',
          [initial[0].style.id],
        );
        await db.customStatement(
          'UPDATE styles SET sort_order = 1 WHERE id = ?',
          [initial[1].style.id],
        );
        await db.customStatement(
          'UPDATE styles SET sort_order = 1000 WHERE id = ?',
          [initial[2].style.id],
        );

        // Move C (index 2) between A (0) and B (1) -> index 1. Gap is 1 <= 1 -> rebalance!
        await service.reorderStyles(
          warehouseId: WarehouseIds.warehouseA,
          oldIndex: 2,
          newIndex: 1,
        );

        final rebalanced = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(rebalanced.map((d) => d.style.itemCode).toList(), ['A', 'C', 'B']);
        expect(rebalanced.map((d) => d.style.sortOrder).toList(), [0, 1000, 2000]);
      });

      test('breaks sort_order ties by created_at DESC then natural itemCode ASC and keeps warehouses isolated', () async {
        // Register 3 styles in Warehouse A with distinct timestamps and codes.
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A10',
          color: '黑',
          size: 'M',
          quantity: 50,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'A2',
          color: '黑',
          size: 'M',
          quantity: 1,
        );
        clock.advance(const Duration(seconds: 5));
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'Z1',
          color: '黑',
          size: 'M',
          quantity: 0,
        );

        // Force identical sort_order = 500 for all three.
        await db.customStatement(
          'UPDATE styles SET sort_order = 500 WHERE warehouse_id = ?',
          [WarehouseIds.warehouseA],
        );

        // Z1 has newer created_at -> first; A2 and A10 share created_at -> natural A2 before A10.
        final listA = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(listA.map((d) => d.style.itemCode).toList(), ['Z1', 'A2', 'A10']);

        // Warehouse B has its own order unaffected by Warehouse A reorders.
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: 'B-OLD',
          color: '黑',
          size: 'M',
          quantity: 1,
        );
        await service.registerStock(
          warehouseId: WarehouseIds.warehouseB,
          itemCode: 'B-NEW',
          color: '黑',
          size: 'M',
          quantity: 1,
        );
        await service.reorderStyles(
          warehouseId: WarehouseIds.warehouseA,
          oldIndex: 0,
          newIndex: 2,
        );
        final listB = await service.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseB,
        );
        expect(listB.map((d) => d.style.itemCode).toList(), ['B-NEW', 'B-OLD']);
      });
    });

    group('warehouse creation', () {
      test(
        'creates a new warehouse with UUID v7, normalized name, next sortOrder, non-default flag, and sync metadata',
        () async {
          var mutatedCount = 0;
          final trackedService = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: clock,
            onDataMutated: () => mutatedCount++,
          );

          final initial = await trackedService.listWarehouses();
          expect(initial.map((w) => w.name).toList(), ['仓库 A', '仓库 B']);
          expect(initial.first.isDefault, 1);

          clock.advance(const Duration(seconds: 10));
          final created = await trackedService.createWarehouse(
            name: ' 　广州十三行Ｃ仓 ',
          );

          expect(created.id, matches(RegExp(r'^[0-9a-f-]{36}$')));
          expect(created.id[14], '7'); // UUID v7 version nibble
          expect(created.name, '广州十三行C仓');
          expect(created.isDefault, 0);
          expect(created.sortOrder, 2);
          expect(created.createdAt, clock.nowUtcEpochMs());
          expect(created.updatedAt, clock.nowUtcEpochMs());
          expect(created.updatedByDeviceId, kTestDeviceId);
          expect(mutatedCount, 1);

          clock.advance(const Duration(seconds: 5));
          final fourth = await trackedService.createWarehouse(name: '退货仓');
          expect(fourth.sortOrder, 3);
          expect(mutatedCount, 2);

          final all = await trackedService.listWarehouses();
          expect(
            all.map((w) => w.name).toList(),
            ['仓库 A', '仓库 B', '广州十三行C仓', '退货仓'],
          );
          expect(all.where((w) => w.isDefault == 1).single.id, WarehouseIds.warehouseA);
        },
      );

      test(
        'rejects blank name and case-insensitive duplicate active warehouse names',
        () async {
          await expectLater(
            () => service.createWarehouse(name: '   　  '),
            throwsA(
              isA<InventoryValidationException>().having(
                (e) => e.code,
                'code',
                InventoryErrorCode.warehouseNameRequired,
              ),
            ),
          );

          await expectLater(
            () => service.createWarehouse(name: '仓库 a'),
            throwsA(
              isA<InventoryConflictException>()
                  .having(
                    (e) => e.code,
                    'code',
                    InventoryErrorCode.warehouseNameConflict,
                  )
                  .having((e) => e.warehouseName, 'warehouseName', '仓库 a'),
            ),
          );

          await service.createWarehouse(name: '深圳南油仓');

          await expectLater(
            () => service.createWarehouse(name: '　深圳南油仓 '),
            throwsA(
              isA<InventoryConflictException>().having(
                (e) => e.code,
                'code',
                InventoryErrorCode.warehouseNameConflict,
              ),
            ),
          );
        },
      );
    });

    group('warehouse soft delete', () {
      test(
        'getWarehouseDeleteSummary counts active Styles and total On-Hand Quantity excluding soft-deleted entries',
        () async {
          final reg1 = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6112',
            color: '黑色',
            size: 'M',
            quantity: 10,
          );
          await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6112',
            color: '白色',
            size: 'L',
            quantity: 5,
          );
          final regDeletedSku = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6112',
            color: '红色',
            size: 'S',
            quantity: 99,
          );
          await service.softDeleteSku(regDeletedSku.skuId);

          final reg2 = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6113',
            color: '卡其',
            size: 'M',
            quantity: 7,
          );
          final regDeletedStyle = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6114',
            color: '蓝色',
            size: 'XL',
            quantity: 50,
          );
          await service.softDeleteStyle(regDeletedStyle.styleId);

          // Ensure reg1 and reg2 exist in warehouse A; other warehouse unaffected.
          await service.registerStock(
            warehouseId: WarehouseIds.warehouseB,
            itemCode: '9999',
            color: '黑色',
            size: 'M',
            quantity: 100,
          );
          expect(reg1.styleId, isNotEmpty);
          expect(reg2.styleId, isNotEmpty);

          final summaryA =
              await service.getWarehouseDeleteSummary(WarehouseIds.warehouseA);
          expect(summaryA.warehouseId, WarehouseIds.warehouseA);
          expect(summaryA.warehouseName, '仓库 A');
          expect(summaryA.activeStyleCount, 2);
          expect(summaryA.totalOnHandQuantity, 22);

          final emptyWarehouse = await service.createWarehouse(name: '空仓');
          final summaryEmpty =
              await service.getWarehouseDeleteSummary(emptyWarehouse.id);
          expect(summaryEmpty.activeStyleCount, 0);
          expect(summaryEmpty.totalOnHandQuantity, 0);
        },
      );

      test(
        'softDeleteWarehouse cascades deleted_at to active Styles and SKUs while keeping stock_movements immutable',
        () async {
          var mutatedCount = 0;
          final trackedService = InventoryService(
            db: db,
            deviceId: kTestDeviceId,
            clock: clock,
            onDataMutated: () => mutatedCount++,
          );

          final regB1 = await trackedService.registerStock(
            warehouseId: WarehouseIds.warehouseB,
            itemCode: 'B-100',
            color: '黑色',
            size: 'M',
            quantity: 8,
          );
          final regB2 = await trackedService.registerStock(
            warehouseId: WarehouseIds.warehouseB,
            itemCode: 'B-100',
            color: '白色',
            size: 'L',
            quantity: 4,
          );
          final regA = await trackedService.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'A-100',
            color: '黑色',
            size: 'M',
            quantity: 3,
          );

          final movementsBefore = await db.select(db.stockMovements).get();
          mutatedCount = 0;

          clock.advance(const Duration(seconds: 30));
          final deleteTime = clock.nowUtcEpochMs();
          await trackedService.softDeleteWarehouse(WarehouseIds.warehouseB);
          expect(mutatedCount, 1);

          // Warehouse B is excluded from active list.
          final activeWarehouses = await trackedService.listWarehouses();
          expect(
            activeWarehouses.map((w) => w.id).toList(),
            [WarehouseIds.warehouseA],
          );

          // Warehouse B row has deleted_at stamped and is_default = 0.
          final rawWhB = await (db.select(db.warehouses)
                ..where((t) => t.id.equals(WarehouseIds.warehouseB)))
              .getSingle();
          expect(rawWhB.deletedAt, deleteTime);
          expect(rawWhB.updatedAt, deleteTime);
          expect(rawWhB.updatedByDeviceId, kTestDeviceId);
          expect(rawWhB.isDefault, 0);

          // Styles and SKUs under Warehouse B have deleted_at stamped.
          final rawStyleB = await (db.select(db.styles)
                ..where((t) => t.id.equals(regB1.styleId)))
              .getSingle();
          expect(rawStyleB.deletedAt, deleteTime);
          final rawSkusB = await (db.select(db.skus)
                ..where((t) => t.styleId.equals(regB1.styleId)))
              .get();
          expect(rawSkusB, hasLength(2));
          expect(rawSkusB.every((k) => k.deletedAt == deleteTime), isTrue);

          // Warehouse A Style & SKU remain untouched.
          final rawStyleA = await (db.select(db.styles)
                ..where((t) => t.id.equals(regA.styleId)))
              .getSingle();
          expect(rawStyleA.deletedAt, isNull);

          // Historical stock_movements remain completely immutable.
          final movementsAfter = await db.select(db.stockMovements).get();
          expect(movementsAfter.length, movementsBefore.length);
          expect(
            movementsAfter.map((m) => (m.id, m.skuId, m.delta)).toSet(),
            movementsBefore.map((m) => (m.id, m.skuId, m.delta)).toSet(),
          );
          expect(regB2.skuId, isNotEmpty);

          // Creating a new warehouse with the soft-deleted name is allowed.
          final recreated = await trackedService.createWarehouse(name: '仓库 B');
          expect(recreated.id, isNot(WarehouseIds.warehouseB));
        },
      );

      test(
        'softDeleteWarehouse promotes next active Warehouse when deleting Default Warehouse and blocks deleting last remaining Warehouse',
        () async {
          final whC = await service.createWarehouse(name: '仓库 C');

          // Delete default Warehouse A -> Warehouse B (lowest sortOrder) becomes default.
          clock.advance(const Duration(seconds: 10));
          await service.softDeleteWarehouse(WarehouseIds.warehouseA);

          final defaultAfterA = await service.getDefaultWarehouse();
          expect(defaultAfterA.id, WarehouseIds.warehouseB);
          expect(defaultAfterA.isDefault, 1);

          final rawWhA = await (db.select(db.warehouses)
                ..where((t) => t.id.equals(WarehouseIds.warehouseA)))
              .getSingle();
          expect(rawWhA.isDefault, 0);
          expect(rawWhA.deletedAt, isNotNull);

          // Delete default Warehouse B -> Warehouse C becomes default.
          clock.advance(const Duration(seconds: 10));
          await service.softDeleteWarehouse(WarehouseIds.warehouseB);

          final defaultAfterB = await service.getDefaultWarehouse();
          expect(defaultAfterB.id, whC.id);
          expect(defaultAfterB.isDefault, 1);

          // Deleting the last remaining active Warehouse is blocked.
          await expectLater(
            () => service.softDeleteWarehouse(whC.id),
            throwsA(
              isA<InventoryValidationException>().having(
                (e) => e.code,
                'code',
                InventoryErrorCode.cannotDeleteLastWarehouse,
              ),
            ),
          );

          final remaining = await service.listWarehouses();
          expect(remaining.map((w) => w.id), [whC.id]);
        },
      );

      test(
        'operations on a soft-deleted Warehouse throw InventoryNotFoundException',
        () async {
          await service.softDeleteWarehouse(WarehouseIds.warehouseB);

          await expectLater(
            () => service.registerStock(
              warehouseId: WarehouseIds.warehouseB,
              itemCode: 'X-1',
              color: '黑',
              size: 'M',
              quantity: 1,
            ),
            throwsA(
              isA<InventoryNotFoundException>().having(
                (e) => e.code,
                'code',
                InventoryErrorCode.warehouseNotFound,
              ),
            ),
          );

          await expectLater(
            () => service.setDefaultWarehouse(WarehouseIds.warehouseB),
            throwsA(
              isA<InventoryNotFoundException>().having(
                (e) => e.code,
                'code',
                InventoryErrorCode.warehouseNotFound,
              ),
            ),
          );

          await expectLater(
            () => service.getWarehouseDeleteSummary(WarehouseIds.warehouseB),
            throwsA(
              isA<InventoryNotFoundException>().having(
                (e) => e.code,
                'code',
                InventoryErrorCode.warehouseNotFound,
              ),
            ),
          );

          await expectLater(
            () => service.softDeleteWarehouse(WarehouseIds.warehouseB),
            throwsA(
              isA<InventoryNotFoundException>().having(
                (e) => e.code,
                'code',
                InventoryErrorCode.warehouseNotFound,
              ),
            ),
          );
        },
      );
    });

    group('linked style stock (register stock picker)', () {
      test(
        'returns active style summary, color summaries, and natural-sorted sizes per color including zero-stock SKUs',
        () async {
          await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6100',
            color: '白色',
            size: 'L',
            quantity: 0,
            note: '十三行旺达',
          );
          await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6100',
            color: '白色',
            size: 'S',
            quantity: 5,
          );
          await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6100',
            color: '白色',
            size: 'M',
            quantity: 12,
          );
          await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6100',
            color: '黑色',
            size: 'XL',
            quantity: 4,
          );
          await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6100',
            color: '黑色',
            size: 'M',
            quantity: 6,
          );

          final linked = await service.getLinkedStyleStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6100',
          );
          expect(linked, isNotNull);
          expect(linked!.itemCode, '6100');
          expect(linked.note, '十三行旺达');
          expect(linked.totalSkuCount, 5);
          expect(linked.totalOnHandQuantity, 27);

          expect(linked.colors.map((c) => c.color).toList(), ['白色', '黑色']);
          final white = linked.colors.firstWhere((c) => c.color == '白色');
          expect(white.sizes, ['S', 'M', 'L']);
          expect(white.totalOnHandQuantity, 17);

          final black = linked.colors.firstWhere((c) => c.color == '黑色');
          expect(black.sizes, ['M', 'XL']);
          expect(black.totalOnHandQuantity, 10);

          final whiteSizes = linked.sizesForColor('白色');
          expect(whiteSizes.map((e) => e.size).toList(), ['S', 'M', 'L']);
          expect(whiteSizes.map((e) => e.onHandQuantity).toList(), [5, 12, 0]);

          final blackSizes = await service.listLinkedSizesForColor(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: '6100',
            color: '黑色',
          );
          expect(blackSizes.map((e) => e.size).toList(), ['M', 'XL']);
          expect(blackSizes.map((e) => e.onHandQuantity).toList(), [6, 4]);
        },
      );

      test(
        'excludes soft-deleted Styles and SKUs, preserves decremented zero-stock SKUs, normalizes itemCode/color, and isolates warehouses',
        () async {
          final whiteM = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'A100',
            color: 'Red',
            size: 'M',
            quantity: 3,
          );
          final deletedSku = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'A100',
            color: 'Red',
            size: 'S',
            quantity: 8,
          );
          await service.setSkuQuantity(skuId: whiteM.skuId, targetQuantity: 0);
          await service.softDeleteSku(deletedSku.skuId);

          // Same itemCode in Warehouse B must be completely isolated.
          await service.registerStock(
            warehouseId: WarehouseIds.warehouseB,
            itemCode: 'A100',
            color: 'Blue',
            size: 'XL',
            quantity: 99,
          );

          // Soft-deleted Style in Warehouse A must not be returned.
          final deletedStyle = await service.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'DEL1',
            color: '白色',
            size: 'L',
            quantity: 5,
          );
          await service.softDeleteStyle(deletedStyle.styleId);

          // Case/fullwidth/whitespace-insensitive lookup for itemCode and color.
          final linked = await service.getLinkedStyleStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: ' ａ１００ ',
          );
          expect(linked, isNotNull);
          expect(linked!.totalSkuCount, 1);
          expect(linked.totalOnHandQuantity, 0);
          expect(linked.colors.map((c) => c.color).toList(), ['Red']);
          expect(linked.colors.single.sizes, ['M']);
          expect(linked.colors.single.totalOnHandQuantity, 0);

          final normalizedSizes = linked.sizesForColor(' ｒｅｄ ');
          expect(normalizedSizes.map((e) => e.size).toList(), ['M']);
          expect(normalizedSizes.map((e) => e.onHandQuantity).toList(), [0]);

          final viaMethod = await service.listLinkedSizesForColor(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'a100',
            color: 'RED',
          );
          expect(viaMethod.map((e) => e.size).toList(), ['M']);
          expect(viaMethod.map((e) => e.onHandQuantity).toList(), [0]);

          // Unknown color, blank inputs, soft-deleted style, or other warehouse data.
          expect(linked.sizesForColor('Blue'), isEmpty);
          expect(linked.sizesForColor('   '), isEmpty);
          expect(
            await service.getLinkedStyleStock(
              warehouseId: WarehouseIds.warehouseA,
              itemCode: 'DEL1',
            ),
            isNull,
          );
          expect(
            await service.getLinkedStyleStock(
              warehouseId: WarehouseIds.warehouseA,
              itemCode: '   ',
            ),
            isNull,
          );
          expect(
            await service.listLinkedSizesForColor(
              warehouseId: WarehouseIds.warehouseA,
              itemCode: 'UNKNOWN',
              color: 'Red',
            ),
            isEmpty,
          );
        },
      );
    });
  });
}
