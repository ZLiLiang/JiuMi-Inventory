# Journey 1: Core Inventory Operations & Restart Persistence

- **Automated Test**: `integration_test/journey_1_inventory_persistence_test.dart`
- **Artifact Run Name**: `journey_1_inventory_persistence`
- **Platforms**: Windows (`1280×800`), Android / iOS (`412×915` default portrait)

## Preconditions

1. App launches in isolated Test Mode with a fresh on-disk SQLite database (`inventory.sqlite`, WAL mode, foreign keys enabled).
2. Seeded **Warehouses** exist: **Default Warehouse** `仓库 A` (`is_default = 1`) and `仓库 B` (`is_default = 0`), with zero **Styles** and zero **SKUs**.
3. `TestErrorCollector` is attached to capture uncaught Flutter errors, platform async errors, and `RenderFlex overflowed` layout errors.

## Key Steps

1. **Verify Initial Empty State**:
   - Confirm `仓库 A` is selected and the empty-inventory state renders cleanly.
   - Capture screenshot: `initial_empty`.
2. **Create Styles & SKUs**:
   - Open the Stock Registration flow (`top_register_button` on Windows; `mobile_register_button` on mobile).
   - Register **Style** `JM-1001` with **Color** `黑色`, **Size** `L`, **On-Hand Quantity** `10`, and note `广州十三行 A档` using "Save & Continue" (`register_save_continue_button` / `mobile_register_save_continue`).
   - Confirm **Size** clears while **Item Code** stays populated; add a second **SKU** (`白色` / `M`, quantity `5`) using "Save & Return".
   - Register a second **Style** `JM-2002` (`米色` / `XL`, quantity `3`).
   - Capture screenshot: `styles_and_skus_created`.
3. **Adjust On-Hand Quantity via Stock Movements**:
   - Increment `JM-1001` (`黑色` / `L`) via inline `+` (`10 -> 11`), then set direct quantity input (`11 -> 12`), and decrement `JM-1001` (`白色` / `M`) via inline `−` (`5 -> 4`).
   - Verify style total reflects `16` and append-only **Stock Movements** rows record the exact non-zero deltas.
   - Capture screenshot: `quantity_adjusted`.
4. **Soft Delete SKU & Style**:
   - **Soft Delete** **SKU** `JM-1001` (`白色` / `M`) and confirm it disappears from active views while `JM-1001` (`黑色` / `L`, quantity `12`) remains.
   - **Soft Delete** **Style** `JM-2002` and confirm it disappears from active views while historical **Stock Movements** remain intact in SQLite.
   - Capture screenshot: `after_soft_delete`.
5. **Real App Restart & On-Disk Persistence Verification**:
   - Unmount the app, close the SQLite database connection, reopen the exact same on-disk directory through `StorageBootstrap` and `MigrationGuard`, and remount `JiuMiInventoryApp`.
   - Confirm `deviceId` and `databasePath` are unchanged.
   - Confirm `JM-1001` (`黑色` / `L`, **On-Hand Quantity** `12`) is still visible, soft-deleted **SKU** (`白色` / `M`) and **Style** (`JM-2002`) remain absent, and SQLite `stock_movements` history is intact.
   - Capture screenshot: `after_restart_persisted`.

## Acceptance Criteria

### Functional (P0)
- Real on-disk SQLite file exists and is non-empty before and after restart.
- Inline `+`/`−` and direct quantity input derive **On-Hand Quantity** accurately from append-only **Stock Movements**.
- **Soft Delete** stamps `deleted_at` without deleting historical **Stock Movements** and survives app restart.
- `error_summary.json` reports `p0Passed: true`, `totalErrors: 0`, `overflowCount: 0`.

### Visual (Checklist)
- All 5 screenshots (`01_*_initial_empty.png` through `05_*_after_restart_persisted.png`) show zero clipping, zero overlap, clear hierarchy on **Style** cards and **SKU** rows, and legible **On-Hand Quantity** steppers.
