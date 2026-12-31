import 'package:flutter/foundation.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';

/// Deterministic inventory dataset presets for Test Mode, Journey 2 UI visual
/// matrix sweeps, and the Loopback AI Test Bridge.
enum TestFixturePreset {
  /// Freshly initialized database with default Warehouses (`仓库 A`, `仓库 B`)
  /// and zero Styles / SKUs.
  empty,

  /// Realistic apparel e-commerce inventory spanning multiple Styles, Colors,
  /// Sizes, style notes, a zero-stock SKU, and both default Warehouses.
  standardSeed,

  /// Extreme layout stress dataset featuring ultra-long Item Codes, Colors,
  /// Sizes, style notes, and 5-digit On-Hand Quantities.
  extremeStress,
}

@immutable
class TestFixtureSeedSummary {
  const TestFixtureSeedSummary({
    required this.preset,
    required this.warehouseIds,
    required this.styleCount,
    required this.skuCount,
    required this.totalOnHandQuantity,
    required this.itemCodes,
  });

  final TestFixturePreset preset;
  final List<String> warehouseIds;
  final int styleCount;
  final int skuCount;
  final int totalOnHandQuantity;
  final List<String> itemCodes;

  Map<String, Object?> toJson() => {
        'preset': preset.name,
        'warehouseIds': warehouseIds,
        'styleCount': styleCount,
        'skuCount': skuCount,
        'totalOnHandQuantity': totalOnHandQuantity,
        'itemCodes': itemCodes,
      };
}

class _SeedRow {
  const _SeedRow({
    required this.warehouseId,
    required this.itemCode,
    required this.color,
    required this.size,
    required this.quantity,
    this.note,
  });

  final String warehouseId;
  final String itemCode;
  final String color;
  final String size;
  final int quantity;
  final String? note;
}

/// Seeds deterministic real on-disk SQLite inventory fixtures through the real
/// [InventoryService] write pipeline (creating genuine Styles, SKUs, and
/// append-only Stock Movements).
class TestFixtureSeeder {
  const TestFixtureSeeder._();

  static const List<_SeedRow> _standardSeedRows = <_SeedRow>[
    // Warehouse A — Style 3 (registered first so Style 1 sits at top)
    _SeedRow(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: 'JM-2026-03',
      color: '藏青色',
      size: 'XL',
      quantity: 6,
      note: '深圳南油 设计师联名',
    ),
    _SeedRow(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: 'JM-2026-03',
      color: '藏青色',
      size: '2XL',
      quantity: 15,
    ),
    // Warehouse A — Style 2
    _SeedRow(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: 'JM-2026-02',
      color: '米白色',
      size: '均码',
      quantity: 40,
      note: '杭州四季青 精品针织',
    ),
    _SeedRow(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: 'JM-2026-02',
      color: '燕麦色',
      size: '均码',
      quantity: 8,
    ),
    // Warehouse A — Style 1 (includes a zero-stock SKU)
    _SeedRow(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: 'JM-2026-01',
      color: '黑色',
      size: 'S',
      quantity: 12,
      note: '广州十三行 3楼A档口',
    ),
    _SeedRow(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: 'JM-2026-01',
      color: '黑色',
      size: 'M',
      quantity: 25,
    ),
    _SeedRow(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: 'JM-2026-01',
      color: '黑色',
      size: 'L',
      quantity: 18,
    ),
    _SeedRow(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: 'JM-2026-01',
      color: '白色',
      size: 'M',
      quantity: 0,
    ),
    // Warehouse B — Style 4
    _SeedRow(
      warehouseId: WarehouseIds.warehouseB,
      itemCode: 'WB-1001',
      color: '浅灰色',
      size: 'L',
      quantity: 4,
      note: '次品退货核对区',
    ),
  ];

  static const List<_SeedRow> _extremeStressRows = <_SeedRow>[
    _SeedRow(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: 'JM-STRESS-2026-SPRING-LIMITED-EDITION-DOUBLE-BREASTED-TRENCH-002',
      color: '莫兰迪雾霾蓝拼极光银灰反光压胶限量配色',
      size: '特体加长 5XL (195/120B 加宽肩线版)',
      quantity: 12345,
      note: '杭州意法服饰城9楼旗舰展厅B区902室｜超长款式备注测试：支持混批补单、核对吊牌编码与防伪水洗标、优先走顺丰冷链特快专递',
    ),
    _SeedRow(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: 'JM-STRESS-2026-SPRING-LIMITED-EDITION-DOUBLE-BREASTED-TRENCH-002',
      color: '深空曜石黑拼哑光炭灰防风复合面料色',
      size: '均码加宽版 (165-190cm 通用宽松廓形)',
      quantity: 50000,
    ),
    _SeedRow(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: 'JM-EXTREME-2026-AUTUMN-WINTER-HEAVY-WOOL-OVERCOAT-COLLECTION-99887766',
      color: '高级定制焦糖驼色拼深海藏青双面羊绒渐变色',
      size: '加肥加大特体 4XL (190/116A 定制加长袖版)',
      quantity: 98765,
      note: '广州十三行新中国大厦18楼VIP定制档口A区1808号｜加急补货备注：面料批次2026-W52需逐件核对色差、门襟走线与主唛水洗标',
    ),
    _SeedRow(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: 'JM-EXTREME-2026-AUTUMN-WINTER-HEAVY-WOOL-OVERCOAT-COLLECTION-99887766',
      color: '复古酒红拼鎏金丝绒暗纹刺绣高定联名色',
      size: '特小号加长袖 2XS (155/76A 定制修身版)',
      quantity: 0,
    ),
    _SeedRow(
      warehouseId: WarehouseIds.warehouseB,
      itemCode: 'WB-EXTREME-OVERFLOW-CHECK-RESERVE-LEDGER-2026-99999',
      color: '星耀香槟金拼珍珠米白高密提花织锦色',
      size: '超大特体 6XL (200/124C 备货专供)',
      quantity: 65432,
      note: '备用仓库极端长文本压力测试备注：用于验证窄窗口、手机竖屏与 1.3x 大字体缩放下不发生 RenderFlex 溢出与遮挡',
    ),
  ];

  static TestFixturePreset? parsePreset(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'empty':
        return TestFixturePreset.empty;
      case 'standard':
      case 'standard_seed':
      case 'standardseed':
      case 'seed':
        return TestFixturePreset.standardSeed;
      case 'extreme':
      case 'extreme_stress':
      case 'extremestress':
      case 'stress':
        return TestFixturePreset.extremeStress;
      default:
        return null;
    }
  }

  static Future<TestFixtureSeedSummary> seedPreset({
    required AppDatabase db,
    required String deviceId,
    required TestFixturePreset preset,
    Clock clock = const SystemClock(),
  }) async {
    final service = InventoryService(
      db: db,
      deviceId: deviceId,
      clock: clock,
    );

    final rows = switch (preset) {
      TestFixturePreset.empty => const <_SeedRow>[],
      TestFixturePreset.standardSeed => _standardSeedRows,
      TestFixturePreset.extremeStress => _extremeStressRows,
    };

    final seededItemCodes = <String>{};
    final seededWarehouseIds = <String>{};
    var totalQty = 0;

    for (final row in rows) {
      await service.registerStock(
        warehouseId: row.warehouseId,
        itemCode: row.itemCode,
        color: row.color,
        size: row.size,
        quantity: row.quantity,
        note: row.note,
      );
      seededWarehouseIds.add(row.warehouseId);
      seededItemCodes.add(row.itemCode);
      totalQty += row.quantity;
    }

    final warehouses = await service.listWarehouses();
    return TestFixtureSeedSummary(
      preset: preset,
      warehouseIds: warehouses.map((w) => w.id).toList(),
      styleCount: seededItemCodes.length,
      skuCount: rows.length,
      totalOnHandQuantity: totalQty,
      itemCodes: seededItemCodes.toList(),
    );
  }
}
