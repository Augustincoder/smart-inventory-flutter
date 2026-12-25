# GEMINI.md — Smart Inventory Flutter (Android) Engineering Contract

## 1. Project Identity & Scope
- **Domain:** Offline-first Android mobile client for a single retail grocery & household goods store (Uzbekistan, currency: `UZS`, UI language: **Uzbek Latin**).
- **Backend Contract:** Connects to the deployed FastAPI backend on Northflank (`docs/ARCHITECTURE.md` & `/openapi.json`).
- **Platform Strategy:**
  - **Current Target:** Android (`minSdk = 24`, `compileSdk = 36`, `targetSdk = 36`) with camera barcode scanning (`mobile_scanner`).
  - **Future-Proofing:** Keep `core/`, `data/`, `domain/`, and `sync/` 100% platform-agnostic pure Dart so the upcoming Flutter Windows Desktop client can reuse the exact same database, sync engine, and business logic without rewriting.

---

## 2. Strict Technology Stack

### Allowed Packages (MVP)
- **SDK:** Flutter 3.50+ / Dart 3.14+ (strict null safety)
- **State Management & DI:** `flutter_riverpod` ^3.5.0 (`Notifier` / `AsyncNotifier` — no legacy `StateProvider` or `ChangeNotifier`)
- **Local Database (Offline-First):** `drift` ^2.36.0 + `drift_dev` ^2.36.0 + `drift_flutter` ^0.3.1 + `sqlite3` ^3.9.3 + `path_provider` ^2.1.6 + `path` ^1.9.1
- **Networking:** `dio` ^5.11.1 (with queued JWT refresh interceptor)
- **Navigation:** `go_router` ^18.2.0 (role-aware route guards for `owner` vs `cashier`)
- **Camera Barcode Scanner:** `mobile_scanner` ^7.5.1
- **Secure Token Storage:** `flutter_secure_storage` ^11.2.0 (Android Keystore / AES-GCM cipher)
- **Non-Sensitive Preferences:** `shared_preferences` ^2.5.6 (ONLY for `device_id`, `api_base_url`, theme/sound toggles)
- **Exact Math:** `decimal` ^3.2.7 (for all currency and quantity arithmetic)
- **Utilities:** `uuid` ^4.7.0 (UUIDv4), `connectivity_plus` ^7.3.2, `intl` ^0.20.3 (UZS & date formatting)
- **Testing & Lints:** `flutter_test`, `mocktail` ^1.0.5, `build_runner` ^2.17.1, `flutter_lints` ^6.0.0, `drift` in-memory `NativeDatabase.memory()`

### Strictly Forbidden
- **NO `double` for money or quantities** (never store or calculate `cost_price`, `selling_price`, `quantity`, `line_total`, or `current_stock` as `double` — IEEE-754 rounding errors will break ledger math).
- **NO JWT tokens in SQLite or `SharedPreferences`.** Tokens MUST live exclusively in `flutter_secure_storage`.
- **NO direct `Dio` or `Drift` calls inside UI Widgets.** All UI reads/writes go through Riverpod controllers/repositories.
- **NO heavy/fragile OEM background daemons (`workmanager`) in MVP** (Xiaomi/Samsung aggressively kill background workers). Use foreground connectivity listener + `AppLifecycleState.resumed` + periodic foreground timer + manual Sync Center.
- **NO silent dropping of failed offline events.** Every failed sync event must remain inspectable in the Sync Center.

---

## 3. Repository Structure (Clean Feature-First)

```text
smart_inventory_app/
├── GEMINI.md
├── pubspec.yaml
├── analysis_options.yaml          # Strict lints
├── docs/
│   ├── ARCHITECTURE.md
│   ├── DESIGN_SYSTEM.md           # Warm Swiss Fintech Ledger UI/UX contract (v1.3.0+)
│   ├── ROADMAP.md
│   └── ANDROID_RELEASE.md
├── lib/
│   ├── main.dart
│   ├── app.dart                   # MaterialApp.router, theme, lifecycle sync hook
│   ├── core/
│   │   ├── config/
│   │   │   └── app_config.dart    # --dart-define API_BASE_URL, timeouts
│   │   ├── constants/
│   │   │   └── app_strings_uz.dart
│   │   ├── network/
│   │   │   ├── dio_client.dart    # Queued JWT refresh interceptor
│   │   │   └── api_exception.dart # Matches backend {"error": {code, message}}
│   │   ├── security/
│   │   │   └── token_storage.dart # flutter_secure_storage wrapper
│   │   ├── utils/
│   │   │   ├── decimal_utils.dart # ROUND_HALF_UP, scale(2)/scale(3), UZS format
│   │   │   ├── device_id.dart     # Persistent UUID device_id ("android-xxxx")
│   │   │   └── dumb_scale_calc.dart
│   │   └── theme/
│   │       └── app_theme.dart     # High-contrast, 48dp+ touch targets
│   ├── data/
│   │   ├── local/
│   │   │   ├── app_database.dart  # Drift database & schema version
│   │   │   ├── converters/
│   │   │   │   └── decimal_converter.dart
│   │   │   ├── tables/            # Categories, Products, Outbox, Deltas, Sales, Meta
│   │   │   └── daos/              # ProductDao, SyncDao, SalesDao
│   │   └── remote/
│   │       ├── auth_api.dart
│   │       ├── catalog_api.dart
│   │       ├── inventory_api.dart
│   │       ├── sync_api.dart
│   │       └── reports_api.dart
│   ├── sync/
│   │   ├── sync_engine.dart       # Mutex-locked Push-before-Pull engine
│   │   ├── sync_state.dart        # Idle / Syncing / Offline / Error + counts
│   │   └── connectivity_watcher.dart
│   └── features/
│       ├── auth/                  # Login screen, AuthController, RBAC guard
│       ├── shell/                 # Role-based BottomNavigationBar + Offline Banner
│       ├── scanner/               # Reusable debounced Android camera scanner sheet
│       ├── pos/                   # Fast checkout, Cart, Dumb Scale sheet, Change calc
│       ├── sales/                 # Local & recent sales list, Return (Vozvrat), Write-off
│       ├── shopping_list/         # Owner Bozorlik -> 1-tap Convert to Stock Receipt
│       ├── inventory/             # Stock Receipt (unit/package), Stocktaking (Reviziya)
│       ├── products/              # Owner Catalog CRUD, Barcode scan create/edit, PLU
│       ├── reports/               # Owner Summary (revenue, cost, profit, top-10, negative)
│       └── sync_center/           # Pending & Failed Outbox inspector, manual retry
└── test/
    ├── core/
    ├── data/
    ├── sync/
    └── features/
```

---

## 4. Non-Negotiable Client Invariants (NEVER VIOLATE)

1. **Exact Decimal Persistence & Serialization:**
   - All money (`UZS`, scale 2) and quantities (`kg`/`pcs`/`l`, scale 3) MUST use `Decimal` in Dart and `TEXT` in Drift SQLite via `DecimalConverter`.
   - Format outgoing JSON strings strictly with fixed decimals (e.g., `"14000.00"`, `"0.448"`) to match FastAPI Pydantic `Decimal` parsing.

2. **Optimistic Stock Projection (No Race Conditions):**
   - NEVER overwrite `local_products.server_stock` during an offline sale, receipt, or write-off.
   - Instead, inside ONE Drift SQLite transaction:
     1. Insert the event into `sync_outbox` with a client-generated `UUIDv4` (`event_id`).
     2. Insert stock delta rows into `pending_stock_deltas` linked to `event_id`.
   - Displayed stock in UI MUST ALWAYS be computed as:
     `effective_stock = server_stock + SUM(pending_stock_deltas.delta)`
   - When `/api/v1/sync/push` returns `applied` or `duplicate` for `event_id`, delete both the `sync_outbox` row and its `pending_stock_deltas` rows in one transaction, then immediately run `pull` to refresh `server_stock`.

3. **Push-Before-Pull & Single-Flight Mutex:**
   - `SyncEngine.syncNow()` MUST be guarded by an async mutex/flag so concurrent triggers (connectivity change + timer + manual tap) NEVER run overlapping sync cycles.
   - ALWAYS execute `push` (batches of max 100 pending events, FIFO by `created_at`) BEFORE `pull(since: last_sync_at)`.

4. **Offline-First Checkout Guarantee:**
   - The POS screen (`features/pos`) MUST work at 100% speed with Airplane Mode enabled.
   - Creating a sale, return, or write-off NEVER waits for an HTTP request. It commits to Drift (`sync_outbox` + `local_sales` + `pending_stock_deltas`), gives immediate success feedback, and triggers a non-blocking background `syncNow()`.

5. **Dumb Scale (`kg`) Dual Input:**
   - For any product with `unit_type == 'kg'`, the quantity sheet MUST offer two synchronized input modes:
     - **Og‘irlik (kg)** -> computes `line_total = (qty * selling_price)` rounded to `0.01` (`ROUND_HALF_UP`).
     - **Summa (so‘m)** -> sends `line_total` (and locally displays preview `qty = line_total / selling_price` rounded to `0.001`).
   - Block submission if derived quantity `< 0.001` or `selling_price <= 0`.

6. **Barcode Scanner Ergonomics (Android):**
   - `mobile_scanner` fires continuously at 30–60 FPS. MUST enforce a per-barcode cooldown/debounce of **1500 ms** in continuous POS mode, accompanied by `HapticFeedback.mediumImpact()` and a brief visual highlight/beep.
   - Always provide a torch (flash) toggle and a 1-tap manual barcode/PLU search fallback for damaged labels.

7. **Strict RBAC Isolation & Safe Logout:**
   - `cashier` MUST NEVER see Owner-only tabs (Bozorlik, Kirim, Reviziya, Hisobotlar, Katalog tahriri) or `cost_price` fields.
   - **Logout Guard:** Before logging out or switching users, check `sync_outbox` count. If unsynced (`pending` or `failed`) events exist, BLOCK logout with a clear Uzbek warning prompting the user to sync first (with an explicit Owner-only "Majburiy chiqish" override if ever needed). On confirmed logout, wipe `flutter_secure_storage` AND clear all Drift tables so no owner `cost_price` leaks to a subsequent `cashier` login.

8. **100% Backend Payload Alignment:**
   - `event_type` values in `sync/push`: `sale`, `return`, `write_off`, `receipt`.
   - `payment_type` values: `cash`, `card`, `debt`, `mixed`.
   - `unit_type` values: `pcs`, `kg`, `l`.
   - `input_mode` values (receipts): `unit`, `package`.
   - All timestamps sent to backend MUST be UTC ISO-8601 (`DateTime.now().toUtc().toIso8601String()`).

9. **UI/UX Design System Contract (`Warm Swiss Fintech Ledger`):**
   - Read and strictly follow [docs/DESIGN_SYSTEM.md](docs/DESIGN_SYSTEM.md) before adding or editing any UI screen, bottom sheet, dialog, chart, or theme token.
   - Use bundled offline `PlusJakartaSans` + `Inter` fonts (`AppTypography.tabular` / `AppTypography.displayFigure`), warm stone canvas (`#F5F4F0`), warm obsidian (`#141413`), deep forest emerald (`#0F5D46`), `AppGroupedSection` / lazy grouped ledger rows, `AppPillTrack<T>`, and `showAppFloatingSheet` (`AppFloatingSheetFrame`).

---

## 5. Agent Execution & Verification Workflow

Before marking ANY phase complete, you MUST:
1. Run `dart run build_runner build --delete-conflicting-outputs` whenever Drift tables or generated files change.
2. Run `flutter analyze` — MUST exit with **0 errors and 0 warnings**.
3. Write and run unit/widget tests (`flutter test`) covering:
   - Exact `Decimal` calculations & Dumb Scale edge cases.
   - Drift in-memory DB queries, optimistic stock projection, and outbox atomicity.
   - `SyncEngine` Push-before-Pull, `applied`/`duplicate`/`error` handling, and mutex concurrency guard.
   - RBAC UI visibility (`owner` vs `cashier`).
4. Never skip tests or claim a phase is finished without verifying `flutter analyze` and `flutter test` pass 100%.