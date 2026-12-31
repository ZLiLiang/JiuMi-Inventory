import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/platform/storage_environment.dart';
import 'package:jiumi_inventory/core/testing/isolated_test_bootstrap.dart';
import 'package:jiumi_inventory/core/testing/test_fixture_seeder.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';

void main() {
  group('TestFixtureSeeder', () {
    test('parses preset aliases cleanly', () {
      expect(TestFixtureSeeder.parsePreset('empty'), TestFixturePreset.empty);
      expect(
        TestFixtureSeeder.parsePreset('standard'),
        TestFixturePreset.standardSeed,
      );
      expect(
        TestFixtureSeeder.parsePreset('standard_seed'),
        TestFixturePreset.standardSeed,
      );
      expect(
        TestFixtureSeeder.parsePreset('extreme'),
        TestFixturePreset.extremeStress,
      );
      expect(
        TestFixtureSeeder.parsePreset('extreme_stress'),
        TestFixturePreset.extremeStress,
      );
      expect(TestFixtureSeeder.parsePreset('unknown'), isNull);
    });

    test('empty preset leaves real on-disk SQLite with default warehouses and zero Styles', () async {
      final rootDir = await Directory.systemTemp.createTemp('jiumi_seed_empty_');
      addTearDown(() async {
        if (await rootDir.exists()) {
          await rootDir.delete(recursive: true);
        }
      });

      final session = await bootstrapIsolatedTestSession(
        rootDir: rootDir.path,
        targetOs: TargetOs.windows,
      );
      addTearDown(() async => session.database.close());

      final summary = await TestFixtureSeeder.seedPreset(
        db: session.database,
        deviceId: session.deviceId,
        preset: TestFixturePreset.empty,
      );

      expect(summary.preset, TestFixturePreset.empty);
      expect(summary.styleCount, 0);
      expect(summary.skuCount, 0);
      expect(summary.totalOnHandQuantity, 0);

      final service = InventoryService(
        db: session.database,
        deviceId: session.deviceId,
      );
      final warehouses = await service.listWarehouses();
      expect(warehouses.map((w) => w.id), containsAll([
        WarehouseIds.warehouseA,
        WarehouseIds.warehouseB,
      ]));
      final stylesA = await service.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );
      expect(stylesA, isEmpty);
    });

    test('standardSeed preset writes deterministic multi-Style inventory including zero-stock SKU on disk', () async {
      final rootDir = await Directory.systemTemp.createTemp('jiumi_seed_std_');
      addTearDown(() async {
        if (await rootDir.exists()) {
          await rootDir.delete(recursive: true);
        }
      });

      final session = await bootstrapIsolatedTestSession(
        rootDir: rootDir.path,
        targetOs: TargetOs.windows,
      );
      addTearDown(() async => session.database.close());

      final summary = await TestFixtureSeeder.seedPreset(
        db: session.database,
        deviceId: session.deviceId,
        preset: TestFixturePreset.standardSeed,
      );

      expect(summary.preset, TestFixturePreset.standardSeed);
      expect(summary.styleCount, greaterThanOrEqualTo(4));
      expect(summary.skuCount, greaterThanOrEqualTo(8));
      expect(summary.totalOnHandQuantity, greaterThan(0));

      final service = InventoryService(
        db: session.database,
        deviceId: session.deviceId,
      );
      final stylesA = await service.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );
      final stylesB = await service.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseB,
      );
      expect(stylesA.length, greaterThanOrEqualTo(3));
      expect(stylesB.length, greaterThanOrEqualTo(1));

      final allSkusA = stylesA.expand((s) => s.skus).toList();
      expect(
        allSkusA.any((sku) => sku.onHandQuantity == 0),
        isTrue,
        reason: 'Standard seed should include a zero-stock SKU for badge inspection.',
      );
    });

    test('extremeStress preset writes long Item Code, Color, Size, note, and 5-digit On-Hand Quantity on disk', () async {
      final rootDir = await Directory.systemTemp.createTemp('jiumi_seed_ext_');
      addTearDown(() async {
        if (await rootDir.exists()) {
          await rootDir.delete(recursive: true);
        }
      });

      final session = await bootstrapIsolatedTestSession(
        rootDir: rootDir.path,
        targetOs: TargetOs.android,
      );
      addTearDown(() async => session.database.close());

      final summary = await TestFixtureSeeder.seedPreset(
        db: session.database,
        deviceId: session.deviceId,
        preset: TestFixturePreset.extremeStress,
      );

      expect(summary.preset, TestFixturePreset.extremeStress);
      expect(summary.styleCount, greaterThanOrEqualTo(2));
      expect(summary.skuCount, greaterThanOrEqualTo(4));
      expect(summary.totalOnHandQuantity, greaterThanOrEqualTo(100000));

      final service = InventoryService(
        db: session.database,
        deviceId: session.deviceId,
      );
      final stylesA = await service.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );
      expect(stylesA, isNotEmpty);

      final allSkus = stylesA.expand((s) => s.skus).toList();
      expect(
        stylesA.any((s) => s.style.itemCode.length >= 36),
        isTrue,
        reason: 'Extreme stress preset must include an ultra-long Item Code.',
      );
      expect(
        stylesA.any((s) => (s.style.note ?? '').length >= 40),
        isTrue,
        reason: 'Extreme stress preset must include an ultra-long Style note.',
      );
      expect(
        allSkus.any((sku) => sku.sku.color.length >= 14),
        isTrue,
        reason: 'Extreme stress preset must include an ultra-long Color.',
      );
      expect(
        allSkus.any((sku) => sku.sku.size.length >= 16),
        isTrue,
        reason: 'Extreme stress preset must include an ultra-long Size.',
      );
      expect(
        allSkus.any(
          (sku) => sku.onHandQuantity >= 10000 && sku.onHandQuantity <= 99999,
        ),
        isTrue,
        reason: 'Extreme stress preset must include a 5-digit On-Hand Quantity.',
      );
    });
  });
}
