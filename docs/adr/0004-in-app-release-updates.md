# Optional In-App Release Update Checking and Pluggable ReleaseSource

This ADR amends the "Phase 1 LAN-only network posture (zero public internet traffic)" clause of [ADR 0003](0003-packaging-data-dir-and-migration.md) to introduce optional, user-toggleable HTTPS update checking and installer delivery against a pluggable `ReleaseSource`, while keeping all inventory business data, SQLite storage, backups, and **LAN Sync** strictly offline/local.

## Context

Under ADR 0003, JiuMi-Inventory shipped with zero public internet requests and static offline upgrade guidance in `Settings → About`. As the app is distributed directly to store owners across Windows (Inno Setup & Portable ZIP), Android (split-per-ABI APKs), and iOS (unsigned IPA sideloading), users currently have no way to discover new releases without manually visiting GitHub Releases.

At the same time, store machines frequently operate on flaky or offline shop networks, and future releases may need a China-accessible mirror (such as Gitee Releases) without rewriting update logic or UI.

## Key Decisions

- **Narrow Amendment to ADR 0003**:
  - Inventory data, **Warehouse** / **Style** / **SKU** / **Stock Movement** storage, `.jmbak` backups, Excel exports, and **LAN Sync** remain 100% offline-first with zero cloud servers, accounts, telemetry, or analytics.
  - Optional outbound HTTPS requests are permitted solely for querying release metadata and (in subsequent iterations) downloading verified release packages from the configured `ReleaseSource`.
  - Users can disable automatic startup update checks at any time via `Settings → About → 启动时自动检查更新` (`autoCheckOnStartup` in `update_prefs.json`, defaulting to `true`).
  - Startup auto-checks fail silently when offline or unreachable—never showing blocking dialogs, error toasts, or interrupting inventory workflows.
- **Pluggable `ReleaseSource` Abstraction**:
  - Core update domain models (`SemanticVersion`, `ReleaseInfo`, `ReleaseAsset`, `UpdatePreferences`) and the `ReleaseSource` interface are completely decoupled from any specific hosting provider's JSON schema.
  - `GitHubReleaseSource` is the initial implementation targeting `ZLiLiang/JiuMi-Inventory` via the GitHub Releases API, ignoring `draft` and `prerelease` entries and comparing `major.minor.patch` strictly against the running app version.
  - A future `GiteeReleaseSource` or multi-source fallback can plug into `ReleaseSource` without modifying version comparison, preference persistence, `UpdateController`, or UI widgets.
- **Storage Layout & Boundary Seams**:
  - `StorageLayout` adds `update_prefs.json` (in the storage root directory alongside `device.json`, `sync_peers.json`, and `export_prefs.json`) to store `autoCheckOnStartup`, `skippedVersion`, and optional cached package metadata, plus an `updates/` cache directory for temporary downloads and verified packages.
  - OS-level handoff operations (opening external browser URLs, and later querying Android ABIs or invoking platform installers) live behind the single `UpdatePlatformInstaller` boundary interface so service and widget tests remain hermetic using local loopback `HttpServer` instances and temporary directories.
- **Platform Capabilities**:
  - Windows (Installed & Portable) and Android support in-app update checking, background download, and SHA-256 verified overwrite installation.
  - Android declares `android.permission.REQUEST_INSTALL_PACKAGES` and shares verified cached APKs via `FileProvider` (`ACTION_INSTALL_PACKAGE`) to hand off overwrite installation to the system package installer, guiding users to enable "Install unknown apps" when permission has not yet been granted.
  - iOS supports in-app update checking and discovery prompts, handing off to the external browser Release page (`前往下载页`) for manual IPA sideloading because iOS forbids self-replacement.
  - All platforms offer a manual browser fallback (`在浏览器中打开下载页`) whenever network checks or downloads fail.

## Considered Options

- **Keep strictly zero public internet requests forever**: Maximizes network minimalism, but leaves non-technical store owners stuck on outdated versions with bug fixes or schema improvements they never learn about. Rejected in favor of optional, silent-on-offline update checks.
- **Coupling UI and controller directly to GitHub API JSON**: Faster to write initially, but makes adding Gitee or a mirror later invasive across controller and UI code. Rejected in favor of the `ReleaseSource` interface and unified `ReleaseInfo` / `ReleaseAsset` models.
- **Adding third-party HTTP/URL packages (`http`, `dio`, `url_launcher`)**: Adds transitive dependency surface. Rejected for the initial slice in favor of `dart:io` `HttpClient` (consistent with `LanSyncClient`) and the thin `UpdatePlatformInstaller` OS seam.

## Consequences

- `StorageBootstrap` eagerly creates the `updates/` directory alongside `export_cache/` and `backup_cache/`.
- `UpdateController` runs a single silent check on app startup when `autoCheckOnStartup` is enabled; manual checks in `Settings → About` always show explicit Chinese feedback (up-to-date toast, discovery dialog, or error with browser fallback).
- Future tickets (#84–#86) can layer background downloading, SHA-256 verification, and Windows/Android overwrite installation onto `UpdateController` and `UpdatePlatformInstaller` without changing `ReleaseSource` or `update_prefs.json` compatibility.
