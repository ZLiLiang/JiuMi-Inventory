# Journey 3: Export (.xlsx), Backup & Restore (.jmbak), and Loopback LAN Sync

- **Automated Test**: `integration_test/journey_3_export_backup_sync_test.dart`
- **Artifact Run Name**: `journey_3_export_backup_sync`
- **Platforms**: Windows (`1280×800`), Android / iOS (`412×915` default portrait)

## Preconditions

1. App launches in isolated Test Mode with `TestModePlatformIO` (real filesystem I/O with deterministic non-modal `saveFileWithDialog`, `pickFile`, and `shareFile` hooks) and `TestQrPayloadInjector` (injecting **LAN Sync** QR payload without requiring a physical camera).
2. Real on-disk SQLite database is seeded with **Styles** and **SKUs** across both **Warehouses** (`仓库 A` and `仓库 B`).

## Key Steps

1. **Excel (`.xlsx`) Export**:
   - Open the Export Excel dialog (`top_export_button` on Windows; `mobile_more_menu_button` -> `mobile_menu_export` on mobile).
   - Select "All Warehouses" (`export_scope_all_warehouses`), capture screenshot `export_dialog`, and confirm (`export_confirm_button`).
   - Verify the output `.xlsx` file exists on disk, decodes cleanly with `Excel.decodeBytes`, contains both `仓库 A` and `仓库 B` sheets, and includes expected **Item Codes** (`JM-3001`, `JM-3002`), **Colors**, **Sizes**, and **On-Hand Quantities**.
   - Capture screenshot: `export_completed`.
2. **`.jmbak` Backup Creation & Restore Closed Loop**:
   - Navigate to Settings -> Backup & Restore (`windows_settings_backup_tile` / `mobile_settings_backup_tile`).
   - Create a manual `.jmbak` backup (`backup_manual_export_button`), verify the archive file exists on disk, and capture screenshot: `backup_created`.
   - Mutate inventory after backup so the live database diverges from the snapshot: change `JM-3001` (`黑色` / `L`) **On-Hand Quantity** (`12 -> 99` on Windows; `12 -> 42` on mobile), **Soft Delete** **SKU** `JM-3001` (`白色` / `M`), and **Soft Delete** **Style** `JM-3002` in `仓库 B`.
   - Enqueue the `.jmbak` path in `TestModePlatformIO`, trigger external restore (`backup_restore_external_button`), inspect the comparison dialog (`backup_compare_dialog`), capture screenshot `backup_restore_dialog`, check the confirmation box (`backup_restore_confirm_checkbox`), and confirm (`backup_restore_confirm_button`).
   - Verify the UI hot-reloads to the pre-mutation state and the on-disk SQLite database matches the backup snapshot (`JM-3001` `黑色` / `L` = `12`, `JM-3001` `白色` / `M` = `6`, and `JM-3002` in `仓库 B` = `8` are all restored).
   - Capture screenshot: `after_backup_restore`.
3. **Loopback LAN Sync (局域网同步)**:
   - Spin up a second real on-disk SQLite peer (`_LoopbackPeer`) bound to `127.0.0.1` with a distinct **Style** / **SKU** (`JM-PEER-WIN` on Windows; `JM-PEER-QR` on mobile) and **Stock Movements**.
   - Open the **LAN Sync** screen (`top_lan_sync_button` on Windows; `mobile_lan_sync_button` on mobile).
   - Pair and sync with the loopback peer: manual `127.0.0.1` host/port/pair-code pairing on Windows, or QR payload injection (`lan_sync_scan_qr_button` backed by `TestQrPayloadInjector`, capturing `lan_sync_connect`) on mobile.
   - Trigger a second re-sync via the remembered peer one-tap button (`lan_sync_one_tap_<peerDeviceId>`) and verify bidirectional convergence: both the app's UI + on-disk SQLite database and the loopback peer's SQLite database contain merged **Styles**, **SKUs**, and idempotent **Stock Movements** with exact **On-Hand Quantities**.
   - Capture screenshot: `after_lan_sync`.

## Acceptance Criteria

### Functional (P0)
- Exported `.xlsx` is readable, contains all expected **Warehouse** sheets, and matches live **On-Hand Quantities**.
- `.jmbak` backup passes integrity validation, creates a `pre-restore` safety snapshot, atomically replaces the database, and restores exact pre-mutation state.
- Loopback **LAN Sync** merges **Styles**, **SKUs**, and **Stock Movements** bidirectionally without duplicating `delta` rows.
- `error_summary.json` reports `p0Passed: true`, `totalErrors: 0`, `overflowCount: 0`.

### Visual (Checklist)
- Export dialog, Backup & Restore page, Backup Compare dialog, and **LAN Sync** views render cleanly with zero clipping, zero overlap, and clear status feedback across light/dark layouts.
