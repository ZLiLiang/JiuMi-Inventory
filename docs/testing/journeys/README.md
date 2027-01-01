# AI E2E Testing Journeys

Natural-language end-to-end test specifications for **JiuMi-Inventory** across Windows, Android, and iOS. All terminology follows [GLOSSARY.md](../../../GLOSSARY.md) (**Warehouse**, **Default Warehouse**, **Style**, **Item Code**, **SKU**, **Color**, **Size**, **On-Hand Quantity**, **Stock Movement**, **Soft Delete**, **LAN Sync**).

## Journey Index

| Journey | Automated Suite | Purpose | Platforms |
| --- | --- | --- | --- |
| [Journey 1: Inventory & Restart Persistence](journey-1-inventory-persistence.md) | `integration_test/journey_1_inventory_persistence_test.dart` | **Style** / **SKU** creation, **On-Hand Quantity** adjustments via **Stock Movements**, **Soft Delete**, and real on-disk SQLite restart persistence | Windows, Android, iOS |
| [Journey 2: UI Visual Matrix Inspection](journey-2-ui-matrix.md) | `integration_test/journey_2_ui_matrix_test.dart` | Light/dark theme, viewport (`1280×800`, `960×640`, `390×844`), `1.0x`/`1.3x` font scale, and `empty` / `standardSeed` / `extremeStress` visual sweep | Windows, Android, iOS |
| [Journey 3: Export, Backup/Restore & LAN Sync](journey-3-export-backup-sync.md) | `integration_test/journey_3_export_backup_sync_test.dart` | `.xlsx` export integrity, `.jmbak` backup & restore closed loop, and loopback **LAN Sync** verification | Windows, Android, iOS |
| [Pre-Release Manual Smoke (2 min)](pre-release-manual-smoke.md) | Manual (real hardware) | Physical camera QR scan, OS-native file picker / share sheet, and real cross-device Wi-Fi **LAN Sync** | Windows + Android / iOS |

## Artifact Layout

Running any journey writes deterministic screenshots and error summaries to `build/ai_e2e_artifacts/` (overridable via `--dart-define=AI_E2E_OUTPUT_DIR=<dir>` or env var `AI_E2E_OUTPUT_DIR`):

```text
build/ai_e2e_artifacts/
├── journey_1_inventory_persistence/
│   ├── windows/  (01_windows_*.png, ..., error_summary.json, error_summary.txt)
│   ├── android/  (01_android_*.png, ..., error_summary.json, error_summary.txt)
│   └── ios/      (from GitHub Actions macOS Simulator CI)
├── journey_2_ui_matrix/
│   ├── windows/
│   ├── android/
│   └── ios/
└── journey_3_export_backup_sync/
    ├── windows/
    ├── android/
    └── ios/
```

## Related Assets

- Agent Skill: [.agents/skills/ai-e2e-test/SKILL.md](../../../.agents/skills/ai-e2e-test/SKILL.md)
- Standardized Report Template: [docs/testing/report-template.md](../report-template.md)
