import 'package:drift/drift.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:uuid/uuid.dart';

class MergeResult {
  const MergeResult({
    required this.receivedCount,
  });

  final int receivedCount;
}

/// Trigger-safe, conflict-free bidirectional merge engine for LAN Sync.
///
/// Guarantees:
/// - Never executes `UPDATE` or `DELETE` on `stock_movements`.
/// - Merges `warehouses` by `(updated_at, updated_by_device_id)` LWW while
///   preserving `idx_warehouses_single_default`.
/// - Merges `styles` and `skus` by `(updated_at, updated_by_device_id)` LWW
///   with deterministic canonical-key deduplication and idempotent movement
///   migration when two devices independently create the same normalized key.
/// - Merges `stock_movements` idempotently via `INSERT OR IGNORE`.
class LanSyncMergeEngine {
  LanSyncMergeEngine({
    required this.db,
    required this.deviceId,
    Clock? clock,
  }) : _clock = clock ?? const SystemClock();

  static const String mergedParkingPrefix = '__merged__';
  static const String _migrationUuidNamespace =
      '8f3c6a2b-4d1e-4b7c-9a5e-1c2d3e4f5a6b';
  static const Uuid _uuid = Uuid();

  final AppDatabase db;
  final String deviceId;
  final Clock _clock;

  Future<SyncPayload> exportSnapshot() async {
    final warehouseRows = await db.select(db.warehouses).get();
    final styleRows = await db.select(db.styles).get();
    final skuRows = await db.select(db.skus).get();
    final movementRows = await db.select(db.stockMovements).get();

    final exportedStyles = styleRows
        .where((s) => !s.itemCodeNorm.startsWith(mergedParkingPrefix))
        .toList(growable: false);
    final exportedStyleIds = {for (final s in exportedStyles) s.id};

    final exportedSkus = skuRows
        .where(
          (k) =>
              exportedStyleIds.contains(k.styleId) &&
              !k.colorNorm.startsWith(mergedParkingPrefix),
        )
        .toList(growable: false);
    final exportedSkuIds = {for (final k in exportedSkus) k.id};

    final exportedMovements = movementRows
        .where((m) => exportedSkuIds.contains(m.skuId))
        .toList(growable: false);

    return SyncPayload(
      schemaVersion: db.schemaVersion,
      deviceId: deviceId,
      warehouses: warehouseRows.map(_toWarehouseDto).toList(growable: false),
      styles: exportedStyles.map(_toStyleDto).toList(growable: false),
      skus: exportedSkus.map(_toSkuDto).toList(growable: false),
      stockMovements:
          exportedMovements.map(_toMovementDto).toList(growable: false),
    );
  }

  Future<MergeResult> mergeIncoming(SyncPayload incoming) async {
    return db.transaction(() async {
      final now = _clock.nowUtcEpochMs();
      var receivedCount = 0;

      receivedCount += await _mergeWarehouses(incoming.warehouses);

      final styleMerge = await _mergeStyles(incoming.styles, now);
      receivedCount += styleMerge.receivedCount;

      final skuMerge = await _mergeSkus(
        incoming.skus,
        styleMerge.styleIdMap,
        now,
      );
      receivedCount += skuMerge.receivedCount;

      receivedCount += await _mergeMovements(
        incoming.stockMovements,
        skuMerge.skuIdMap,
      );

      return MergeResult(receivedCount: receivedCount);
    });
  }

  Future<int> _mergeWarehouses(List<SyncWarehouseDto> incoming) async {
    final localRows = await db.select(db.warehouses).get();
    final merged = <String, SyncWarehouseDto>{
      for (final w in localRows) w.id: _toWarehouseDto(w),
    };

    var received = 0;
    for (final remote in incoming) {
      final local = merged[remote.id];
      if (local == null) {
        merged[remote.id] = remote;
        received++;
      } else if (_isRemoteNewer(
        remote.updatedAt,
        remote.updatedByDeviceId,
        local.updatedAt,
        local.updatedByDeviceId,
      )) {
        merged[remote.id] = remote;
        received++;
      }
    }

    if (merged.isEmpty) return received;

    // Enforce >=1 active warehouse and unique single-default warehouse
    // invariants strictly among active (non-deleted) warehouses before writing.
    final activeWarehouses =
        merged.values.where((w) => w.deletedAt == null).toList();
    if (activeWarehouses.isEmpty) {
      // Concurrent cross-device soft deletes would leave zero active warehouses.
      // Deterministically revive the warehouse with lowest (sortOrder, id) and
      // bump updatedAt past the max warehouse updatedAt so the revival wins LWW
      // identically across both devices.
      final allSorted = merged.values.toList()
        ..sort((a, b) {
          final sortCmp = a.sortOrder.compareTo(b.sortOrder);
          if (sortCmp != 0) return sortCmp;
          return a.id.compareTo(b.id);
        });
      final maxUpdatedAt = merged.values
          .map((w) => w.updatedAt)
          .reduce((a, b) => a > b ? a : b);
      final candidate = allSorted.first;
      final revived = SyncWarehouseDto(
        id: candidate.id,
        name: candidate.name,
        sortOrder: candidate.sortOrder,
        isDefault: 1,
        createdAt: candidate.createdAt,
        updatedAt: maxUpdatedAt + 1,
        updatedByDeviceId: candidate.updatedByDeviceId,
        deletedAt: null,
      );
      merged[revived.id] = revived;
      activeWarehouses.add(revived);
    }

    String winningDefaultId;
    final defaults = activeWarehouses.where((w) => w.isDefault == 1).toList();
    if (defaults.isEmpty) {
      activeWarehouses.sort((a, b) {
        final sortCmp = a.sortOrder.compareTo(b.sortOrder);
        if (sortCmp != 0) return sortCmp;
        return a.id.compareTo(b.id);
      });
      winningDefaultId = activeWarehouses.first.id;
    } else if (defaults.length == 1) {
      winningDefaultId = defaults.single.id;
    } else {
      defaults.sort((a, b) {
        final cmp = _compareLww(
          b.updatedAt,
          b.updatedByDeviceId,
          a.updatedAt,
          a.updatedByDeviceId,
        );
        if (cmp != 0) return cmp;
        final sortCmp = a.sortOrder.compareTo(b.sortOrder);
        if (sortCmp != 0) return sortCmp;
        return a.id.compareTo(b.id);
      });
      winningDefaultId = defaults.first.id;
    }

    // Clear existing default flag first so partial unique index never collides.
    await db.update(db.warehouses).write(
          const WarehousesCompanion(isDefault: Value(0)),
        );

    for (final w in merged.values) {
      final isDefaultVal = w.id == winningDefaultId ? 1 : 0;
      await db.into(db.warehouses).insertOnConflictUpdate(
            WarehousesCompanion.insert(
              id: w.id,
              name: w.name,
              sortOrder: w.sortOrder,
              isDefault: Value(isDefaultVal),
              createdAt: w.createdAt,
              updatedAt: w.updatedAt,
              updatedByDeviceId: w.updatedByDeviceId,
              deletedAt: Value(w.deletedAt),
            ),
          );
    }

    return received;
  }

  Future<_StyleMergeOutput> _mergeStyles(
    List<SyncStyleDto> incoming,
    int now,
  ) async {
    final localRows = await db.select(db.styles).get();
    final localIds = {for (final s in localRows) s.id};
    final parkedLocalStyleIds = {
      for (final s in localRows)
        if (s.itemCodeNorm.startsWith(mergedParkingPrefix)) s.id,
    };
    final byId = <String, SyncStyleDto>{
      for (final s in localRows)
        if (!parkedLocalStyleIds.contains(s.id)) s.id: _toStyleDto(s),
    };

    var received = 0;
    for (final remote in incoming) {
      if (remote.itemCodeNorm.startsWith(mergedParkingPrefix)) continue;
      if (parkedLocalStyleIds.contains(remote.id)) continue;
      final local = byId[remote.id];
      if (local == null) {
        byId[remote.id] = remote;
        if (!localIds.contains(remote.id)) {
          received++;
        }
      } else if (_isRemoteNewer(
        remote.updatedAt,
        remote.updatedByDeviceId,
        local.updatedAt,
        local.updatedByDeviceId,
      )) {
        byId[remote.id] = remote;
        received++;
      }
    }

    // Group by canonical key (warehouseId, itemCodeNorm) to resolve offline duplicates.
    final byCanonicalKey = <(String, String), List<SyncStyleDto>>{};
    for (final style in byId.values) {
      final key = (style.warehouseId, style.itemCodeNorm);
      byCanonicalKey.putIfAbsent(key, () => <SyncStyleDto>[]).add(style);
    }

    final styleIdMap = <String, String>{};
    final winners = <SyncStyleDto>[];

    for (final group in byCanonicalKey.values) {
      if (group.length == 1) {
        winners.add(group.single);
        continue;
      }

      // Deterministic winner ID: earliest createdAt, tie-break smallest id.
      group.sort(_compareStyleWinner);
      final idWinner = group.first;

      // Pick latest metadata by LWW among the colliding group.
      final lwwSorted = List<SyncStyleDto>.of(group)
        ..sort(
          (a, b) => _compareLww(
            b.updatedAt,
            b.updatedByDeviceId,
            a.updatedAt,
            a.updatedByDeviceId,
          ),
        );
      final metaWinner = lwwSorted.first;

      final mergedWinner = SyncStyleDto(
        id: idWinner.id,
        warehouseId: idWinner.warehouseId,
        itemCode: metaWinner.itemCode,
        itemCodeNorm: idWinner.itemCodeNorm,
        note: metaWinner.note,
        sortOrder: metaWinner.sortOrder,
        createdAt: idWinner.createdAt,
        updatedAt: metaWinner.updatedAt,
        updatedByDeviceId: metaWinner.updatedByDeviceId,
        deletedAt: metaWinner.deletedAt,
      );
      winners.add(mergedWinner);

      for (final loser in group.skip(1)) {
        styleIdMap[loser.id] = idWinner.id;
        if (localIds.contains(loser.id)) {
          // Park the local loser before inserting winner to satisfy UNIQUE(warehouse_id, item_code_norm).
          await (db.update(db.styles)..where((t) => t.id.equals(loser.id)))
              .write(
            StylesCompanion(
              itemCodeNorm: Value('$mergedParkingPrefix${loser.id}'),
              deletedAt: Value(loser.deletedAt ?? now),
              updatedAt: Value(now),
              updatedByDeviceId: Value(deviceId),
            ),
          );
        }
      }
    }

    // Also temporarily park any existing local style whose normalized key is
    // being taken over by a different style ID in this batch (e.g., rename swap).
    for (final w in winners) {
      final conflictingLocal = await (db.select(db.styles)
            ..where(
              (t) =>
                  t.warehouseId.equals(w.warehouseId) &
                  t.itemCodeNorm.equals(w.itemCodeNorm) &
                  t.id.equals(w.id).not(),
            ))
          .get();
      for (final c in conflictingLocal) {
        await (db.update(db.styles)..where((t) => t.id.equals(c.id))).write(
          StylesCompanion(
            itemCodeNorm: Value('$mergedParkingPrefix${c.id}'),
            deletedAt: Value(c.deletedAt ?? now),
          ),
        );
      }
    }

    for (final w in winners) {
      await db.into(db.styles).insertOnConflictUpdate(
            StylesCompanion.insert(
              id: w.id,
              warehouseId: w.warehouseId,
              itemCode: w.itemCode,
              itemCodeNorm: w.itemCodeNorm,
              note: Value(w.note),
              sortOrder: Value(w.sortOrder),
              createdAt: w.createdAt,
              updatedAt: w.updatedAt,
              updatedByDeviceId: w.updatedByDeviceId,
              deletedAt: Value(w.deletedAt),
            ),
          );
    }

    return _StyleMergeOutput(
      styleIdMap: styleIdMap,
      receivedCount: received,
    );
  }

  Future<_SkuMergeOutput> _mergeSkus(
    List<SyncSkuDto> incoming,
    Map<String, String> styleIdMap,
    int now,
  ) async {
    final localRows = await db.select(db.skus).get();
    final localIds = {for (final k in localRows) k.id};
    final parkedLocalSkuIds = {
      for (final k in localRows)
        if (k.colorNorm.startsWith(mergedParkingPrefix)) k.id,
    };
    final byId = <String, SyncSkuDto>{};
    for (final k in localRows) {
      if (parkedLocalSkuIds.contains(k.id)) continue;
      final remappedStyleId = styleIdMap[k.styleId] ?? k.styleId;
      byId[k.id] = _toSkuDto(k, styleIdOverride: remappedStyleId);
    }

    var received = 0;
    for (final rawRemote in incoming) {
      if (rawRemote.colorNorm.startsWith(mergedParkingPrefix)) continue;
      if (parkedLocalSkuIds.contains(rawRemote.id)) continue;
      final remappedStyleId =
          styleIdMap[rawRemote.styleId] ?? rawRemote.styleId;
      final remote = SyncSkuDto(
        id: rawRemote.id,
        styleId: remappedStyleId,
        color: rawRemote.color,
        colorNorm: rawRemote.colorNorm,
        size: rawRemote.size,
        sizeNorm: rawRemote.sizeNorm,
        createdAt: rawRemote.createdAt,
        updatedAt: rawRemote.updatedAt,
        updatedByDeviceId: rawRemote.updatedByDeviceId,
        deletedAt: rawRemote.deletedAt,
      );
      final local = byId[remote.id];
      if (local == null) {
        byId[remote.id] = remote;
        if (!localIds.contains(remote.id)) {
          received++;
        }
      } else if (_isRemoteNewer(
        remote.updatedAt,
        remote.updatedByDeviceId,
        local.updatedAt,
        local.updatedByDeviceId,
      )) {
        byId[remote.id] = remote;
        received++;
      }
    }

    // Group by canonical key (styleId, colorNorm, sizeNorm).
    final byCanonicalKey = <(String, String, String), List<SyncSkuDto>>{};
    for (final sku in byId.values) {
      final key = (sku.styleId, sku.colorNorm, sku.sizeNorm);
      byCanonicalKey.putIfAbsent(key, () => <SyncSkuDto>[]).add(sku);
    }

    final skuIdMap = <String, String>{};
    final localLoserToWinner = <String, String>{};
    final winners = <SyncSkuDto>[];

    for (final group in byCanonicalKey.values) {
      if (group.length == 1) {
        winners.add(group.single);
        continue;
      }

      group.sort(_compareSkuWinner);
      final idWinner = group.first;

      final lwwSorted = List<SyncSkuDto>.of(group)
        ..sort(
          (a, b) => _compareLww(
            b.updatedAt,
            b.updatedByDeviceId,
            a.updatedAt,
            a.updatedByDeviceId,
          ),
        );
      final metaWinner = lwwSorted.first;

      final mergedWinner = SyncSkuDto(
        id: idWinner.id,
        styleId: idWinner.styleId,
        color: metaWinner.color,
        colorNorm: idWinner.colorNorm,
        size: metaWinner.size,
        sizeNorm: idWinner.sizeNorm,
        createdAt: idWinner.createdAt,
        updatedAt: metaWinner.updatedAt,
        updatedByDeviceId: metaWinner.updatedByDeviceId,
        deletedAt: metaWinner.deletedAt,
      );
      winners.add(mergedWinner);

      for (final loser in group.skip(1)) {
        skuIdMap[loser.id] = idWinner.id;
        if (localIds.contains(loser.id)) {
          localLoserToWinner[loser.id] = idWinner.id;
          await (db.update(db.skus)..where((t) => t.id.equals(loser.id))).write(
            SkusCompanion(
              colorNorm: Value('$mergedParkingPrefix${loser.id}'),
              sizeNorm: Value('$mergedParkingPrefix${loser.id}'),
              deletedAt: Value(loser.deletedAt ?? now),
              updatedAt: Value(now),
              updatedByDeviceId: Value(deviceId),
            ),
          );
        }
      }
    }

    for (final w in winners) {
      final conflictingLocal = await (db.select(db.skus)
            ..where(
              (t) =>
                  t.styleId.equals(w.styleId) &
                  t.colorNorm.equals(w.colorNorm) &
                  t.sizeNorm.equals(w.sizeNorm) &
                  t.id.equals(w.id).not(),
            ))
          .get();
      for (final c in conflictingLocal) {
        await (db.update(db.skus)..where((t) => t.id.equals(c.id))).write(
          SkusCompanion(
            colorNorm: Value('$mergedParkingPrefix${c.id}'),
            sizeNorm: Value('$mergedParkingPrefix${c.id}'),
            deletedAt: Value(c.deletedAt ?? now),
          ),
        );
      }
    }

    for (final w in winners) {
      await db.into(db.skus).insertOnConflictUpdate(
            SkusCompanion.insert(
              id: w.id,
              styleId: w.styleId,
              color: w.color,
              colorNorm: w.colorNorm,
              size: w.size,
              sizeNorm: w.sizeNorm,
              createdAt: w.createdAt,
              updatedAt: w.updatedAt,
              updatedByDeviceId: w.updatedByDeviceId,
              deletedAt: Value(w.deletedAt),
            ),
          );
    }

    // Append-only movement migration for local losing SKUs:
    // Never UPDATE or DELETE existing rows in stock_movements.
    for (final entry in localLoserToWinner.entries) {
      final loserSkuId = entry.key;
      final winnerSkuId = entry.value;
      final loserMovements = await (db.select(db.stockMovements)
            ..where((t) => t.skuId.equals(loserSkuId)))
          .get();
      for (final m in loserMovements) {
        final migratedId = _migrationMovementId(m.id, winnerSkuId);
        final offsetId = _offsetMovementId(m.id, winnerSkuId);
        await db.into(db.stockMovements).insert(
              StockMovementsCompanion.insert(
                id: migratedId,
                skuId: winnerSkuId,
                delta: m.delta,
                deviceId: m.deviceId,
                createdAt: m.createdAt,
              ),
              mode: InsertMode.insertOrIgnore,
            );
        await db.into(db.stockMovements).insert(
              StockMovementsCompanion.insert(
                id: offsetId,
                skuId: loserSkuId,
                delta: -m.delta,
                deviceId: deviceId,
                createdAt: m.createdAt,
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
    }

    return _SkuMergeOutput(
      skuIdMap: skuIdMap,
      receivedCount: received,
    );
  }

  Future<int> _mergeMovements(
    List<SyncStockMovementDto> incoming,
    Map<String, String> skuIdMap,
  ) async {
    final existingRows = await db.select(db.stockMovements).get();
    final existingIds = {for (final m in existingRows) m.id};
    // Load existing parked SKU IDs so movements targeting already-parked local
    // loser SKUs are never re-inserted on top of already-offset rows.
    final allSkus = await db.select(db.skus).get();
    final parkedSkuIds = {
      for (final k in allSkus)
        if (k.colorNorm.startsWith(mergedParkingPrefix)) k.id,
    };
    final validSkuIds = {
      for (final k in allSkus)
        if (!parkedSkuIds.contains(k.id)) k.id,
    };

    var received = 0;
    for (final m in incoming) {
      if (m.delta == 0) continue;
      final mappedWinnerSkuId = skuIdMap[m.skuId];
      final targetSkuId = mappedWinnerSkuId ?? m.skuId;
      final targetMovementId = mappedWinnerSkuId != null
          ? _migrationMovementId(m.id, mappedWinnerSkuId)
          : m.id;

      if (existingIds.contains(targetMovementId)) continue;
      if (!validSkuIds.contains(targetSkuId)) continue;

      await db.into(db.stockMovements).insert(
            StockMovementsCompanion.insert(
              id: targetMovementId,
              skuId: targetSkuId,
              delta: m.delta,
              deviceId: m.deviceId,
              createdAt: m.createdAt,
            ),
            mode: InsertMode.insertOrIgnore,
          );
      existingIds.add(targetMovementId);
      received++;
    }
    return received;
  }

  static String _migrationMovementId(String sourceMovementId, String winnerSkuId) {
    return _uuid.v5(
      _migrationUuidNamespace,
      'migrate:$sourceMovementId->$winnerSkuId',
    );
  }

  static String _offsetMovementId(String sourceMovementId, String winnerSkuId) {
    return _uuid.v5(
      _migrationUuidNamespace,
      'offset:$sourceMovementId->$winnerSkuId',
    );
  }

  static int _compareStyleWinner(SyncStyleDto a, SyncStyleDto b) {
    final createdCmp = a.createdAt.compareTo(b.createdAt);
    if (createdCmp != 0) return createdCmp;
    return a.id.compareTo(b.id);
  }

  static int _compareSkuWinner(SyncSkuDto a, SyncSkuDto b) {
    final createdCmp = a.createdAt.compareTo(b.createdAt);
    if (createdCmp != 0) return createdCmp;
    return a.id.compareTo(b.id);
  }

  static bool _isRemoteNewer(
    int remoteUpdatedAt,
    String remoteDeviceId,
    int localUpdatedAt,
    String localDeviceId,
  ) {
    return _compareLww(
          remoteUpdatedAt,
          remoteDeviceId,
          localUpdatedAt,
          localDeviceId,
        ) >
        0;
  }

  static int _compareLww(
    int aUpdatedAt,
    String aDeviceId,
    int bUpdatedAt,
    String bDeviceId,
  ) {
    final timeCmp = aUpdatedAt.compareTo(bUpdatedAt);
    if (timeCmp != 0) return timeCmp;
    return aDeviceId.compareTo(bDeviceId);
  }

  static SyncWarehouseDto _toWarehouseDto(Warehouse w) {
    return SyncWarehouseDto(
      id: w.id,
      name: w.name,
      sortOrder: w.sortOrder,
      isDefault: w.isDefault,
      createdAt: w.createdAt,
      updatedAt: w.updatedAt,
      updatedByDeviceId: w.updatedByDeviceId,
      deletedAt: w.deletedAt,
    );
  }

  static SyncStyleDto _toStyleDto(Style s) {
    return SyncStyleDto(
      id: s.id,
      warehouseId: s.warehouseId,
      itemCode: s.itemCode,
      itemCodeNorm: s.itemCodeNorm,
      note: s.note,
      sortOrder: s.sortOrder,
      createdAt: s.createdAt,
      updatedAt: s.updatedAt,
      updatedByDeviceId: s.updatedByDeviceId,
      deletedAt: s.deletedAt,
    );
  }

  static SyncSkuDto _toSkuDto(SkusData k, {String? styleIdOverride}) {
    return SyncSkuDto(
      id: k.id,
      styleId: styleIdOverride ?? k.styleId,
      color: k.color,
      colorNorm: k.colorNorm,
      size: k.size,
      sizeNorm: k.sizeNorm,
      createdAt: k.createdAt,
      updatedAt: k.updatedAt,
      updatedByDeviceId: k.updatedByDeviceId,
      deletedAt: k.deletedAt,
    );
  }

  static SyncStockMovementDto _toMovementDto(StockMovement m) {
    return SyncStockMovementDto(
      id: m.id,
      skuId: m.skuId,
      delta: m.delta,
      deviceId: m.deviceId,
      createdAt: m.createdAt,
    );
  }
}

class _StyleMergeOutput {
  const _StyleMergeOutput({
    required this.styleIdMap,
    required this.receivedCount,
  });

  final Map<String, String> styleIdMap;
  final int receivedCount;
}

class _SkuMergeOutput {
  const _SkuMergeOutput({
    required this.skuIdMap,
    required this.receivedCount,
  });

  final Map<String, String> skuIdMap;
  final int receivedCount;
}
