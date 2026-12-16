# Packaging, Data Directory Layout, and Upgrade Migration Strategy

JiuMi-Inventory Phase 1 ships as an offline-first desktop and mobile application on Windows and Android without an app store or cloud backend. Because application identifiers, signing keys, local data directories, and schema upgrade guardrails are costly or impossible to change once installed on store machines, we lock the dual-platform distribution shape, data isolation boundaries, and pre-migration safety net up front.

## Key Decisions

- **Windows distribution (Inno Setup primary + Portable ZIP secondary)**:
  - Primary artifact: **Per-User Inno Setup installer** (`JiuMi-Inventory-v<semver>-windows-x64-setup.exe`) installing to `%LOCALAPPDATA%\Programs\JiuMi-Inventory` with no UAC admin prompt required and a fixed `AppId` GUID for seamless in-place upgrades.
  - Secondary artifact: **Portable ZIP** (`JiuMi-Inventory-v<semver>-windows-x64-portable.zip`) containing a `portable.flag` marker file next to the executable.
  - Both artifacts bundle the required Visual C++ Redistributable DLLs (`vcruntime140.dll`, `msvcp140.dll`, etc.) so fresh Windows machines run offline without extra runtime installs.
- **Windows data directory, uninstall retention, and single-instance lock**:
  - Installed mode stores all mutable data under `%LOCALAPPDATA%\JiuMi-Inventory\` (`data/inventory.sqlite`, `device.json` for the DB-external `device_id`, `sync_peers.json` for remembered **LAN Sync** peers, and `backups/{auto,pre-restore,pre-migration}/`). The Inno Setup uninstaller **never deletes** user data (no one-click wipe option).
  - Portable mode (`portable.flag` present) stores the same structure strictly under `./data/` next to the `.exe`, completely isolated from any installed copy; if `./data/` is not writable, the app fails fast with a clear Chinese error instead of silently falling back to `%LOCALAPPDATA%`.
  - On startup, Windows acquires a **named single-instance Mutex keyed by the normalized data directory path hash** (blocking duplicate opens against the same database while bringing the existing window to front, yet allowing installed and USB portable copies to coexist). Inno Setup declares `AppMutex` to prompt users to close a running installed instance before upgrading or uninstalling.
- **Android offline APK distribution, signing, and backup isolation**:
  - Built via `flutter build apk --release --split-per-abi`: publish `JiuMi-Inventory-v<semver>-android-arm64-v8a.apk` as the primary artifact and `JiuMi-Inventory-v<semver>-android-armeabi-v7a.apk` as a fallback for older 32-bit devices.
  - Lock `applicationId` to `com.jiumi.inventory`, keep the Release Keystore backed up offline outside Git permanently, and strictly increment `versionCode` on every release so in-place APK upgrades preserve private SQLite and `device_id` data.
  - Explicitly disable Android OS/vendor cloud backup (`android:allowBackup="false"`, `android:fullBackupContent="false"`, and disabled `android:dataExtractionRules`) so OS auto-backup never copies an inconsistent SQLite file without `-wal` or clones `device_id` onto another phone; `.jmbak` is the sole supported cross-device transfer format.
- **Schema migration safety net & downgrade guard**:
  - Before opening `drift` and executing `onUpgrade`, the app checks SQLite `PRAGMA user_version` against the target `schema_version`:
    - **Upgrade (`user_version < target`)**: automatically creates a `.jmbak` snapshot via `VACUUM INTO` in `backups/pre-migration/` (rolling retention of the latest **3** snapshots, isolated from `backups/auto/` and `backups/pre-restore/`). If migration or post-migration `PRAGMA integrity_check` fails, the app preserves/restores the original database and blocks entry with a Chinese recovery screen offering one-click export of the pre-migration `.jmbak` and rollback instructions.
    - **Downgrade (`user_version > target`)**: strictly refused before opening or writing; displays a blocking Chinese notice instructing the user to install a newer version.
- **Phase 1 LAN-only network posture (zero public internet traffic)**:
  - Phase 1 makes **zero public internet requests** and requires no cloud server or user account.
  - Because serverless **LAN Sync** (Android ↔ Windows 11 over local Wi-Fi) is included in Phase 1, Android declares only `INTERNET` and `ACCESS_NETWORK_STATE` for local-network HTTP sync, plus optional `CAMERA` for QR code pairing (manual IP + 6-digit pairing code works without granting camera permission). `Settings → About` displays app version (`v<semver> (<build>)`), `schema_version`, copyable `device_id`, and static offline upgrade guidance. Optional manual update checking against GitHub Releases remains deferred to a future phase.

## Considered Options

- **Storing Windows data in `%APPDATA%` (Roaming) via `path_provider`'s `getApplicationSupportDirectory()`**: Convenient default, but domain-joined Windows PCs sync `%APPDATA%` across logins, risking SQLite WAL corruption and large backup bloat. Rejected in favor of `%LOCALAPPDATA%\JiuMi-Inventory\`.
- **Single universal Fat APK on Android**: Eliminates architecture choice for store staff, but roughly doubles offline APK size for every user. Rejected in favor of clearly named `arm64-v8a` primary + `armeabi-v7a` fallback APKs.
- **Portable ZIP sharing `%LOCALAPPDATA%` with the installed version**: Simpler path resolution, but defeats USB portability and risks cross-contaminating test/production databases on the same PC. Rejected in favor of `portable.flag` + self-contained `./data/`.
- **Leaving Android `android:allowBackup="true"` enabled**: Zero configuration, but vendor cloud backups can silently copy SQLite without `-wal` or duplicate `device_id` across phones (breaking Phase 3 sync assumptions). Rejected in favor of explicit opt-out and `.jmbak`.

## Consequences

- `path_provider` cannot be used blindly for Windows persistent data paths; the storage bootstrap layer must explicitly resolve `portable.flag` (`./data/`) vs `%LOCALAPPDATA%\JiuMi-Inventory\` on Windows and app-private storage on Android.
- Database initialization must run a lightweight raw `sqlite3` pre-flight check (`PRAGMA user_version` + optional `VACUUM INTO` to `backups/pre-migration/`) before handing the file to `drift`'s `onUpgrade`.
- Release checklists must verify fixed `applicationId`, consistent Release Keystore, incremented `versionCode`, bundled VC++ DLLs, and `portable.flag` presence in the ZIP artifact.
