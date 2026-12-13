# Append-Only SQLite Data Model for Offline-First Inventory

JiuMi-Inventory Phase 1 runs offline-first on Windows and Android over SQLite (`drift` + `sqlite3` 3.x, WAL mode, `PRAGMA foreign_keys = ON`), while reserving a clean migration path for Phase 2 (pricing/cost and product images) and Phase 3 (serverless LAN multi-device sync). We adopt a **hybrid model**: `stock_movements` is a strictly append-only event log enforced by SQLite triggers and constraints, while master data (`warehouses`, `styles`, `skus`) lives in current-state tables carrying sync metadata (`created_at`, `updated_at`, `updated_by_device_id`, `archived_at`).

## Key Decisions

- **Global IDs & seeded Warehouses**: All core tables use **UUID v7** (lowercase 36-char `TEXT`) as primary keys for time-ordered index locality and collision-free Phase 3 merges. The two Phase 1 default **Warehouses** use **fixed deterministic UUID constants** so independent cold starts on two devices align to the same warehouses during future LAN sync.
- **Single-source On-Hand Quantity**: **On-Hand Quantity** is computed on demand from `stock_movements` via a covering index `(sku_id, warehouse_id, delta)` and SQL `VIEW` / `drift` aggregation—no materialized balance table in Phase 1.
- **Strictly append-only Stock Movements**:
  - `action_type` uses 6 explicit values (`inbound`, `outbound`, `transfer_out`, `transfer_in`, `stocktake`, `reversal`) with SQLite `CHECK` constraints enforcing `delta` signs (`> 0`, `< 0`, `!= 0`) and required grouping/reference columns.
  - **Transfer** pairs (and their paired **Reversals**) share a nullable `operation_group_id` (UUID).
  - **Reversal** records reference the original row via nullable `reversed_movement_id` backed by a partial unique index (`UNIQUE(reversed_movement_id) WHERE reversed_movement_id IS NOT NULL`), preventing double-reversal at the database layer without mutating the original row.
  - `BEFORE UPDATE` and `BEFORE DELETE` triggers on `stock_movements` abort any mutation (`RAISE(ABORT, ...)`), and foreign keys to `skus` / `warehouses` (and `skus.style_id → styles.id`) use `ON DELETE RESTRICT` to physically block hard-deleting entities with movement history.
- **Canonical uniqueness & ordering**: `styles` stores `item_code` + `item_code_norm` (`UNIQUE NOT NULL`); `skus` stores `color`/`color_norm`, `size`/`size_norm` (`UNIQUE(style_id, color_norm, size_norm)` covering both active and archived rows), plus an explicit `color_sort_order` integer so batch-created SKUs preserve selection order within the same millisecond. Recently used custom **Colors** and **Sizes** are derived from `skus` via `MAX(created_at) DESC` with no separate dictionary table.
- **Device ID vs. business preferences**: The local `device_id` (random UUID v4 generated on first launch) is persisted **outside** the business SQLite database so restoring a backup onto another machine never clones the source device's identity. By contrast, **Default Warehouse** (`warehouses.is_default` with partial unique index `WHERE is_default = 1`) and `warehouses.sort_order` live inside SQLite so they migrate with backups. All timestamps are stored as **UTC epoch milliseconds (`INTEGER`)**, with `created_at` as the sole timestamp on `stock_movements`.
- **Phase 2 & Phase 3 extension boundaries**:
  - Phase 1 does **not** add empty placeholder columns/tables (`cost_price`, `sale_price`, `sync_peers`, `deleted_at`).
  - Phase 2 pricing/cost will migrate via nullable integer-cent columns on `styles` (with optional overrides on `skus`); product images will live in an external `media/` folder indexed by a separate `style_images` table (relative path + `sha256` hash), never in SQLite `BLOB`s.
  - Phase 3 sync merges `stock_movements` idempotently via UUID v7 primary key (`INSERT OR IGNORE`) and resolves concurrent offline reversals of the same movement via the `reversed_movement_id` unique constraint (keeping one deterministically to avoid double-reversal); sync cursor tables and soft-delete tombstones will be added via `drift` migrations when Phase 3 begins.

## Considered Options

- **Materialized `sku_balances` table maintained by triggers**: Offers `O(1)` balance reads, but adds a derived state layer that must be kept consistent across batch imports and Phase 3 sync merges. Rejected for Phase 1 because a covering index on `stock_movements` keeps aggregation in single-digit milliseconds at small-business scale, and a rebuildable cache table can be added later without changing the ledger schema.
- **`is_reversed` boolean column updated on the original movement**: Simpler to query directly, but breaks strict append-only immutability and forces Phase 3 sync to propagate row mutations on historical movements. Rejected in favor of `reversed_movement_id` + partial unique index.
- **Full Event Sourcing for master data (`Style` / `SKU` / `Warehouse`)**: Unifies all mutations into one log, but heavily complicates canonical-key uniqueness enforcement and `drift` queries in Phase 1. Rejected in favor of current-state master tables with sync metadata.
- **Storing `device_id` inside SQLite**: Simplifies persistence, but causes two devices to share an identical `device_id` after restoring a local backup onto a second machine. Rejected in favor of per-device storage outside the database file.

## Consequences

- Querying whether a **Stock Movement** is reversed uses `EXISTS` / `LEFT JOIN` against `stock_movements.reversed_movement_id` rather than a boolean flag on the original row.
- Hard-deleting a zero-history **Style** must delete its zero-history **SKUs** first within the same transaction due to `ON DELETE RESTRICT`; any attempt to delete an entity with history fails at the database layer.
- Backup and restore flows (next ticket) only need to handle the SQLite file cleanly via `VACUUM INTO` without worrying about overwriting the target machine's `device_id`.
