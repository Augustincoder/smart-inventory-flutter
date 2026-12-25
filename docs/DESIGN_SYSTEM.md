# DESIGN_SYSTEM.md — Warm Swiss Fintech Ledger (Smart Ombor v1.3.0+)

> **Mandatory reading for AI agents and contributors:** Read this document **before** adding, redesigning, or modifying any Flutter UI screen, bottom sheet, dialog, chart, or theme token. Do NOT revert to default Material 3 widgets, system Roboto fonts, cold blue-slate grays, or boxed card-soup layouts.

---

## 1. Design Identity & Provenance

**Visual World:** **Warm Swiss Fintech Ledger** — introduced in **Smart Ombor v1.3.0** (`commit 656378e`).

Synthesizes real-world financial and retail product craft (referenced via `open-ui`, `impeccable`, `emil-design-eng`, and `unslop`) with a calm warm business palette built for **bright retail stores in Uzbekistan** and long 12-hour shifts:

| Reference Pattern | Source Inspiration | Adopted in Smart Ombor | Rejected (Anti-Goals) |
| --- | --- | --- | --- |
| Borderless elevated cards on soft canvas + dual-series crosshair trend chart | **Fold** (`1864182538`) | Seamless warm-stone canvas, curved dual-line chart, dashed average baseline, vertical snap crosshair | Loud multi-color saturated capsules |
| Floating 4-corner-rounded sheets + tonal action rows | **Family** (`1138593296`, `1940261900`) | `AppFloatingSheetFrame` (`28px` radius, `12px` inset), circular close button, borderless tonal rows | Decorative crypto animations & excessive empty space |
| Pill-track segmented control + grouped hairline ledger lists | **Five Cents** (`1106693964`) & **Revolut** (`1667894422`) | `AppPillTrack<T>`, `AppGroupedSection`, lazy grouped rows with `0.5px` inset dividers | Dark-only neon themes, 3D cards, glow effects |
| Dual synchronized currency/weight input | **Wise** (`1806648599`) | `DumbScaleSheet` (`so'm ↔ kg`) with stacked live conversion readout & `↕` swap control | Acid green (`#87EA5C`) & dark-only keypad |
| Fast retail `- 1 +` stepper & checkout dock | **Shop** (`1935488273`) & **Things 3** (`1926076783`) | Pill stepper inside POS cart, warm-obsidian floating checkout dock, light daytime surfaces | Purple accents, laggy animations on 100+/day taps |

---

## 2. Exact Design Tokens (`lib/core/theme/app_tokens.dart`)

Always reference `AppColors`, `AppSpacing`, `AppRadius`, `AppShadows`, `AppMotion`, and `AppTypography` — **never hardcode cold Slate grays** like `Color(0xFF94A3B8)`, `Color(0xFF334155)`, or `Color(0xFFF4F6F8)`.

### 2.1 Color Palette (`AppColors`)

| Token | Hex | Role & Contrast Rule |
| --- | --- | --- |
| `canvas` | `#F5F4F0` | Warm stone paper scaffold background (replaces cold gray). |
| `surface` | `#FFFFFF` | Primary crisp card, grouped list, and floating sheet surface. |
| `surfaceSubtle` | `#EFEEE9` | Tonal input fill, icon badge container, and `AppTonalActionRow` background. |
| `surfaceMuted` | `#E7E5DE` | `AppPillTrack` rail background and skeleton placeholder fill. |
| `inkPrimary` | `#141413` | Warm obsidian — primary headings, body text, and dark executive hero cards. |
| `inkSecondary` | `#575650` | Warm graphite — secondary labels & subtitles (≥ 7:1 on white). |
| `inkMuted` | `#66655E` | Warm muted ink — metadata & inactive nav labels (**≥ 5.4:1 on `#F5F4F0` canvas**, passes WCAG AA). Do NOT lighten! |
| `inkOnDarkMuted` | `#A8A7A0` | Muted labels on warm obsidian (`#141413`) hero cards & checkout dock. |
| `inkOnDarkSubtle` | `#D6D5CE` | Secondary metadata line on warm obsidian cards. |
| `border` | `#E6E4DC` | Whisper warm hairline divider (`0.5px` inside grouped sections). |
| `borderStrong` | `#D3D0C6` | Drag handle pills, dashed chart baseline, active outline controls. |
| `borderHairline` | `0x0D141413` | Ultra-subtle card outline (`~5%` obsidian) for crispness on low-DPI screens. |
| `brandSlate` | `#1C1C1A` | Warm carbon primary `ColorScheme.primary`. |
| `emerald` | `#0F5D46` | Deep forest business emerald — primary CTA fills (`FilledButton`), positive indicators. |
| `emeraldBright` | `#168362` | High-legibility emerald accent on dark dock (`To'lov`) & chart curve highlights. |
| `emeraldBg` / `emeraldBorder` / `emeraldInk` | `#ECF6F2` / `#BCE2D4` / `#0B4635` | Success/profit semantic pill & banner triad. |
| `amber` / `amberBg` / `amberBorder` / `amberInk` | `#B45309` / `#FEF7EC` / `#F5D8A8` / `#853C08` | Warning/low-stock/offline banner semantic triad. |
| `crimson` / `crimsonBg` / `crimsonBorder` / `crimsonInk` | `#B42318` / `#FDF2F1` / `#F6C7C2` / `#8E1B12` | Danger/negative-stock/loss/destructive semantic triad. |
| `infoBg` / `infoBorder` / `infoInk` | `#F1F4F9` / `#D5DFEE` / `#1E3A6D` | Neutral business insight banners. |

> **Dark Surface Rule:** On `#141413` / `LinearGradient([#201F1C, #141413])` executive cards, always use `AppColors.inkOnDarkMuted` (`#A8A7A0`), `AppColors.inkOnDarkSubtle` (`#D6D5CE`), `Color(0x26FFFFFF)` hairlines, and translucent emerald/crimson pills (`Color(0x2E168362)` + `#7CE8C1` ink). Never put cold blue-gray text on warm obsidian.

### 2.2 Spacing, Radius, Shadows & Motion

- **`AppSpacing`:** `xs = 4`, `sm = 8`, `md = 12`, `lg = 16`, `xl = 20`, `xxl = 24`.
- **`AppRadius`:** `sm = 10`, `md = 14`, `lg = 20`, `sheet = 28`, `pill = 999`.
- **`AppShadows`:**
  - `card`: soft ambient lift (`blur: 12, offset: (0, 2), alpha: 0x0A` + crisp `blur: 2, offset: (0, 1), alpha: 0x05`).
  - `floatingSheet`: deep floating lift (`blur: 28, offset: (0, 10), alpha: 0x1F`).
  - `subtlePill`: light lift (`blur: 4, offset: (0, 1), alpha: 0x0D`) for active `AppPillTrack` capsule and circular header icon buttons.
- **`AppMotion`:**
  - `fast = 140ms`, `medium = 220ms`, `easeOut = Cubic(0.22, 1, 0.36, 1)`.
  - **Frequency rule (`emil-design-eng`):** High-frequency cashier actions (100+ taps/day: POS cart `+`/`-`, quick picks, barcode scan commit) must feel **instant** — never add decorative entrance delays or heavy springs.
  - Always check `MediaQuery.disableAnimationsOf(context)` and collapse duration to `Duration.zero` when reduced motion is enabled.

---

## 3. Offline Typography (`assets/fonts/` + `pubspec.yaml`)

Fonts are bundled **100% locally** as static `.ttf` files (zero network dependency, works offline in Uzbekistan, full Uzbek Latin apostrophe/glyph support).

| Role | Font Family | Weights Bundled | Usage |
| --- | --- | --- | --- |
| Headings, UI Labels, Buttons, Nav, Display KPIs | `PlusJakartaSans` | 400, 500, 600, 700 | `AppBar` titles (`22px w700`, `-0.5` tracking), section headings, button labels, `AppPillTrack`, hero figures |
| Body Copy, Ledger Rows, Tabular Numbers | `Inter` | 400, 500, 600, 700 | All UZS amounts, quantities, percentages, dates, form text, list subtitles |

Helper methods in `AppTypography`:
- **`AppTypography.tabular(TextStyle? base)`** — applies `fontFamily: 'Inter'` + `FontFeature.tabularFigures()` so columns of UZS amounts align vertically.
- **`AppTypography.displayFigure(double size, {color, weight})`** — `PlusJakartaSans` + `tabularFigures` + `-0.03 * size` tracking for hero numbers (`Sof foyda`, checkout total, `DumbScaleSheet` readout).

---

## 4. Core Component Playbook (`lib/core/widgets/app_ui_components.dart`)

| Component | When to Use | Implementation Rules |
| --- | --- | --- |
| `AppSurfaceCard` | Single standalone content blocks (executive KPI summary, unified 3×2 quick actions dock, chart card). | Borderless soft shadow (`AppShadows.card`) + whisper `AppColors.borderHairline`. Never nest cards inside cards. |
| `AppGroupedSection` | Settings rows, dashboard breakdowns, static grouped lists (`Sozlamalar` → `Ilova va boshqaruv`). | Optional crisp title placed **above** ONE white container; children auto-separated by `0.5px` inset `AppColors.border` hairlines. |
| **Lazy Grouped Ledger Pattern** | Long scrollable lists (`Ombor` catalog, `POS` cart). | Use `ListView.separated` with `Material(color: AppColors.surface)` where `index == 0` rounds top `AppRadius.lg`, `index == last` rounds bottom `AppRadius.lg`, middle rows are flat, and `separatorBuilder` draws a `ColoredBox(color: AppColors.surface, child: Divider(height: 0.5, thickness: 0.5, indent: 16, endIndent: 16))`. Preserves virtual scrolling for 1,000+ products! |
| `AppPillTrack<T>` | Period selectors (`Bugun | Kecha | 7 kun | 30 kun | Ixtiyoriy`), sort toggles, `Kassa yopish | Xarajatlar`, `Summa | Og'irlik`. | Replaces Material `SegmentedButton` and separate bordered `ChoiceChip`s. Prefer `scrollable: false` when labels fit symmetrically at `360dp` width. |
| `showAppFloatingSheet<T>` + `AppFloatingSheetFrame` | All primary interactive bottom sheets (`Checkout`, `DumbScale`, `ProductInventorySheet`, `DeadStockActionSheet`, category pickers, price check). | Floating `12px`-inset card, `28px` radius, top drag pill, title/subtitle, circular tonal `×` button. **Must** place `Material(color: AppColors.surface)` *inside* `DecoratedBox(boxShadow: ...)` so `ListTile`/`InkWell` ripples render visibly! |
| `AppTonalActionRow` | Action rows inside floating sheets (`Kirim qilish`, `Reviziya`, destructive actions). | Borderless `AppColors.surfaceSubtle` (or `AppColors.crimsonBg` when `destructive: true`), `minHeight: 52`. |
| `_CleanBottomNavBar` (`role_shell_screen.dart`) | Persistent bottom navigation shell. | `62px` height + `SafeArea(top: false)`, `0.5px` top hairline, `20×2.5px` obsidian top indicator on active tab, outlined/filled icons, `>= 12sp` labels, `ValueKey('shell_nav_tab_<location>')`. Never bring back the Material 3 grey oval pill. |
| `SalesTrendChartCard` (`analytics_charts.dart`) | Owner Dashboard hourly & daily trend charts. | Smooth cubic Bézier `CustomPaint` (`_FoldTrendLinePainter`) with translucent gradient fill, dashed average baseline, vertical snap crosshair, active halo dot, and `_AlignedChartXAxis` (shows 5–6 evenly spaced ticks including `0`, `activeIndex`, and `count - 1` so X-axis labels always align with chart positions). |
| `AppSubPageHeader` | Sub-pages without outer shell `AppBar`. | Seamless `AppColors.canvas` background, soft circular white back button, `PlusJakartaSans 17px w600` title, `0.5px` bottom hairline. |
| `TactilePress` | Primary CTAs (`To'lov`, `Chekni yopish`, `Sinxronlash`, `Saqlash`). | Subtle `scale(0.97)` press feedback with `AppMotion.fast`, respects `disableAnimationsOf`. |

---

## 5. Strict Anti-Patterns & Known Flutter 3.50 Guardrails

1. **NO card-soup:** Do not wrap every product row, cart line, or settings row in its own bordered white `AppSurfaceCard`. Use `AppGroupedSection` or the lazy grouped ledger pattern.
2. **NO `WidgetStateTextStyle` inside `ChipThemeData.labelStyle`:** On Flutter 3.50 + Material 3, it causes unselected `FilterChip` labels (e.g. `Tugagan (0)`) to render white text on a white background. Keep `ChipThemeData.labelStyle` as a plain `TextStyle(color: AppColors.inkSecondary)` and pass explicit `labelStyle` on dark-selected chips.
3. **NO `Tooltip` wrapping a `TextButton` inside `TextFormField.suffixIcon`:** Triggers Flutter 3.50's `Invisible SemanticsNodes should not be added to the tree` assertion when scrolled partially off-screen. Use `Semantics(label: ..., button: true)` (as in `MoneyField`).
4. **NO unhosted `ListTile` inside `DecoratedBox(color: ...)`:** In `AppFloatingSheetFrame`, `DecoratedBox` carries only `boxShadow` + `borderRadius`, while an inner `Material(color: AppColors.surface)` owns the white background and ink splash surface.
5. **Single semantic `Text.rich` for multi-styled chart/metric readouts:** Keeps widget tests like `find.textContaining("Zarar: -50 000 so'm")` working reliably while preserving separate colors/weights for label and value.
6. **360dp narrow-phone discipline:** Every action bar (`Ombor` 4-pill row), `AppPillTrack`, `DashboardExecutiveCard`, and floating sheet must render at **360×760dp** with zero `RenderFlex` overflow and zero clipped labels.
7. **Navigation labels ≥ 12sp & touch targets ≥ 48×48dp:** Enforced by `test/features/ui/phase8_ux_l10n_and_services_test.dart`.
8. **Uzbek Latin copy & RBAC:** Never add trailing `.` or `!` on short UI labels/buttons. Never expose `cost_price`, `Tannarx`, `Sof foyda`, `Yuk xati (AI)`, or Owner routes to `cashier`.

---

## 6. Key Files & Verification Checklist

- **Tokens & Theme:** [app_tokens.dart](../lib/core/theme/app_tokens.dart), [app_theme.dart](../lib/core/theme/app_theme.dart)
- **Shared Primitives:** [app_ui_components.dart](../lib/core/widgets/app_ui_components.dart), [money_field.dart](../lib/core/widgets/money_field.dart)
- **Shell & Banner:** [role_shell_screen.dart](../lib/features/shell/presentation/role_shell_screen.dart), [sync_status_banner.dart](../lib/features/shell/presentation/sync_status_banner.dart)
- **Reference Screens:**
  - Dashboard & Charts: [owner_dashboard_screen.dart](../lib/features/reports/presentation/owner_dashboard_screen.dart), [dashboard_financial_cards.dart](../lib/features/reports/presentation/widgets/dashboard_financial_cards.dart), [analytics_charts.dart](../lib/features/reports/presentation/analytics_charts.dart)
  - POS & Sheets: [pos_screen.dart](../lib/features/pos/presentation/pos_screen.dart), [dumb_scale_sheet.dart](../lib/features/pos/presentation/dumb_scale_sheet.dart), [checkout_sheet.dart](../lib/features/pos/presentation/checkout_sheet.dart)
  - Inventory & Settings: [product_catalog_screen.dart](../lib/features/products/presentation/product_catalog_screen.dart), [product_inventory_sheet.dart](../lib/features/products/presentation/widgets/product_inventory_sheet.dart), [sync_center_screen.dart](../lib/features/sync_center/presentation/sync_center_screen.dart)
- **UI Regression Tests:** [audit_remediation_regression_test.dart](../test/features/ui/audit_remediation_regression_test.dart), [phase8_ux_l10n_and_services_test.dart](../test/features/ui/phase8_ux_l10n_and_services_test.dart)

Before committing any UI change:
1. Run `flutter analyze` → must return **0 issues**.
2. Run `flutter test` → must pass **100%**.
3. Verify visually on `emulator-5554` (safe capture: `adb shell screencap -p /sdcard/x.png` then `adb pull`).
