# Journey 2: UI Visual Matrix Inspection

- **Automated Test**: `integration_test/journey_2_ui_matrix_test.dart`
- **Artifact Run Name**: `journey_2_ui_matrix`
- **Platforms**: Windows, Android, iOS

## Preconditions

1. App launches in isolated Test Mode with `AiTestDisplayController` wired for runtime `ThemeMode` and `textScaleFactor` switching.
2. `TestFixtureSeeder` seeds real on-disk SQLite databases through `InventoryService.registerStock` (creating genuine **Styles**, **SKUs**, and **Stock Movements**) for each of the 3 dataset presets:
   - `empty`: Default **Warehouses** (`仓库 A`, `仓库 B`), zero **Styles** / **SKUs**.
   - `standardSeed`: Realistic multi-**Style** apparel catalog (`JM-2026-01`, `JM-2026-02`, `JM-2026-03` in `仓库 A`, `WB-1001` in `仓库 B`) including a zero-quantity **SKU** (`JM-2026-01` `白色` / `M`, **On-Hand Quantity** `0`).
   - `extremeStress`: Ultra-long **Item Codes**, **Colors**, **Sizes**, style notes, and 5-digit **On-Hand Quantities** (`12345`, `50000`, `98765`, `65432`) plus a zero-stock **SKU**.

## Coverage Matrix

### Windows Desktop
- **Viewports**: Standard (`1280×800`) and narrow minimum usable window (`960×640`).
- **Themes**: `light` and `dark`.
- **Datasets**: `empty`, `standardSeed`, `extremeStress`.
- **Screens & Dialogs Captured**:
  - Main inventory screen across all `3 presets × 2 viewports × 2 themes` (`12` views).
  - Register Stock Dialog (`standardSeed` `1280×800` `light`; `extremeStress` `960×640` `dark`).
  - Settings & Warehouse Management Dialog (`standardSeed` `1280×800` `light`; `extremeStress` `960×640` `dark`).

### Mobile Portrait (Android & iOS)
- **Viewport**: Standard portrait (`390×844`).
- **Font Scale**: `1.0x` (`scale1_0`) and `1.3x` (`scale1_3`).
- **Themes**: `light` and `dark`.
- **Datasets**: `empty`, `standardSeed`, `extremeStress`.
- **Screens, Sheets & Pages Captured**:
  - Main inventory screen across all `3 presets × 2 scales × 2 themes` (`12` views).
  - Warehouse Switcher Bottom Sheet, Register Stock Page, and Mobile Settings Page on `standardSeed` (`light`, `1.0x`) and `extremeStress` (`dark`, `1.3x`).

## Acceptance Criteria

### Functional & Gate (P0)
- `Theme.of(context).brightness` matches every requested `light`/`dark` state.
- `MediaQuery.textScalerOf(context)` matches `1.0x` and `1.3x` on mobile matrix steps.
- `error_summary.json` reports `p0Passed: true`, `totalErrors: 0`, `overflowCount: 0` across every matrix cell (especially `extremeStress` at `960×640` and `390×844` `1.3x`).

### Visual (Checklist)
- Zero `RenderFlex overflowed` stripes or clipped core numbers (`98765`, `50000`, `12345`).
- Zero-stock **SKU** badge remains legible in both `light` and `dark` themes.
- Inline `+`/`−` steppers, quantity inputs, top bar actions, bottom CTA, and dialog buttons remain unoccluded and aligned at `960×640` and `390×844` `1.3x`.
- Extreme long **Item Codes**, **Colors**, **Sizes**, and notes wrap or ellipsize gracefully without breaking card geometry.
