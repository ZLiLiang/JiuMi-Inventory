# `.jmbak` Backup Container and Safe Local Restore Protocol

JiuMi-Inventory Phase 1 runs offline-first on Windows and Android with a single SQLite database (`VACUUM INTO` hot snapshot, WAL mode, external per-device `device_id` per ADR 0001). We adopt a standard ZIP container with the `.jmbak` extension as the sole official backup artifact and a strict **replace-with-pre-restore-snapshot** recovery protocol, so backups are verifiable end-to-end, safe against user mistakes or cross-version corruption, and ready to bundle Phase 2 `media/` images without changing the file format.

## Key Decisions

- **`.jmbak` ZIP container & `manifest.json`**: Every backup is a standard ZIP archive containing:
  - `database.sqlite`: a self-contained SQLite snapshot produced via `VACUUM INTO` (no `-wal`/`-shm` sidecars).
  - `manifest.json`: records `app_id`, `format_version`, `schema_version`, `app_version`, `created_at_utc`, `encrypted: false` (reserved for optional Phase 2 encryption), `database_sha256`, and lightweight summary counts (**Style** count, **SKU** count, **Stock Movement** count) for pre-restore preview.
- **No encryption in Phase 1**: Phase 1 holds only inventory quantities, catalog dimensions, and optional notes (no pricing/financial data). Skipping encryption avoids irreversible data loss from forgotten passwords and cross-device friction, while reserving `encrypted: false` in `manifest.json`.
- **Replace semantics & device identity isolation**: Restoring a backup performs a **full replacement** of the business SQLite database (including **Warehouses** and **Default Warehouse**) rather than merging records. The target device's external `device_id` (`device.json`) and local **LAN Sync** peer cache (`sync_peers.json`) are never overwritten.
- **Five-step validation & forward-only schema compatibility**: Before touching the live database, the `.jmbak` file is extracted into a temporary directory and checked in order:
  1. Valid ZIP archive and parseable `manifest.json` (`encrypted == false`).
  2. Matching `app_id`.
  3. `database.sqlite` matches `database_sha256`.
  4. SQLite `PRAGMA integrity_check` and required schema/trigger presence check.
  5. `schema_version` compatibility: equal versions restore directly; older backups are allowed and migrated forward via `drift` upon reopen; newer backups (`backup.schema_version > app.schema_version`) are strictly rejected with an upgrade prompt.
- **Pre-restore safety snapshot & atomic in-app reload**:
  - Before replacing a non-empty database (≥ 1 **Style** or **Stock Movement**), the app automatically takes a `VACUUM INTO` snapshot into `backups/pre-restore/` (rolling retention: **3** snapshots). If this safety snapshot fails, restore aborts immediately.
  - Under a non-cancellable modal progress overlay (running in a background `Isolate`), background writes/auto-backups pause, the active SQLite connection closes, old `-wal`/`-shm` files are removed, `database.sqlite` is swapped in, and the database reopens (running `drift` migrations if needed). Any swap or migration failure rolls back automatically from the just-created `pre-restore` snapshot.
  - On success, app state hot-reloads in place (clearing filters/selections, reloading **Warehouses** and settings, navigating to the inventory home screen) without requiring a process restart.
- **Automatic local snapshots & naming**:
  - Automatic snapshots trigger at most once per day upon the first data write, stored under `backups/auto/` (`auto_YYYYMMDD_HHmmss.jmbak`, rolling retention: **7** snapshots).
  - Manual backups use `JiuMi-Inventory_备份_YYYYMMDD_HHmm.jmbak` (suffix `_2`, etc. on same-minute collision); `pre-restore` snapshots use `pre_restore_YYYYMMDD_HHmmss.jmbak`.
- **Cross-device `syncEpoch` guard & remote `.jmbak` overwrite (`LAN Sync`)**:
  - Whenever Windows completes a local `.jmbak` restore, it rotates its persisted `hostSyncEpoch` in `sync_peers.json`; whenever Android completes a local `.jmbak` restore (while paired) or detects `hostSyncEpoch != lastPeerSyncEpoch` via handshake or SSE `hello`, Android persists `restoreConflictGuard` and pauses all automatic **LAN Sync**.
  - To align Android with a restored Windows host without manual file transfer, Windows exposes an authenticated private-LAN endpoint `GET /sync/backup-snapshot` (private/loopback IP guard, `Authorization: Bearer <pairToken>`, client `schemaVersion` check) that generates a standard `.jmbak` archive via `VACUUM INTO`, streams it with the current `X-JiuMi-Host-Sync-Epoch` header, and deletes its temporary file immediately after transfer.
  - Android downloads the snapshot to a temporary file and delegates directly to `BackupRestoreService`—reusing the exact same five-step validation, `pre-restore` safety snapshot, atomic replacement with automatic rollback, `device.json`/`sync_peers.json` preservation, and in-app hot reload. Only after atomic replacement succeeds does Android align `lastPeerSyncEpoch` to the host's `hostSyncEpoch`, clear `restoreConflictGuard`, and resume foreground SSE auto-sync (without re-triggering the local restore guard). Reverse phone-to-Windows remote overwrite is explicitly out of scope; Windows remains the authoritative host for one-tap overwrite.

## Considered Options

- **Raw `.sqlite` file using `PRAGMA application_id` / `user_version`**: Simpler to create, but lacks end-to-end `sha256` verification before opening, cannot expose human-readable preview counts without opening SQLite, invites accidental external editing, and cannot bundle Phase 2 `media/` files in the same artifact.
- **Merge import on restore**: Combines backup records with live data instead of replacing, but duplicates Phase 3 LAN sync conflict resolution inside Phase 1 and contradicts user expectations of rolling back to a known point in time.
- **Password-based encryption in Phase 1**: Protects exported files at rest, but adds SQLCipher complexity and high risk of permanent lock-out for small-business users when Phase 1 stores no financial or customer data.

## Consequences

- Both Windows ("Save As" + open folder) and Android (cache + system share primary, SAF save secondary, 24h cache cleanup) emit identical `.jmbak` archives that can be restored cross-platform without conversion, and the same container powers authenticated Windows → Android remote overwrite during restore conflicts.
- The "Settings → Backup & Restore" UI can list local `backups/auto/` (7) and `backups/pre-restore/` (3) snapshots by reading only `manifest.json` without opening each SQLite file, enabling one-tap rollback with side-by-side summary comparison and a confirmation checkbox—including rolling back a remote overwrite via its automatically created `pre-restore` snapshot.
- Phase 2 image support can pack `media/` into `.jmbak` and bump `format_version` while keeping older Phase 1 `.jmbak` files seamlessly restorable.
