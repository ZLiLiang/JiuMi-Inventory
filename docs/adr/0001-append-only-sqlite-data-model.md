# Append-Only SQLite Data Model for Offline-First Inventory & LAN Sync

JiuMi-Inventory Phase 1 runs offline-first on Android (primary) and Windows 11 over SQLite (`drift` + `sqlite3` 3.x, WAL mode, `PRAGMA foreign_keys = ON`) with built-in serverless **LAN Sync**, while reserving a clean migration path for Phase 2 (pricing/cost and product images). Based on real user validation (e-commerce women's apparel owner questionnaire), we adopt a **streamlined hybrid model**: `stock_movements` is a minimal strictly append-only delta log enforced by SQLite triggers, while master data (`warehouses`, `styles`, `skus`) lives in current-state tables scoped per isolated **Warehouse** with sync metadata (`created_at`, `updated_at`, `updated_by_device_id`, `deleted_at`).

## Key Decisions

- **Global IDs & seeded isolated Warehouses**: All core tables use **UUID v7** (lowercase 36-char `TEXT`) as primary keys for time-ordered index locality and collision-free **LAN Sync** merges. The two Phase 1 default **Warehouses** (representing isolated ledgers such as distinct partnership models) use **fixed deterministic UUID constants** so independent cold starts on Android and Windows align to the same warehouses immediately.
- **Warehouse-scoped Styles (`styles.warehouse_id`)**: Each **Style** belongs to exactly one **Warehouse** (`UNIQUE(warehouse_id, item_code_norm)`), and each **SKU** belongs to its **Style** (`UNIQUE(style_id, color_norm, size_norm)`). Switching **Warehouses** cleanly isolates all **Styles**, notes, and zero-stock entries with zero cross-warehouse clutter.
- **Minimal append-only `stock_movements` delta ledger**:
  - Columns are strictly minimal: `id` (UUID v7), `sku_id` (foreign key to `skus.id`, whose **Warehouse** is uniquely determined via `skus → styles.warehouse_id`), `delta` (`INTEGER NOT NULL CHECK (delta != 0)`), `device_id`, and `created_at` (UTC epoch milliseconds).
  - No `action_type`, `operation_group_id`, `reversed_movement_id`, or movement-level `note`—foreground UX is purely inline `+`/`−` and direct number input with auto-save (computing `delta = targetQty - currentQty`), while the underlying append-only log guarantees conflict-free additive merges when Android and Windows edit the same **SKU** offline.
  - `BEFORE UPDATE` and `BEFORE DELETE` triggers on `stock_movements` abort any mutation (`RAISE(ABORT, ...)`).
- **Single-source On-Hand Quantity**: **On-Hand Quantity** is computed on demand from `stock_movements` via a covering index `(sku_id, delta)` and SQL aggregation—no materialized balance table in Phase 1. Inline decrement floors at `0`; if concurrent offline decrements across two devices ever produce a negative sum after **LAN Sync**, the true sum is shown and can be edited directly back to any non-negative integer.
- **Soft-delete tombstones (`deleted_at`) for LAN Sync**: Manually deleting a **SKU** or **Style** sets `deleted_at` instead of hard-deleting rows, so deletions propagate cleanly during **LAN Sync** without violating foreign keys on `stock_movements`. Re-registering the same normalized key clears `deleted_at` and restores the entry.
- **Device identity & peer storage outside SQLite**: The local `device_id` (random UUID v4 generated on first launch) is persisted in `device.json` **outside** the business SQLite database so restoring a `.jmbak` backup onto another machine never clones the source device's identity. Remembered **LAN Sync** peers (device ID, last LAN host/port, short-lived pairing token) live alongside `device.json` in `sync_peers.json` and do not migrate via `.jmbak`.
- **Phase 2 extension boundaries**: Phase 1 does **not** add empty placeholder columns/tables (`cost_price`, `sale_price`, `style_images`). Phase 2 pricing/cost will migrate via nullable integer-cent columns on `styles`, and images will live in an external `media/` folder indexed by a `style_images` table.

## Considered Options

- **Direct mutable `quantity` column on `skus` (no `stock_movements` table)**: Simplest single-device schema, but concurrent offline edits on Android and Windows would overwrite each other (last-write-wins loses stock changes). Rejected in favor of a minimal delta-only `stock_movements` table.
- **Full 6-action ledger (`inbound`/`outbound`/`transfer_*`/`stocktake`/`reversal`)**: Over-engineered for real user workflows where staff only want direct quantity adjustments and zero cross-warehouse transfers. Replaced by the minimal `delta`-only ledger.
- **Global `styles` shared across both Warehouses**: Causes Warehouse A's styles to appear as zero-stock clutter in Warehouse B when the two warehouses represent separate partnership models. Rejected in favor of `styles.warehouse_id`.

## Consequences

- **LAN Sync** merges `stock_movements` idempotently via `INSERT OR IGNORE` on UUID v7 primary keys, and merges master data (`warehouses`, `styles`, `skus`) by `(updated_at, updated_by_device_id)` LWW with deterministic canonical-key deduplication and movement re-pointing when two devices independently create the same normalized `(warehouse_id, item_code_norm)` or `(style_id, color_norm, size_norm)` offline.
- Backup and restore flows (ADR 0002) remain clean via `VACUUM INTO` without overwriting the target machine's `device.json` or `sync_peers.json`.
