import 'package:drift/drift.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/inventory/dimension_normalizer.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_exceptions.dart';
import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';
import 'package:jiumi_inventory/domain/inventory/natural_sorter.dart';
import 'package:jiumi_inventory/domain/inventory/size_sorter.dart';
import 'package:uuid/data.dart';
import 'package:uuid/uuid.dart';

/// Application service managing minimalist stock registration, auto-merging,
/// history suggestions, catalog editing, soft deletion, and Warehouse settings.
class InventoryService {
  InventoryService({
    required this._db,
    required this._deviceId,
    Clock? clock,
    Uuid? uuid,
    this._onDataMutated,
  })  : _clock = clock ?? const SystemClock(),
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final String _deviceId;
  final Clock _clock;
  final Uuid _uuid;
  final void Function()? _onDataMutated;

  String _nextUuidV7(int nowUtcEpochMs) {
    return _uuid.v7(config: V7Options(nowUtcEpochMs, null));
  }

  /// Registers a SKU entry in [warehouseId].
  ///
  /// - If no Style with the normalized [itemCode] exists in [warehouseId], a
  ///   new Style is created.
  /// - If a Style already exists in [warehouseId], it is reused (and restored
  ///   if it had been soft-deleted). Passing `note == null` preserves the
  ///   existing Style note; passing a non-null string updates it (blank clears
  ///   it to `null`).
  /// - If an active SKU with the normalized `(color, size)` already exists
  ///   under the Style, [quantity] is accumulated onto its On-Hand Quantity.
  /// - If a matching SKU was soft-deleted, it is restored with its On-Hand
  ///   Quantity reset to [quantity] via a single append-only delta movement.
  Future<RegisterStockResult> registerStock({
    required String warehouseId,
    required String itemCode,
    required String color,
    required String size,
    required int quantity,
    String? note,
  }) async {
    final normItemCode = DimensionNormalizer.normalizeItemCode(itemCode);
    if (normItemCode.isEmpty) {
      throw const InventoryValidationException(
        InventoryErrorCode.itemCodeRequired,
      );
    }

    final normColor = DimensionNormalizer.normalizeColor(color);
    if (normColor.isEmpty) {
      throw const InventoryValidationException(
        InventoryErrorCode.colorRequired,
      );
    }

    final normSize = DimensionNormalizer.normalizeSize(size);
    if (normSize.isEmpty) {
      throw const InventoryValidationException(
        InventoryErrorCode.sizeRequired,
      );
    }

    if (quantity < 0) {
      throw const InventoryValidationException(
        InventoryErrorCode.negativeQuantity,
      );
    }

    final now = _clock.nowUtcEpochMs();

    final result = await _db.transaction(() async {
      final warehouse = await (_db.select(_db.warehouses)
            ..where((t) => t.id.equals(warehouseId) & t.deletedAt.isNull()))
          .getSingleOrNull();
      if (warehouse == null) {
        throw const InventoryNotFoundException(
          InventoryErrorCode.warehouseNotFound,
        );
      }

      // 1. Find or create/restore Style in this warehouse.
      final existingStyle = await (_db.select(_db.styles)
            ..where(
              (t) =>
                  t.warehouseId.equals(warehouseId) &
                  t.itemCodeNorm.equals(normItemCode.norm),
            ))
          .getSingleOrNull();

      late final String styleId;
      late final String resolvedItemCode;
      late final String? resolvedNote;
      var wasStyleCreated = false;
      var wasStyleRestored = false;

      if (existingStyle == null) {
        styleId = _nextUuidV7(now);
        resolvedItemCode = normItemCode.display;
        resolvedNote = DimensionNormalizer.normalizeNote(note);
        wasStyleCreated = true;
        final topSortOrder = await _nextTopSortOrder(warehouseId);

        await _db.into(_db.styles).insert(
              StylesCompanion.insert(
                id: styleId,
                warehouseId: warehouseId,
                itemCode: resolvedItemCode,
                itemCodeNorm: normItemCode.norm,
                note: Value(resolvedNote),
                sortOrder: Value(topSortOrder),
                createdAt: now,
                updatedAt: now,
                updatedByDeviceId: _deviceId,
              ),
            );
      } else {
        styleId = existingStyle.id;
        wasStyleRestored = existingStyle.deletedAt != null;
        resolvedItemCode = wasStyleRestored
            ? normItemCode.display
            : existingStyle.itemCode;
        resolvedNote = note != null
            ? DimensionNormalizer.normalizeNote(note)
            : (wasStyleRestored ? null : existingStyle.note);
        final restoredSortOrder = wasStyleRestored
            ? Value(await _nextTopSortOrder(warehouseId))
            : const Value<int>.absent();

        await (_db.update(_db.styles)..where((t) => t.id.equals(styleId)))
            .write(
          StylesCompanion(
            itemCode: Value(resolvedItemCode),
            note: Value(resolvedNote),
            sortOrder: restoredSortOrder,
            updatedAt: Value(now),
            updatedByDeviceId: Value(_deviceId),
            deletedAt: const Value(null),
          ),
        );
      }

      // 2. Find or create/restore SKU under this Style.
      final existingSku = await (_db.select(_db.skus)
            ..where(
              (t) =>
                  t.styleId.equals(styleId) &
                  t.colorNorm.equals(normColor.norm) &
                  t.sizeNorm.equals(normSize.norm),
            ))
          .getSingleOrNull();

      late final String skuId;
      late final String resolvedColor;
      late final String resolvedSize;
      late final int delta;
      late final int resultingQty;
      var wasSkuCreated = false;
      var wasSkuMerged = false;
      var wasSkuRestored = false;

      if (existingSku == null) {
        skuId = _nextUuidV7(now);
        resolvedColor = normColor.display;
        resolvedSize = normSize.display;
        wasSkuCreated = true;
        delta = quantity;
        resultingQty = quantity;

        await _db.into(_db.skus).insert(
              SkusCompanion.insert(
                id: skuId,
                styleId: styleId,
                color: resolvedColor,
                colorNorm: normColor.norm,
                size: resolvedSize,
                sizeNorm: normSize.norm,
                createdAt: now,
                updatedAt: now,
                updatedByDeviceId: _deviceId,
              ),
            );
      } else {
        skuId = existingSku.id;
        final currentQty = await _getSkuOnHandQuantity(skuId);

        if (existingSku.deletedAt != null) {
          wasSkuRestored = true;
          resolvedColor = normColor.display;
          resolvedSize = normSize.display;
          delta = quantity - currentQty;
          resultingQty = quantity;
        } else {
          wasSkuMerged = true;
          resolvedColor = existingSku.color;
          resolvedSize = existingSku.size;
          delta = quantity;
          resultingQty = currentQty + quantity;
        }

        await (_db.update(_db.skus)..where((t) => t.id.equals(skuId))).write(
          SkusCompanion(
            color: Value(resolvedColor),
            size: Value(resolvedSize),
            updatedAt: Value(now),
            updatedByDeviceId: Value(_deviceId),
            deletedAt: const Value(null),
          ),
        );
      }

      // 3. Append non-zero delta to stock_movements.
      if (delta != 0) {
        await _db.into(_db.stockMovements).insert(
              StockMovementsCompanion.insert(
                id: _nextUuidV7(now),
                skuId: skuId,
                delta: delta,
                deviceId: _deviceId,
                createdAt: now,
              ),
            );
      }

      return RegisterStockResult(
        warehouseId: warehouseId,
        styleId: styleId,
        skuId: skuId,
        itemCode: resolvedItemCode,
        color: resolvedColor,
        size: resolvedSize,
        note: resolvedNote,
        onHandQuantity: resultingQty,
        delta: delta,
        wasStyleCreated: wasStyleCreated,
        wasStyleRestored: wasStyleRestored,
        wasSkuCreated: wasSkuCreated,
        wasSkuMerged: wasSkuMerged,
        wasSkuRestored: wasSkuRestored,
      );
    });
    _onDataMutated?.call();
    return result;
  }

  /// Sets an active SKU's On-Hand Quantity directly to [targetQuantity] (>= 0).
  ///
  /// Computes `delta = targetQuantity - currentQty` and appends a single
  /// immutable `stock_movements` row only when `delta != 0`. Setting quantity
  /// to `0` keeps the SKU active under its Style.
  Future<SkuQuantityChangeResult> setSkuQuantity({
    required String skuId,
    required int targetQuantity,
  }) async {
    if (targetQuantity < 0) {
      throw const InventoryValidationException(
        InventoryErrorCode.negativeQuantity,
      );
    }

    return _updateSkuQuantity(skuId, (_) => targetQuantity);
  }

  /// Adjusts an active SKU's On-Hand Quantity by [step] (typically `+1` or `-1`).
  ///
  /// Decrements floor at `0` so inline `−` clicks never drive quantity negative;
  /// if the SKU is already `<= 0` (e.g. `0` or negative after offline sync),
  /// negative steps are a no-op and write no `stock_movements` row.
  Future<SkuQuantityChangeResult> stepSkuQuantity({
    required String skuId,
    required int step,
  }) {
    return _updateSkuQuantity(skuId, (currentQty) {
      if (step < 0) {
        if (currentQty <= 0) {
          return currentQty;
        }
        final candidate = currentQty + step;
        return candidate < 0 ? 0 : candidate;
      }
      return currentQty + step;
    });
  }

  Future<SkuQuantityChangeResult> _updateSkuQuantity(
    String skuId,
    int Function(int currentQty) computeTarget,
  ) async {
    final now = _clock.nowUtcEpochMs();

    final result = await _db.transaction(() async {
      await _requireActiveSkuWithActiveStyle(skuId);
      final currentQty = await _getSkuOnHandQuantity(skuId);
      final targetQuantity = computeTarget(currentQty);
      final delta = targetQuantity - currentQty;

      if (delta != 0) {
        await _db.into(_db.stockMovements).insert(
              StockMovementsCompanion.insert(
                id: _nextUuidV7(now),
                skuId: skuId,
                delta: delta,
                deviceId: _deviceId,
                createdAt: now,
              ),
            );
      }

      return SkuQuantityChangeResult(
        skuId: skuId,
        previousQuantity: currentQty,
        onHandQuantity: targetQuantity,
        delta: delta,
        movementRecorded: delta != 0,
      );
    });
    if (result.movementRecorded) {
      _onDataMutated?.call();
    }
    return result;
  }

  Future<SkusData> _requireActiveSkuWithActiveStyle(String skuId) async {
    final existing = await (_db.select(_db.skus)
          ..where((t) => t.id.equals(skuId) & t.deletedAt.isNull()))
        .getSingleOrNull();
    if (existing == null) {
      throw const InventoryNotFoundException(InventoryErrorCode.skuNotFound);
    }

    final parentStyle = await (_db.select(_db.styles)
          ..where(
            (t) => t.id.equals(existing.styleId) & t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (parentStyle == null) {
      throw const InventoryNotFoundException(
        InventoryErrorCode.skuParentStyleNotFound,
      );
    }

    return existing;
  }

  /// Returns an active Style and its sorted active SKUs with On-Hand Quantities,
  /// or `null` if not found or soft-deleted.
  Future<StyleDetail?> getStyleDetail(String styleId) async {
    final style = await (_db.select(_db.styles)
          ..where((t) => t.id.equals(styleId) & t.deletedAt.isNull()))
        .getSingleOrNull();
    if (style == null) return null;

    final skus = await _loadActiveSkusWithQuantities(style.id);
    final total = skus.fold<int>(0, (sum, item) => sum + item.onHandQuantity);
    return StyleDetail(style: style, skus: skus, totalQuantity: total);
  }

  /// Lists active Styles and SKUs in [warehouseId] aggregated with On-Hand
  /// Quantities, ordered by total quantity descending (ties broken by Item Code
  /// natural order) and SKUs ordered by Color natural order then Size natural
  /// order.
  ///
  /// When [query] is provided, performs space-tokenized cross-field AND search
  /// across Style `itemCode`, Style `note`, SKU `color`, and SKU `size`.
  Future<List<StyleDetail>> listWarehouseInventory({
    required String warehouseId,
    String query = '',
  }) async {
    final styles = await (_db.select(_db.styles)
          ..where(
            (t) => t.warehouseId.equals(warehouseId) & t.deletedAt.isNull(),
          ))
        .get();
    if (styles.isEmpty) return const [];

    final skuRows = await _db.customSelect(
      '''
      SELECT
        s.id,
        s.style_id,
        s.color,
        s.color_norm,
        s.size,
        s.size_norm,
        s.created_at,
        s.updated_at,
        s.updated_by_device_id,
        s.deleted_at,
        COALESCE(SUM(m.delta), 0) AS qty
      FROM skus s
      INNER JOIN styles st ON st.id = s.style_id
      LEFT JOIN stock_movements m ON m.sku_id = s.id
      WHERE st.warehouse_id = ? AND st.deleted_at IS NULL AND s.deleted_at IS NULL
      GROUP BY s.id
      ''',
      variables: [Variable.withString(warehouseId)],
      readsFrom: {_db.styles, _db.skus, _db.stockMovements},
    ).get();

    final skusByStyle = <String, List<SkuWithQuantity>>{};
    for (final row in skuRows) {
      final skuEntry = _mapSkuWithQuantityRow(row);
      skusByStyle.putIfAbsent(skuEntry.sku.styleId, () => []).add(skuEntry);
    }

    final normalizedQuery = DimensionNormalizer.normalizeQueryToken(query);
    final tokens = normalizedQuery.isEmpty
        ? const <String>[]
        : normalizedQuery.split(' ');

    final details = <StyleDetail>[];
    for (final style in styles) {
      final allSkus = skusByStyle[style.id] ?? <SkuWithQuantity>[];
      late final List<SkuWithQuantity> matchedSkus;

      if (tokens.isEmpty) {
        matchedSkus = List<SkuWithQuantity>.of(allSkus);
      } else {
        final noteNorm = style.note == null
            ? ''
            : DimensionNormalizer.normalizeQueryToken(style.note!);
        final remainingTokens = tokens
            .where(
              (token) =>
                  !style.itemCodeNorm.contains(token) &&
                  !noteNorm.contains(token),
            )
            .toList();

        if (remainingTokens.isEmpty) {
          matchedSkus = List<SkuWithQuantity>.of(allSkus);
        } else {
          matchedSkus = allSkus.where((skuEntry) {
            return remainingTokens.every(
              (token) =>
                  skuEntry.sku.colorNorm.contains(token) ||
                  skuEntry.sku.sizeNorm.contains(token),
            );
          }).toList();
          if (matchedSkus.isEmpty) continue;
        }
      }

      _sortSkusNaturally(matchedSkus);
      final total = matchedSkus.fold<int>(
        0,
        (sum, skuEntry) => sum + skuEntry.onHandQuantity,
      );
      details.add(
        StyleDetail(style: style, skus: matchedSkus, totalQuantity: total),
      );
    }

    details.sort((a, b) => _compareStyles(a.style, b.style));

    return details;
  }

  /// Moves the active Style at [oldIndex] to final 0-based [newIndex] within
  /// [warehouseId].
  ///
  /// Uses spaced integer midpoint insertion (`(prev + next) ~/ 2`) so dragging
  /// a single Style updates only that Style's row when adjacent spacing > 1,
  /// falling back to a transactional 1000-step rebalance of the Warehouse only
  /// when adjacent spacing <= 1.
  Future<void> reorderStyles({
    required String warehouseId,
    required int oldIndex,
    required int newIndex,
  }) async {
    if (oldIndex == newIndex) return;

    final now = _clock.nowUtcEpochMs();
    final didMutate = await _db.transaction(() async {
      final styles = await (_db.select(_db.styles)
            ..where(
              (t) => t.warehouseId.equals(warehouseId) & t.deletedAt.isNull(),
            ))
          .get();
      if (styles.length <= 1 ||
          oldIndex < 0 ||
          oldIndex >= styles.length ||
          newIndex < 0 ||
          newIndex >= styles.length) {
        return false;
      }

      styles.sort(_compareStyles);
      final moved = styles.removeAt(oldIndex);
      styles.insert(newIndex, moved);

      int? singleTargetSortOrder;
      if (newIndex == 0) {
        singleTargetSortOrder =
            styles[1].sortOrder - AppDatabase.styleSortOrderStep;
      } else if (newIndex == styles.length - 1) {
        singleTargetSortOrder =
            styles[styles.length - 2].sortOrder + AppDatabase.styleSortOrderStep;
      } else {
        final prevSort = styles[newIndex - 1].sortOrder;
        final nextSort = styles[newIndex + 1].sortOrder;
        final gap = nextSort - prevSort;
        if (gap > 1) {
          singleTargetSortOrder = prevSort + (gap ~/ 2);
        }
      }

      if (singleTargetSortOrder != null) {
        await (_db.update(_db.styles)..where((t) => t.id.equals(moved.id)))
            .write(
          StylesCompanion(
            sortOrder: Value(singleTargetSortOrder),
            updatedAt: Value(now),
            updatedByDeviceId: Value(_deviceId),
          ),
        );
      } else {
        for (var i = 0; i < styles.length; i++) {
          await (_db.update(_db.styles)
                ..where((t) => t.id.equals(styles[i].id)))
              .write(
            StylesCompanion(
              sortOrder: Value(i * AppDatabase.styleSortOrderStep),
              updatedAt: Value(now),
              updatedByDeviceId: Value(_deviceId),
            ),
          );
        }
      }
      return true;
    });

    if (didMutate) {
      _onDataMutated?.call();
    }
  }

  /// Lists all active Styles in [warehouseId] with their sorted active SKUs.
  Future<List<StyleDetail>> listActiveStyles(String warehouseId) {
    return listWarehouseInventory(warehouseId: warehouseId);
  }

  /// Finds an active Style in [warehouseId] matching the normalized [itemCode].
  Future<Style?> findStyleByItemCode({
    required String warehouseId,
    required String itemCode,
  }) async {
    final norm = DimensionNormalizer.normalizeItemCode(itemCode);
    if (norm.isEmpty) return null;

    return (_db.select(_db.styles)
          ..where(
            (t) =>
                t.warehouseId.equals(warehouseId) &
                t.itemCodeNorm.equals(norm.norm) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
  }

  /// Returns active linked Color and Size stock summaries for `(warehouseId, itemCode)`,
  /// or `null` when no active Style matches in [warehouseId].
  ///
  /// Excludes Soft-Deleted Styles and SKUs while preserving zero-stock active SKUs.
  Future<LinkedStyleStock?> getLinkedStyleStock({
    required String warehouseId,
    required String itemCode,
  }) async {
    final style = await findStyleByItemCode(
      warehouseId: warehouseId,
      itemCode: itemCode,
    );
    if (style == null) return null;

    final skus = await _loadActiveSkusWithQuantities(style.id);

    final colorDisplayByNorm = <String, String>{};
    final sizesByColorNorm = <String, List<LinkedSizeEntry>>{};
    final totalByColorNorm = <String, int>{};
    var totalOnHand = 0;

    for (final entry in skus) {
      final sku = entry.sku;
      final colorNorm = sku.colorNorm;
      colorDisplayByNorm.putIfAbsent(colorNorm, () => sku.color);
      sizesByColorNorm.putIfAbsent(colorNorm, () => []).add(
        LinkedSizeEntry(
          size: sku.size,
          sizeNorm: sku.sizeNorm,
          onHandQuantity: entry.onHandQuantity,
        ),
      );
      totalByColorNorm[colorNorm] =
          (totalByColorNorm[colorNorm] ?? 0) + entry.onHandQuantity;
      totalOnHand += entry.onHandQuantity;
    }

    final colors = <LinkedColorSummary>[];
    final unmodifiableSizesByColor = <String, List<LinkedSizeEntry>>{};
    for (final mapEntry in sizesByColorNorm.entries) {
      final colorNorm = mapEntry.key;
      final sizeEntries = List<LinkedSizeEntry>.unmodifiable(mapEntry.value);
      unmodifiableSizesByColor[colorNorm] = sizeEntries;

      final uniqueSizes = <String>[];
      final seenSizes = <String>{};
      for (final sizeEntry in sizeEntries) {
        if (seenSizes.add(sizeEntry.size)) {
          uniqueSizes.add(sizeEntry.size);
        }
      }

      colors.add(
        LinkedColorSummary(
          color: colorDisplayByNorm[colorNorm]!,
          colorNorm: colorNorm,
          sizes: List<String>.unmodifiable(uniqueSizes),
          totalOnHandQuantity: totalByColorNorm[colorNorm] ?? 0,
        ),
      );
    }

    return LinkedStyleStock(
      styleId: style.id,
      itemCode: style.itemCode,
      note: style.note,
      totalSkuCount: skus.length,
      totalOnHandQuantity: totalOnHand,
      colors: List<LinkedColorSummary>.unmodifiable(colors),
      sizesByColorNorm: Map<String, List<LinkedSizeEntry>>.unmodifiable(
        unmodifiableSizesByColor,
      ),
    );
  }

  /// Returns natural-sorted existing active Sizes and On-Hand Quantities for
  /// `(warehouseId, itemCode, color)`, or an empty list if none exist.
  Future<List<LinkedSizeEntry>> listLinkedSizesForColor({
    required String warehouseId,
    required String itemCode,
    required String color,
  }) async {
    final linked = await getLinkedStyleStock(
      warehouseId: warehouseId,
      itemCode: itemCode,
    );
    if (linked == null) return const [];
    return linked.sizesForColor(color);
  }

  /// Suggests recently used Item Codes in [warehouseId] (newest first).
  Future<List<StyleSuggestion>> suggestItemCodes({
    required String warehouseId,
    String query = '',
    int limit = 20,
  }) async {
    final normQuery = DimensionNormalizer.normalizeQueryToken(query);
    final styles = await (_db.select(_db.styles)
          ..where(
            (t) => t.warehouseId.equals(warehouseId) & t.deletedAt.isNull(),
          )
          ..orderBy([
            (t) => OrderingTerm.desc(t.updatedAt),
            (t) => OrderingTerm.asc(t.itemCodeNorm),
          ]))
        .get();

    final filtered = normQuery.isEmpty
        ? styles
        : styles.where((s) => s.itemCodeNorm.contains(normQuery));

    return filtered
        .take(limit)
        .map(
          (s) => StyleSuggestion(
            styleId: s.id,
            itemCode: s.itemCode,
            note: s.note,
          ),
        )
        .toList();
  }

  /// Suggests recently used Colors in [warehouseId] (newest first).
  Future<List<String>> suggestColors({
    required String warehouseId,
    String query = '',
    int limit = 20,
  }) {
    return _suggestSkuDimension(
      warehouseId: warehouseId,
      column: _SkuDimensionColumn.color,
      query: query,
      limit: limit,
    );
  }

  /// Suggests recently used Sizes in [warehouseId] (newest first).
  Future<List<String>> suggestSizes({
    required String warehouseId,
    String query = '',
    int limit = 20,
  }) {
    return _suggestSkuDimension(
      warehouseId: warehouseId,
      column: _SkuDimensionColumn.size,
      query: query,
      limit: limit,
    );
  }

  Future<List<String>> _suggestSkuDimension({
    required String warehouseId,
    required _SkuDimensionColumn column,
    required String query,
    required int limit,
  }) async {
    final normQuery = DimensionNormalizer.normalizeQueryToken(query);
    final valueCol = column.displayColumn;
    final normCol = column.normColumn;

    final rows = await _db.customSelect(
      '''
      SELECT s.$valueCol AS display_val, s.$normCol AS norm_val, MAX(s.updated_at) AS last_used
      FROM skus s
      INNER JOIN styles st ON st.id = s.style_id
      WHERE st.warehouse_id = ? AND st.deleted_at IS NULL AND s.deleted_at IS NULL
      GROUP BY s.$normCol
      ORDER BY last_used DESC, s.$normCol ASC
      ''',
      variables: [Variable.withString(warehouseId)],
      readsFrom: {_db.skus, _db.styles},
    ).get();

    final filtered = normQuery.isEmpty
        ? rows
        : rows.where((r) => r.read<String>('norm_val').contains(normQuery));

    return filtered
        .take(limit)
        .map((r) => r.read<String>('display_val'))
        .toList();
  }

  /// Updates an active Style's Item Code and/or note.
  ///
  /// Passing `note == null` preserves the existing note; passing an empty or
  /// whitespace-only string clears it to `null`.
  Future<Style> updateStyle({
    required String styleId,
    String? itemCode,
    String? note,
  }) async {
    final now = _clock.nowUtcEpochMs();

    final result = await _db.transaction(() async {
      final existing = await (_db.select(_db.styles)
            ..where((t) => t.id.equals(styleId) & t.deletedAt.isNull()))
          .getSingleOrNull();
      if (existing == null) {
        throw const InventoryNotFoundException(
          InventoryErrorCode.styleNotFound,
        );
      }

      var newItemCode = existing.itemCode;
      var newItemCodeNorm = existing.itemCodeNorm;

      if (itemCode != null) {
        final norm = DimensionNormalizer.normalizeItemCode(itemCode);
        if (norm.isEmpty) {
          throw const InventoryValidationException(
            InventoryErrorCode.itemCodeRequired,
          );
        }
        final conflict = await (_db.select(_db.styles)
              ..where(
                (t) =>
                    t.warehouseId.equals(existing.warehouseId) &
                    t.itemCodeNorm.equals(norm.norm) &
                    t.id.equals(styleId).not(),
              ))
            .getSingleOrNull();
        if (conflict != null) {
          if (conflict.deletedAt != null) {
            throw InventoryConflictException(
              InventoryErrorCode.styleDeletedConflict,
              itemCode: norm.display,
            );
          }
          throw InventoryConflictException(
            InventoryErrorCode.styleAlreadyExists,
            itemCode: norm.display,
          );
        }
        newItemCode = norm.display;
        newItemCodeNorm = norm.norm;
      }

      final newNote = note != null
          ? DimensionNormalizer.normalizeNote(note)
          : existing.note;

      await (_db.update(_db.styles)..where((t) => t.id.equals(styleId))).write(
        StylesCompanion(
          itemCode: Value(newItemCode),
          itemCodeNorm: Value(newItemCodeNorm),
          note: Value(newNote),
          updatedAt: Value(now),
          updatedByDeviceId: Value(_deviceId),
        ),
      );

      return (_db.select(_db.styles)..where((t) => t.id.equals(styleId)))
          .getSingle();
    });
    _onDataMutated?.call();
    return result;
  }

  /// Updates an active SKU's Color and/or Size, blocking same-style duplicates.
  Future<SkusData> updateSku({
    required String skuId,
    String? color,
    String? size,
  }) async {
    final now = _clock.nowUtcEpochMs();

    final result = await _db.transaction(() async {
      final existing = await _requireActiveSkuWithActiveStyle(skuId);

      var newColor = existing.color;
      var newColorNorm = existing.colorNorm;
      if (color != null) {
        final normColor = DimensionNormalizer.normalizeColor(color);
        if (normColor.isEmpty) {
          throw const InventoryValidationException(
            InventoryErrorCode.colorRequired,
          );
        }
        newColor = normColor.display;
        newColorNorm = normColor.norm;
      }

      var newSize = existing.size;
      var newSizeNorm = existing.sizeNorm;
      if (size != null) {
        final normSize = DimensionNormalizer.normalizeSize(size);
        if (normSize.isEmpty) {
          throw const InventoryValidationException(
            InventoryErrorCode.sizeRequired,
          );
        }
        newSize = normSize.display;
        newSizeNorm = normSize.norm;
      }

      final conflict = await (_db.select(_db.skus)
            ..where(
              (t) =>
                  t.styleId.equals(existing.styleId) &
                  t.colorNorm.equals(newColorNorm) &
                  t.sizeNorm.equals(newSizeNorm) &
                  t.id.equals(skuId).not(),
            ))
          .getSingleOrNull();
      if (conflict != null) {
        if (conflict.deletedAt != null) {
          throw InventoryConflictException(
            InventoryErrorCode.skuDeletedConflict,
            color: newColor,
            size: newSize,
          );
        }
        throw InventoryConflictException(
          InventoryErrorCode.skuAlreadyExists,
          color: newColor,
          size: newSize,
        );
      }

      await (_db.update(_db.skus)..where((t) => t.id.equals(skuId))).write(
        SkusCompanion(
          color: Value(newColor),
          colorNorm: Value(newColorNorm),
          size: Value(newSize),
          sizeNorm: Value(newSizeNorm),
          updatedAt: Value(now),
          updatedByDeviceId: Value(_deviceId),
        ),
      );

      return (_db.select(_db.skus)..where((t) => t.id.equals(skuId)))
          .getSingle();
    });
    _onDataMutated?.call();
    return result;
  }

  /// Soft-deletes a single SKU by stamping `deleted_at` (preserving append-only
  /// `stock_movements` for LAN Sync).
  Future<void> softDeleteSku(String skuId) async {
    final now = _clock.nowUtcEpochMs();

    var mutated = false;
    await _db.transaction(() async {
      final existing = await (_db.select(_db.skus)
            ..where((t) => t.id.equals(skuId)))
          .getSingleOrNull();
      if (existing == null) {
        throw const InventoryNotFoundException(InventoryErrorCode.skuNotFound);
      }
      if (existing.deletedAt != null) return;

      await (_db.update(_db.skus)..where((t) => t.id.equals(skuId))).write(
        SkusCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          updatedByDeviceId: Value(_deviceId),
        ),
      );
      mutated = true;
    });
    if (mutated) {
      _onDataMutated?.call();
    }
  }

  /// Soft-deletes a Style and all of its active SKUs by stamping `deleted_at`.
  Future<void> softDeleteStyle(String styleId) async {
    final now = _clock.nowUtcEpochMs();

    await _db.transaction(() async {
      final existing = await (_db.select(_db.styles)
            ..where((t) => t.id.equals(styleId)))
          .getSingleOrNull();
      if (existing == null) {
        throw const InventoryNotFoundException(
          InventoryErrorCode.styleNotFound,
        );
      }

      if (existing.deletedAt == null) {
        await (_db.update(_db.styles)..where((t) => t.id.equals(styleId)))
            .write(
          StylesCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
            updatedByDeviceId: Value(_deviceId),
          ),
        );
      }

      await (_db.update(_db.skus)
            ..where(
              (t) => t.styleId.equals(styleId) & t.deletedAt.isNull(),
            ))
          .write(
        SkusCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          updatedByDeviceId: Value(_deviceId),
        ),
      );
    });
    _onDataMutated?.call();
  }

  /// Lists all Warehouses ordered by `sort_order`.
  Future<List<Warehouse>> listWarehouses() {
    return _db.listWarehouses();
  }

  /// Creates a new isolated Warehouse with a UUID v7 ID and the next sort order.
  ///
  /// Blocks blank names and duplicate active Warehouse names (case-insensitive).
  Future<Warehouse> createWarehouse({required String name}) async {
    final norm = DimensionNormalizer.normalizeWarehouseName(name);
    if (norm.isEmpty) {
      throw const InventoryValidationException(
        InventoryErrorCode.warehouseNameRequired,
      );
    }

    final now = _clock.nowUtcEpochMs();

    final result = await _db.transaction(() async {
      final all = await _db.listWarehouses();
      final duplicate = all.any(
        (w) =>
            DimensionNormalizer.normalizeWarehouseName(w.name).norm ==
            norm.norm,
      );
      if (duplicate) {
        throw InventoryConflictException(
          InventoryErrorCode.warehouseNameConflict,
          warehouseName: norm.display,
        );
      }

      var maxSortOrder = -1;
      for (final w in all) {
        if (w.sortOrder > maxSortOrder) {
          maxSortOrder = w.sortOrder;
        }
      }
      final nextSortOrder = maxSortOrder + 1;
      final warehouseId = _nextUuidV7(now);

      await _db.into(_db.warehouses).insert(
            WarehousesCompanion.insert(
              id: warehouseId,
              name: norm.display,
              isDefault: const Value(0),
              sortOrder: nextSortOrder,
              createdAt: now,
              updatedAt: now,
              updatedByDeviceId: _deviceId,
            ),
          );

      return (_db.select(_db.warehouses)
            ..where((t) => t.id.equals(warehouseId)))
          .getSingle();
    });
    _onDataMutated?.call();
    return result;
  }

  /// Returns the current Default Warehouse.
  Future<Warehouse> getDefaultWarehouse() async {
    final warehouse = await (_db.select(_db.warehouses)
          ..where((t) => t.isDefault.equals(1) & t.deletedAt.isNull()))
        .getSingleOrNull();
    if (warehouse == null) {
      throw const InventoryNotFoundException(
        InventoryErrorCode.defaultWarehouseNotFound,
      );
    }
    return warehouse;
  }

  /// Renames an existing Warehouse, blocking duplicate names across Warehouses.
  Future<Warehouse> renameWarehouse({
    required String warehouseId,
    required String name,
  }) async {
    final norm = DimensionNormalizer.normalizeWarehouseName(name);
    if (norm.isEmpty) {
      throw const InventoryValidationException(
        InventoryErrorCode.warehouseNameRequired,
      );
    }

    final now = _clock.nowUtcEpochMs();

    final result = await _db.transaction(() async {
      final all = await _db.listWarehouses();
      final target = all.where((w) => w.id == warehouseId).firstOrNull;
      if (target == null) {
        throw const InventoryNotFoundException(
          InventoryErrorCode.warehouseNotFound,
        );
      }

      final duplicate = all.any(
        (w) =>
            w.id != warehouseId &&
            DimensionNormalizer.normalizeWarehouseName(w.name).norm ==
                norm.norm,
      );
      if (duplicate) {
        throw InventoryConflictException(
          InventoryErrorCode.warehouseNameConflict,
          warehouseName: norm.display,
        );
      }

      await (_db.update(_db.warehouses)
            ..where((t) => t.id.equals(warehouseId)))
          .write(
        WarehousesCompanion(
          name: Value(norm.display),
          updatedAt: Value(now),
          updatedByDeviceId: Value(_deviceId),
        ),
      );

      return (_db.select(_db.warehouses)
            ..where((t) => t.id.equals(warehouseId)))
          .getSingle();
    });
    _onDataMutated?.call();
    return result;
  }

  /// Switches the Default Warehouse to [warehouseId] atomically.
  Future<Warehouse> setDefaultWarehouse(String warehouseId) async {
    final now = _clock.nowUtcEpochMs();

    var changed = false;
    final result = await _db.transaction(() async {
      final target = await (_db.select(_db.warehouses)
            ..where((t) => t.id.equals(warehouseId) & t.deletedAt.isNull()))
          .getSingleOrNull();
      if (target == null) {
        throw const InventoryNotFoundException(
          InventoryErrorCode.warehouseNotFound,
        );
      }
      if (target.isDefault == 1) {
        return target;
      }

      // Clear existing default first to satisfy idx_warehouses_single_default.
      await (_db.update(_db.warehouses)..where((t) => t.isDefault.equals(1)))
          .write(
        WarehousesCompanion(
          isDefault: const Value(0),
          updatedAt: Value(now),
          updatedByDeviceId: Value(_deviceId),
        ),
      );

      await (_db.update(_db.warehouses)
            ..where((t) => t.id.equals(warehouseId)))
          .write(
        WarehousesCompanion(
          isDefault: const Value(1),
          updatedAt: Value(now),
          updatedByDeviceId: Value(_deviceId),
        ),
      );
      changed = true;

      return (_db.select(_db.warehouses)
            ..where((t) => t.id.equals(warehouseId)))
          .getSingle();
    });
    if (changed) {
      _onDataMutated?.call();
    }
    return result;
  }

  /// Returns active Style count and total On-Hand Quantity for [warehouseId]
  /// so the UI can display an explicit impact summary before Soft Deleting.
  Future<WarehouseDeleteSummary> getWarehouseDeleteSummary(
    String warehouseId,
  ) async {
    final warehouse = await (_db.select(_db.warehouses)
          ..where((t) => t.id.equals(warehouseId) & t.deletedAt.isNull()))
        .getSingleOrNull();
    if (warehouse == null) {
      throw const InventoryNotFoundException(
        InventoryErrorCode.warehouseNotFound,
      );
    }

    final styleCountRow = await _db.customSelect(
      '''
      SELECT COUNT(*) AS style_count
      FROM styles
      WHERE warehouse_id = ? AND deleted_at IS NULL
      ''',
      variables: [Variable.withString(warehouseId)],
      readsFrom: {_db.styles},
    ).getSingle();

    final qtyRow = await _db.customSelect(
      '''
      SELECT COALESCE(SUM(m.delta), 0) AS total_qty
      FROM styles s
      INNER JOIN skus k ON k.style_id = s.id AND k.deleted_at IS NULL
      LEFT JOIN stock_movements m ON m.sku_id = k.id
      WHERE s.warehouse_id = ? AND s.deleted_at IS NULL
      ''',
      variables: [Variable.withString(warehouseId)],
      readsFrom: {_db.styles, _db.skus, _db.stockMovements},
    ).getSingle();

    return WarehouseDeleteSummary(
      warehouseId: warehouse.id,
      warehouseName: warehouse.name,
      activeStyleCount: styleCountRow.read<int>('style_count'),
      totalOnHandQuantity: qtyRow.read<int>('total_qty'),
    );
  }

  /// Soft-deletes [warehouseId] and cascades `deleted_at` to all active Styles
  /// and SKUs in that Warehouse without mutating historical `stock_movements`.
  ///
  /// Blocks deletion if [warehouseId] is the last remaining active Warehouse.
  /// If [warehouseId] was the Default Warehouse, promotes the next active
  /// Warehouse (ordered by `sort_order`, then `id`) to Default Warehouse.
  Future<void> softDeleteWarehouse(String warehouseId) async {
    final now = _clock.nowUtcEpochMs();

    await _db.transaction(() async {
      final activeWarehouses = await _db.listWarehouses();
      final target =
          activeWarehouses.where((w) => w.id == warehouseId).firstOrNull;
      if (target == null) {
        throw const InventoryNotFoundException(
          InventoryErrorCode.warehouseNotFound,
        );
      }

      if (activeWarehouses.length <= 1) {
        throw const InventoryValidationException(
          InventoryErrorCode.cannotDeleteLastWarehouse,
        );
      }

      // Soft-delete warehouse and clear is_default so partial unique index never
      // collides and deleted warehouses never hold default status.
      await (_db.update(_db.warehouses)
            ..where((t) => t.id.equals(warehouseId)))
          .write(
        WarehousesCompanion(
          isDefault: const Value(0),
          deletedAt: Value(now),
          updatedAt: Value(now),
          updatedByDeviceId: Value(_deviceId),
        ),
      );

      // Cascade soft delete to active Styles and active SKUs in this warehouse.
      final warehouseStyles = await (_db.select(_db.styles)
            ..where((t) => t.warehouseId.equals(warehouseId)))
          .get();
      final styleIds = warehouseStyles.map((s) => s.id).toList();

      await (_db.update(_db.styles)
            ..where(
              (t) => t.warehouseId.equals(warehouseId) & t.deletedAt.isNull(),
            ))
          .write(
        StylesCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          updatedByDeviceId: Value(_deviceId),
        ),
      );

      if (styleIds.isNotEmpty) {
        await (_db.update(_db.skus)
              ..where((t) => t.styleId.isIn(styleIds) & t.deletedAt.isNull()))
            .write(
          SkusCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
            updatedByDeviceId: Value(_deviceId),
          ),
        );
      }

      if (target.isDefault == 1) {
        final nextDefault =
            activeWarehouses.firstWhere((w) => w.id != warehouseId);
        await (_db.update(_db.warehouses)
              ..where((t) => t.id.equals(nextDefault.id)))
            .write(
          WarehousesCompanion(
            isDefault: const Value(1),
            updatedAt: Value(now),
            updatedByDeviceId: Value(_deviceId),
          ),
        );
      }
    });

    _onDataMutated?.call();
  }

  Future<int> _getSkuOnHandQuantity(String skuId) async {
    final row = await _db.customSelect(
      'SELECT COALESCE(SUM(delta), 0) AS qty FROM stock_movements WHERE sku_id = ?',
      variables: [Variable.withString(skuId)],
      readsFrom: {_db.stockMovements},
    ).getSingle();
    return row.read<int>('qty');
  }

  Future<List<SkuWithQuantity>> _loadActiveSkusWithQuantities(
    String styleId,
  ) async {
    final rows = await _db.customSelect(
      '''
      SELECT
        s.id,
        s.style_id,
        s.color,
        s.color_norm,
        s.size,
        s.size_norm,
        s.created_at,
        s.updated_at,
        s.updated_by_device_id,
        s.deleted_at,
        COALESCE(SUM(m.delta), 0) AS qty
      FROM skus s
      LEFT JOIN stock_movements m ON m.sku_id = s.id
      WHERE s.style_id = ? AND s.deleted_at IS NULL
      GROUP BY s.id
      ''',
      variables: [Variable.withString(styleId)],
      readsFrom: {_db.skus, _db.stockMovements},
    ).get();

    final items = rows.map(_mapSkuWithQuantityRow).toList();
    _sortSkusNaturally(items);
    return items;
  }

  SkuWithQuantity _mapSkuWithQuantityRow(QueryRow row) {
    final sku = SkusData(
      id: row.read<String>('id'),
      styleId: row.read<String>('style_id'),
      color: row.read<String>('color'),
      colorNorm: row.read<String>('color_norm'),
      size: row.read<String>('size'),
      sizeNorm: row.read<String>('size_norm'),
      createdAt: row.read<int>('created_at'),
      updatedAt: row.read<int>('updated_at'),
      updatedByDeviceId: row.read<String>('updated_by_device_id'),
      deletedAt: row.readNullable<int>('deleted_at'),
    );
    return SkuWithQuantity(
      sku: sku,
      onHandQuantity: row.read<int>('qty'),
    );
  }

  Future<int> _nextTopSortOrder(String warehouseId) async {
    final row = await _db.customSelect(
      '''
      SELECT MIN(sort_order) AS min_sort
      FROM styles
      WHERE warehouse_id = ? AND deleted_at IS NULL
      ''',
      variables: [Variable.withString(warehouseId)],
      readsFrom: {_db.styles},
    ).getSingle();
    final minSort = row.readNullable<int>('min_sort');
    return minSort == null ? 0 : minSort - AppDatabase.styleSortOrderStep;
  }

  static int _compareStyles(Style a, Style b) {
    final sortCmp = a.sortOrder.compareTo(b.sortOrder);
    if (sortCmp != 0) return sortCmp;
    final createdCmp = b.createdAt.compareTo(a.createdAt);
    if (createdCmp != 0) return createdCmp;
    return NaturalSorter.compare(a.itemCodeNorm, b.itemCodeNorm);
  }

  void _sortSkusNaturally(List<SkuWithQuantity> items) {
    items.sort((a, b) {
      final colorCmp = NaturalSorter.compare(a.sku.colorNorm, b.sku.colorNorm);
      if (colorCmp != 0) return colorCmp;
      return SizeSorter.compare(a.sku.size, b.sku.size);
    });
  }
}

enum _SkuDimensionColumn {
  color('color', 'color_norm'),
  size('size', 'size_norm');

  const _SkuDimensionColumn(this.displayColumn, this.normColumn);

  final String displayColumn;
  final String normColumn;
}
