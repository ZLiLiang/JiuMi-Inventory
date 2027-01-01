---
name: ai-e2e-test
description: Runs JiuMi-Inventory end-to-end functional regression (Journey 1-3), targeted exploratory testing via the Loopback AI Test Bridge (127.0.0.1:19317), and unified 3-platform (Windows, Android, iOS CI) UI visual review. Use whenever the user asks to test or verify the app ("测试一下", "测一下软件", "跑测试", "验收"), run E2E tests, verify a branch/PR visually, inspect iOS CI screenshots, or produce a pre-release QA report.
---

# JiuMi-Inventory AI E2E & Visual Review

Execute end-to-end functional verification, targeted exploratory testing, and 3-platform visual review for **JiuMi-Inventory** (Windows, Android, iOS) and deliver a structured, evidence-backed Markdown report.

## Hard Boundary: Test-Only, Do-Not-Modify

Treat every test session as strictly read-only against repository source code:
- Produce only the structured Markdown test report (using [report-template.md](../../../docs/testing/report-template.md)) with P0/P1 findings, reproduction steps, screenshot paths, and log excerpts for human sign-off.
- Do **not** edit application source files, fix bugs, commit code, or open PRs during a test run. When defects appear, document them with exact evidence so a human can triage or file a follow-up issue.

## Workflow

Execute the steps in order. Do not advance past a step until its completion criterion is met.

### 0. Interactive Mode Selection (When Unspecified)

If the user asks to test the app without explicitly specifying a mode or scope, **proactively ask them to choose one of the modes below** (prefer an interactive multiple-choice modal such as `ask_question` when available, otherwise a concise numbered list) and wait for their selection before running commands:

1. **日常快速回归（推荐）** — 运行 Journey 1–3 确定性 E2E（Windows + Android），过零异常/零 Overflow 门禁，重点视觉审查 `extremeStress` 极端态、暗色模式与本次改动相关页面截图（约 2–3 分钟，~20k–40k tokens）。
2. **发版前完整三端大验收** — 本地跑 Windows + Android Journey 1–3，触发或拉取 GitHub Actions `ios-simulator-e2e.yml` 的 iOS 模拟器 Artifact，统一审查三端全部 ~87 张截图并输出完整 Markdown 报告（本地约 6–10 分钟 + iOS CI 8–15 分钟，~180k–300k tokens）。
3. **高风险页面定向探索测试（Loopback Bridge）** — 以 `AI_TEST_BRIDGE=true` 启动 Windows 或 Android 应用并接入 `127.0.0.1:19317`，请用户指定 1–2 个目标页面做 10–15 步边界探索（空值、超长字符、大数字、快速连点、暗色 + 1.3x 字体），核对 `/errors` 与 `/db/summary` 后出报告（约 2–4 分钟，~60k–130k tokens）。
4. **仅审查最新 iOS CI 截图** — 拉取最新一次 `ios-simulator-e2e.yml` Artifact，核对 `error_summary.json` 并按 UI Checklist 审查 iOS 截图（约 1–2 分钟，~30k–60k tokens）。
5. **仅跑单元测试与静态检查** — 仅运行 `flutter analyze` 与 `flutter test`（约 30 秒，0 视觉审图 Token）。

*Skip Step 0 only when the user already explicitly specified both the target mode and scope.*

### 1. Prepare Targets & Artifacts

Choose the platforms in scope for this run:

- **Headless cross-platform dry-run (Windows + Android layouts via `flutter-tester`)**:
  ```bash
  flutter test -d flutter-tester integration_test/journey_1_inventory_persistence_test.dart
  flutter test -d flutter-tester integration_test/journey_2_ui_matrix_test.dart
  flutter test -d flutter-tester integration_test/journey_3_export_backup_sync_test.dart
  ```
- **Local Windows desktop (interactive / exploratory via Loopback Bridge)**:
  ```bash
  flutter run -d windows \
    --dart-define=AI_TEST_BRIDGE=true \
    --dart-define=AI_TEST_BRIDGE_PORT=19317
  ```
- **Local Android device or emulator (interactive / exploratory via Loopback Bridge)**:
  ```bash
  adb devices
  adb forward tcp:19317 tcp:19317
  flutter run -d <android-device-id> \
    --dart-define=AI_TEST_BRIDGE=true \
    --dart-define=AI_TEST_BRIDGE_PORT=19317
  ```
- **Optional compile-time `--dart-define` overrides** (all stripped in standard/release builds where `AI_TEST_BRIDGE` and `AI_TEST_MODE` default to `false`):
  - `AI_TEST_BRIDGE=true` (canonical) or `AI_TEST_MODE=true` — enables Test Mode, isolated temp SQLite storage, `TestErrorCollector`, `TestModePlatformIO`, and starts the loopback bridge on `127.0.0.1`.
  - `AI_TEST_BRIDGE_PORT=19317` — override loopback bridge port (`0`–`65535`, default `19317`).
  - `AI_TEST_DATA_DIR=<abs-path>` — pin an isolated on-disk SQLite root directory (defaults to a fresh system temp directory).
  - `AI_TEST_TARGET_PLATFORM=windows|android|ios` — override `TargetPlatform` layout.
  - `AI_TEST_THEME_MODE=light|dark|system` — initial theme override.
  - `AI_TEST_TEXT_SCALE=1.0|1.3` — initial text scale factor (`0.5`–`3.0`).
  - `AI_E2E_OUTPUT_DIR=<abs-path>` — override artifact root (default `build/ai_e2e_artifacts`).
  - `AI_E2E_ALL_PLATFORMS=true` — force both desktop and mobile test cases to run regardless of host OS.
- **Pull GitHub Actions iOS Simulator artifacts (when iOS CI run is available)**:
  ```bash
  gh run list --workflow ios-simulator-e2e.yml --limit 5
  gh run download <run-id> --dir build/ai_e2e_artifacts/ios_ci
  ```
  *(Mark iOS as `Not Run (CI pending)` in the report if no artifact exists yet for the target commit.)*

**Completion criterion**: Every in-scope target is either running (`GET http://127.0.0.1:19317/health` returns `{"status":"ok",...}` for bridge targets) or has its artifact directory ready.

### 2. Run Deterministic `integration_test` Journeys (Journey 1–3)

Read the natural-language journey specs in [docs/testing/journeys/README.md](../../../docs/testing/journeys/README.md) before evaluating results:
- Journey 1: [journey-1-inventory-persistence.md](../../../docs/testing/journeys/journey-1-inventory-persistence.md) (`integration_test/journey_1_inventory_persistence_test.dart`)
- Journey 2: [journey-2-ui-matrix.md](../../../docs/testing/journeys/journey-2-ui-matrix.md) (`integration_test/journey_2_ui_matrix_test.dart`)
- Journey 3: [journey-3-export-backup-sync.md](../../../docs/testing/journeys/journey-3-export-backup-sync.md) (`integration_test/journey_3_export_backup_sync_test.dart`)

Run on target device (`-d windows`, `-d <android-id>`, or `-d flutter-tester` for local verification):
```bash
flutter test -d <device> integration_test/journey_1_inventory_persistence_test.dart
flutter test -d <device> integration_test/journey_2_ui_matrix_test.dart
flutter test -d <device> integration_test/journey_3_export_backup_sync_test.dart
```

When running on a physical Android device or emulator, `Directory.current` is read-only `/`, so `E2eArtifactWriter` writes to the app sandbox temp directory (`cache/jiumi_ai_e2e_artifacts/`) unless overridden via `--dart-define=AI_E2E_OUTPUT_DIR=<writable-path>`. Pull the Android artifacts into `build/ai_e2e_artifacts/` via `adb`:
```bash
mkdir -p build/ai_e2e_artifacts
adb -s <android-device-id> exec-out run-as com.jiumi.inventory \
  tar -cf - -C cache/jiumi_ai_e2e_artifacts . | tar -xf - -C build/ai_e2e_artifacts
```

Artifacts are written to:
```text
build/ai_e2e_artifacts/<run_name>/<platform>/
├── 01_<platform>_<step_slug>.png
├── ...
├── error_summary.json
└── error_summary.txt
```
Where `<run_name>` is `journey_1_inventory_persistence`, `journey_2_ui_matrix`, or `journey_3_export_backup_sync`, and `<platform>` is `windows`, `android`, or `ios`.

Inspect every generated `error_summary.json` and confirm:
- `p0Passed == true`
- `totalErrors == 0`
- `overflowCount == 0`

**Completion criterion**: Every in-scope journey has executed and every `error_summary.json` has been read and recorded.

### 3. Exploratory Edge-Case Testing via Loopback Bridge

When testing high-risk changed screens or edge cases on a live Windows or Android build (`AI_TEST_BRIDGE=true`), drive the app strictly through `http://127.0.0.1:19317` (never host mouse/keyboard automation):

| Method & Path | Purpose | Request Body / Query |
| --- | --- | --- |
| `GET /health` | Verify bridge liveness, platform, active `themeMode` & `textScaleFactor` | — |
| `GET /tree` | Inspect keyed/interactive widget nodes & semantics bounds | — |
| `GET /screenshot` | Capture current viewport as PNG (`image/png`) | `?pixelRatio=1.0` (`0.5`–`4.0`) |
| `POST /action` | Dispatch deterministic UI action | `{"type":"tap","key":"top_register_button"}` (or `"text"`, or `"x","y"`)<br>`{"type":"enter_text","key":"register_item_code_field","value":"JM-999","replace":true,"submit":false}`<br>`{"type":"scroll","dy":-300}` (optional `"dx"`, `"key"`, `"text"`, `"x"`, `"y"`)<br>`{"type":"back"}` |
| `POST /display` | Switch theme or font scale at runtime | `{"themeMode":"dark","textScaleFactor":1.3}` or `{"reset":true}` |
| `GET /errors` | Fetch captured Flutter/async errors & `RenderFlex overflowed` list | — |
| `POST /errors/reset` | Clear error buffer before a focused exploratory scenario | `{}` |
| `GET /db/summary` | Read-only SQLite counts & summaries for **Warehouses**, **Styles**, **SKUs**, **On-Hand Quantities**, and recent **Stock Movements** | — |

Exploratory loop per high-risk screen:
1. `POST /errors/reset`
2. Navigate and interact via `GET /tree` + `POST /action` (test boundary inputs: zero quantity, rapid `+`/`−`, duplicate **Item Code**/**Color**/**Size**, narrow width, `dark` + `1.3x` via `POST /display`).
3. Verify persisted state via `GET /db/summary`.
4. Capture evidence via `GET /screenshot` and check `GET /errors` (`totalErrors == 0`, `overflowCount == 0`).

**Completion criterion**: Every changed/high-risk flow has been exercised, its `GET /errors` output checked, and its `GET /db/summary` reconciled with UI state.

### 4. Unified 3-Platform Visual Review Checklist

Inspect **every** captured PNG across Windows (`1280×800`, `960×640`), Android (`390×844`, `1.0x`/`1.3x`), and iOS Simulator (`390×844`, `1.0x`/`1.3x`) covering light/dark themes and `empty` / `standardSeed` / `extremeStress` datasets. Check all 7 items on every screenshot:

1. **No `RenderFlex overflowed` / yellow-black stripes**: Zero overflow banners in screenshots and `overflowCount == 0` in `error_summary.json`.
2. **No truncation or clipping of core fields**: **Item Code**, **Color**, **Size**, **On-Hand Quantity** (including 5-digit numbers like `98765`), and primary action labels remain readable and unclipped.
3. **No overlap or occlusion**: Buttons, stepper controls (`+`/`−`), text inputs, bottom sheets, dialogs, and FAB/CTAs never overlap or block tap targets.
4. **Dark-mode contrast & surface separation**: Text, borders, badges (e.g. zero-stock badge), disabled states, and card elevations remain clearly legible in `dark` theme.
5. **`1.3x` accessibility font scale**: Mobile portrait (`390×844`) at `1.3x` wraps or scrolls cleanly without squeezing controls out of bounds.
6. **No raw error keys or invalid literals**: Zero occurrences of `null`, `NaN`, `Instance of`, unhandled exception text, or raw l10n key names.
7. **Alignment & spacing consistency**: Card padding, row baselines, icon-to-text alignment, and dialog margins stay visually balanced across platforms.

**Completion criterion**: Every screenshot in `build/ai_e2e_artifacts/` (plus any downloaded iOS CI artifacts) has been visually audited against all 7 checklist items.

### 5. Defect Grading Gate (P0 vs P1)

Classify every finding strictly:

- **P0 — Blocking (Overall Verdict: FAIL)**:
  - Any uncaught Flutter or platform async exception (`totalErrors > 0`).
  - Any `RenderFlex overflowed` layout error (`overflowCount > 0` or visible overflow stripes).
  - Any persisted data mismatch across restart, `.xlsx` export, `.jmbak` backup/restore, or loopback **LAN Sync**.
  - Any occluded, unreachable, or unclickable interactive control.
  - Any clipped or unreadable core number/label (**Item Code**, **Color**, **Size**, **On-Hand Quantity**, primary CTA).
  - Raw exception text, `null`, `NaN`, or broken localization key visible in UI.
- **P1 — Warning (Report Only, does not fail gate by itself)**:
  - Minor alignment drift (1–4 px) or slightly uneven spacing.
  - Suboptimal but still readable contrast in secondary text/borders.
  - Graceful ellipsis truncation on extreme stress strings where core meaning and numbers remain intact.

### 6. Produce Structured Report & Manual Smoke Handoff

1. Fill out [docs/testing/report-template.md](../../../docs/testing/report-template.md) completely — include Overall Verdict (`PASS` if zero P0, `FAIL` if any P0), 3-platform matrix table, every P0/P1 finding with reproduction steps, and the full screenshot & `error_summary.json` evidence index.
2. Remind the human reviewer to complete the 2-minute hardware smoke check in [pre-release-manual-smoke.md](../../../docs/testing/journeys/pre-release-manual-smoke.md) before cutting a release.
3. Confirm `git status` is clean of any source-code edits.
