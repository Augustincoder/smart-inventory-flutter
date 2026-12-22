# Smart Ombor (Flutter Android) — Audit Remediation Master Plan

> **Manba:** [docs/android_audit.md](file:///C:/Users/orvex/code/securestore/flutter/docs/android_audit.md)
> **Boshlang‘ich holat (Phase 0 baseline):**
> - `flutter analyze` → `No issues found! (ran in 124.4s)`
> - `flutter test` → `125/125 All tests passed!`
> **Boshqaruv qoidasi:** Har bir bosqich tugagach qisqa o‘zbekcha hisobot beriladi va keyingi bosqichga o‘tish uchun foydalanuvchidan ruxsat kutiladi.

---

## Umumiy Progress

- [x] **Phase 0** — Audit xulosasini yakunlash (`docs/android_audit.md`) va Master Rejani tuzish (`docs/AUDIT_REMEDIATION_PLAN.md`)
- [x] **Phase 1** — Moliyaviy Aniqlik va Hisobot Invariantlari
- [x] **Phase 2** — Offline-First Sync Engine & Optimistik Qoldiq Yaxlitligi
- [x] **Phase 3** — Offline Cache, Session Isolation & Security Hardening
- [x] **Phase 4** — POS, Checkout, Aralash To‘lov va Savat Barqarorligi
- [x] **Phase 5** — Ombor, Kirim, AI Yuk Xati, Bozorlik va Reviziya
- [x] **Phase 6** — Kassa, Xarajatlar, Nasiya Daftari va Yetkazib Beruvchilar
- [x] **Phase 7** — Memory, Performance, Scanner va Android Native Update
- [x] **Phase 8** — Global UI/UX, Accessibility, Lokalizatsiya va Arxitektura Refaktoringi
- [x] **Phase 9** — Yakuniy Regression Testlar, Audit Tasdiqlash va Release Tayyorlik

---

## [x] Phase 0 — Audit xulosasini yakunlash va Master Reja
- **Maqsad:** `docs/android_audit.md` dagi uzilib qolgan 23-bo‘limni yakunlash, 24–27-bo‘limlarni (Update/Native, Katalog/Srok/Xodimlar/L10N, Test strategiyasi, Roadmap) qo‘shish va barcha Audit ID larni qamrab oluvchi bajarish rejasini tuzish.
- **Tegilgan fayllar:**
  - `docs/android_audit.md`
  - `docs/AUDIT_REMEDIATION_PLAN.md`
- **Tekshiruv:** Bazaviy `flutter analyze` (0 muammo) va `flutter test` (125/125 passed) qayd etildi. Production kodiga o‘zgartirish kiritilmadi.

---

## [x] Phase 1 — Moliyaviy Aniqlik va Hisobot Invariantlari
- **Maqsad:** Barcha asosiy moliyaviy ko‘rsatkichlar, chegirma/qaytarish hisob-kitoblari, sana zonasi va grafiklar matematik jihatdan aniq va chalg‘itmaydigan bo‘lishini ta’minlash.
- **Audit ID lar:**
  - `FIN-01` (🔴 P0): `trueNetProfit` asosiy KPI ("Sof foyda"), `grossProfit` esa "Yalpi foyda"; `trueNetProfit` yo‘q bo‘lsa `grossProfit` ga jim fallback qilmaslik.
  - `FIN-03` (🔴 P0): Chegirmali savatni qaytarishda proporsional chegirma taqsimoti (`RefundCalculator`) va `0 <= totalRefundedAmount <= originalPaidAmount` invarianti.
  - `FIN-04` (🔴 P0): Cheklar tarixida paginationga bog‘liq summani "Yuklangan N ta chek summasi" deb aniq belgilash; `failed` cheklarni tushumga qo‘shmaslik, `pending` ni alohida ko‘rsatish va ID bo‘yicha deduplication.
  - `FIN-06` (🟠 P1): Majburiy moliyaviy maydonlar uchun strict parsing (`parseRequiredMoney`), buzilgan qiymatni jim `0` ga aylantirmaslik.
  - `FIN-07` (🟠 P1): Chek tafsiloti va mijoz uchun nusxalanadigan chekda `Mahsulotlar / Chegirma / To‘landi` satrlarini ajratish; ichki xodim izohini mijoz chekidan chiqarish.
  - `REP-01` (🟠 P1): Dashboarddan `/sales` ga `dateFrom` va `dateTo` parametrlarini to‘liq uzatish.
  - `REP-02` (🟠 P1): Yagona `BusinessClock` (`Asia/Tashkent` UTC+5) yordamchisi.
  - `REP-03` (🟠 P1): Grafikda manfiy foydani (zarar) nol balandlikka tushirmasdan zero-baseline ostida ko‘rsatish.
  - `REP-04` (🟡 P2): TOP-10 qayta saralashda serverdan kelgan kesim ekanini aniq belgilash (`[KONTRAKT]` backend `sort=revenue|profit|quantity` qo‘shilguncha).
  - `REP-05` (🟡 P2): Ombor qiymatida tannarxi kiritilmagan mahsulotlar sonini ko‘rsatish.
- **Tegiladigan asosiy fayllar:**
  - `lib/core/constants/app_strings_uz.dart`
  - `lib/core/utils/decimal_utils.dart` (va yangi `lib/core/utils/business_clock.dart`)
  - `lib/data/remote/reports_api.dart`, `lib/data/remote/finance_api.dart`, `lib/data/remote/inventory_api.dart`
  - `lib/features/reports/presentation/owner_dashboard_screen.dart`
  - `lib/features/reports/presentation/analytics_charts.dart`
  - `lib/features/sales/presentation/sale_detail_screen.dart`
  - `lib/features/sales/presentation/sales_history_screen.dart`
- **Backend kontrakt xavfsizligi:** `GET /sales/summary` va TOP-10 `sort` query `[KONTRAKT]` bandlar bo‘lib, backend yangilanmaguncha mavjud endpointlar buzilmaydi; klient UI aniq va halol yorliqlar bilan ishlaydi.
- **Qabul mezonlari:**
  - Dashboard testida `grossProfit = 3M`, `expenses = 800k`, `writeOffs = 200k`, `trueNetProfit = 2M` → asosiy KPI `2 000 000`.
  - Chegirmali qaytarish unit testida `50k + 50k - 20k = 80k` → A qaytarilganda `40k`.
  - `flutter analyze` (0/0) va `flutter test` (100% pass).

---

## [x] Phase 2 — Offline-First Sync Engine & Optimistik Qoldiq Yaxlitligi
- **Maqsad:** Tarmoq uzilishi, xato javoblar, qayta yuborish va parallel sinxronizatsiya jarayonlarida qoldiq va chek holati buzilmasligini ta’minlash.
- **Audit ID lar:**
  - `SYNC-01` (🔴 P0): `failed → retry` paytida o‘chirilgan `pending_stock_deltas` ni immutable payloaddan qayta tiklash (yoki status bilan boshqarish).
  - `SYNC-02` (🔴 P0): Qaytarish (`return`) rad etilganda/o‘chirilganda lokal `returnedQuantity` holatini buzmaslik; validationni SQLite tranzaksiyasi ichida bajarish.
  - `SYNC-03` (🔴 P0): `push` muvaffaqiyatli, `pull` muvaffaqiyatsiz bo‘lganda `serverStock` eskirmasligi uchun `awaiting_pull` holati (yoki ACK dagi `updatedProducts` bilan atomik yangilash).
  - `SYNC-04` (🟠 P1): `requestSync()`, `waitUntilIdle()`, `waitForEvent(eventId)`, `SyncResult` API si — `await` qilayotgan chaqiruvlar haqiqatda sync tugashini kutsin.
  - `SYNC-05` (🟠 P1): Eksponensial backoff + jitter (`0s, 5s, 15s, 30s, 1m, 5m`), `429 Retry-After`, `401/403/409/422/5xx` tasniflash.
  - `SYNC-06` (🟠 P1): Push javobini bazaga qo‘llashdan oldin `requestedEventIds`, `returnedEventIds`, `missingEventIds`, `duplicateResultIds`, `unexpectedEventIds` validatsiyasi.
  - `SYNC-07` (🟠 P1): Full snapshotda `products` kaliti yo‘q yoki `null` bo‘lsa invalid response deb rad etish (barcha mahsulotlarni o‘chirishdan himoya).
- **Tegiladigan asosiy fayllar:**
  - `lib/data/local/tables/sync_outbox.dart`, `lib/data/local/tables/pending_stock_deltas.dart`, `lib/data/local/app_database.dart`
  - `lib/data/local/daos/sync_dao.dart`, `lib/data/local/daos/sales_dao.dart`
  - `lib/data/remote/sync_api.dart`
  - `lib/sync/sync_engine.dart`, `lib/sync/sync_state.dart`
- **Backend kontrakt xavfsizligi:** `updatedProducts` ACK maydoni ixtiyoriy qilib qo‘llanadi (`[KONTRAKT]`), mavjud bo‘lmasa klient `awaiting_pull` orqali qoldiqni himoya qiladi.
- **Qabul mezonlari:** Drift schema/migration + `dart run build_runner build --delete-conflicting-outputs`, `SyncEngine` va `SalesDao` testlari, `flutter analyze` (0/0), `flutter test` (100% pass).

---

## [x] Phase 3 — Offline Cache, Session Isolation & Security Hardening
- **Maqsad:** Noto‘g‘ri davr keshini ko‘rsatishni to‘xtatish, akkauntlar orasida ma’lumot sizishini bartaraf etish va release xavfsizligini kuchaytirish.
- **Audit ID lar:**
  - `CACHE-01` (🔴 P0): Moliyaviy hisobotlar uchun faqat exact scope/filter/date cache; mos kelmasa eski davr ma’lumotini avtomatik ko‘rsatmaslik.
  - `CACHE-02` (🟠 P1): `DataSource` (`remote`, `localDatabase`, `cache`) va `DataSnapshot<T>` bilan offline/stale indikatorlari.
  - `CACHE-03` (🟠 P1): HTTP cache ni `SharedPreferences` dan Drift `http_cache` jadvaliga ko‘chirish (LRU + hajm limiti).
  - `CACHE-04` (🟠 P1): Har bir mutationda barcha keshlarni tozalash o‘rniga endpointga bog‘liq targeted invalidation/stale marking.
  - `AUTH-01` (🔴 P0): Sessionga bog‘liq barcha biznes providerlarni (jumladan `shoppingListControllerProvider`) auth/user scope bilan bog‘lab logoutda tozalash.
  - `AUTH-02` (🔴 P0): Majburiy logoutda sinxronlanmagan ma’lumotlarni jim o‘chirishdan himoya ("Session locked" / aniq ogohlantirish va himoyalangan oqim).
  - `AUTH-03` (🟠 P1): Offline sessiya holatlari (`onlineAuthenticated`, `offlineAuthorized`, `offlineGraceExpired`, `sessionRevoked`).
  - `SEC-01` (🔴 P0): `ServerUrlDialog` da "Ulanishni tekshirish" URLni oldindan saqlamasin; release buildda server almashganda unsynced guard va origin scope.
  - `SEC-02` (🔴 P0): `android/app/build.gradle.kts` da release signing uchun debug fallbackni olib tashlash (kalit yo‘q bo‘lsa release build fail qilsin).
  - `SEC-03` (🟠 P1): PII/token log minimallashtirish va sensitive ma’lumotlar retention eslatmasi.
  - `SEC-04` (🟠 P1): `SyncCenterScreen` da oddiy foydalanuvchiga xom JSON o‘rniga tushunarli o‘zbekcha xulosa ko‘rsatish.
  - `SEC-05` (🟠 P1): `receipt_line_sheet.dart` da `isOwner` uchun xavfsiz default (`false`).
- **Tegiladigan asosiy fayllar:**
  - `lib/core/network/offline_cache.dart`, `lib/core/network/dio_client.dart`
  - `lib/core/config/app_config.dart`
  - `lib/data/local/app_database.dart` (+ `http_cache` jadvali)
  - `lib/features/auth/presentation/auth_controller.dart`, `lib/features/auth/presentation/server_url_dialog.dart`
  - `lib/features/shopping_list/presentation/shopping_list_controller.dart`
  - `lib/features/inventory/presentation/receipt_line_sheet.dart`
  - `lib/features/sync_center/presentation/sync_center_screen.dart`
  - `android/app/build.gradle.kts`
- **Backend kontrakt xavfsizligi:** Release signing mavjud `key.properties` sertifikatini saqlagan holda tekshiriladi; mavjud tarqatilgan APK imzosi o‘zgartirilmaydi.
- **Qabul mezonlari:** `build_runner`, `flutter analyze` (0/0), `flutter test` (100% pass).

---

## [x] Phase 4 — POS, Checkout, Aralash To‘lov va Savat Barqarorligi
- **Maqsad:** Kassa savati va to‘lov jarayonini process death, aralash to‘lov xatolari va inson omili xatolaridan to‘liq himoyalash.
- **Audit ID lar:**
  - `POS-01` (🔴 P0): Har savatga doimiy `cartId` va `revision`; qoralama kaliti `'checkout:$userId:$cartId:$revision'`.
  - `POS-02` (🟠 P1): Faol va kechiktirilgan savatlarni Drift `local_carts` / `local_cart_items` jadvallarida saqlash (process death himoyasi).
  - `FIN-02` (🔴 P0): Aralash to‘lov uchun `local_sale_payments` jadvali va `SUM(payments.amount) == finalSaleAmount` invarianti (`[KONTRAKT]` backend adapter bilan).
  - `POS-03` (🟠 P1): Nasiya mijozlarini faqat `PaymentType.debt` tanlanganda yuklash.
  - `POS-04` (🟠 P1): Mijozni faqat ism bilan avtomatik tanlamaslik; unique ID, telefon oxirgi 4 raqami va alohida qidiruv/izoh maydonlari.
  - `POS-05` (🟠 P1): Narx tekshirish rejimi barcha tanlash usullari (skaner, qidiruv, quick pick) uchun yagona handlerda ishlashi.
  - `POS-06` (🟠 P1): Checkout oldidan savat mahsulotlari narxi/o‘chirilishi/qoldig‘ini lokal DBdan qayta tekshirish.
  - `POS-07` (🟠 P1): `uniqueProductCount` va `totalLineCount` ni to‘g‘ri ajratish (`4 xil mahsulot • 6 satr`).
  - `POS-08` (🟠 P1): Yagona `QuantityPolicy` (dona uchun kasr kiritishni bloklash).
  - `POS-09` (🟠 P1): `CheckoutValidator`, `PaymentValidator`, `DiscountPolicy` domain qatlamida (`subtotal > 0`, `0 <= discount < subtotal`, `finalTotal > 0` va b.).
- **Tegiladigan asosiy fayllar:**
  - `lib/data/local/app_database.dart` (`local_carts`, `local_cart_items`, `local_sale_payments`)
  - `lib/features/pos/domain/pos_models.dart`, `lib/features/pos/presentation/pos_controller.dart`
  - `lib/features/pos/presentation/pos_screen.dart`, `lib/features/pos/presentation/checkout_sheet.dart`
  - `lib/core/utils/decimal_input_formatter.dart`
- **Backend kontrakt xavfsizligi:** `payments[]` massivi backendda tasdiqlanmaguncha APIga backward-compatible formatda (`payment_type` + `note`) yuboriladi, lokalda esa to‘liq strukturali `local_sale_payments` da saqlanadi.
- **Qabul mezonlari:** `build_runner`, `flutter analyze` (0/0), `flutter test` (100% pass).

---

## [x] Phase 5 — Ombor, Kirim, AI Yuk Xati, Bozorlik va Reviziya
- **Maqsad:** Kirim tannarxi aniqligini kafolatlash, AI OCR xavflarini yo‘qotish va bozorlik sessiyasini doimiy saqlash.
- **Audit ID lar:**
  - `INV-01` (🔴 P0): `dona ↔ qadoq` rejim almashganda `pack = 1` xatosini bartaraf etish (`ReceiptCostCalculator`).
  - `INV-02` (🔴 P0): AI yuk xati qo‘lda kiritilgan qoralamani yo‘qotmasligi; yagona `ReceiptDraft` ga qo‘shish oqimi.
  - `INV-03` (🔴 P0): Kirim hujjati IDsi qoralama yaratilganda shakllanishi (xatodan keyin dublikat kirim oldini olish).
  - `INV-04` (🟠 P1): Jami summa orqali kiritilgan tannarxda asl summani (`originalLineTotal`) saqlash va yaxlitlash tafovutini yo‘qotish.
  - `INV-05` (🟠 P1): `baseQty == 0` bo‘lganda `divideAndRound` UI exceptionini bartaraf etish.
  - `INV-06` (🟠 P1): `partial` to‘lov qoidasini UI va controllerda birxillashtirish (`0 < paid < total`).
  - `INV-07` (🟠 P1): Sotuvchi kirim qilganida avtomatik `paid` qilmaslik (`pending_owner_review` yoki aniq ogohlantirish, `[KONTRAKT]`).
  - `INV-08` (🟠 P1): AI kirim va bozorlik kirimida yagona confirmation va to‘lov holati tanlovi.
  - `INV-09` (🟠 P1): Reviziyada `expected_version`, `counted_at` va `idempotency_key` (`[KONTRAKT]` bilan).
  - `AI-01` (🟠 P1): Low-confidence OCR satrlarini avtomatik `included` qilmaslik.
  - `AI-02` (🟠 P1): OCR noto‘g‘ri narx/miqdorni jim `0` ga aylantirmaslik.
  - `AI-03` (🟠 P1): Mahsulot qayta bog‘langanda eski `packageQtyOverride` va `newSellingPrice` ni tozalash.
  - `AI-04` (🟠 P1): `401` refresh retry da multipart `FormData` factory.
  - `AI-05` (🟡 P2): Rasm fayl yo‘li, `retrieveLostData()` va dublikat hujjat ogohlantirishi.
  - `SHOP-01` (🟠 P1): Bozorlik `pickedItems` ni SQLitega saqlash (process death himoyasi).
  - `SHOP-02` (🟠 P1): Filtrda ko‘rinmayotgan tanlangan mahsulotlarni kirimga aylantirishdan oldin to‘liq tasdiqlash ekranida ko‘rsatish.
  - `SHOP-03` (🟠 P1): Nusxalash variantlari (qolganlar / olinganlar / barchasi) va mos summa hisobi.
  - `SHOP-04` (🟡 P2): Tushunarli byudjet progress bari (`Byudjet / Sarflandi / Qoldi`) va ABC harflarini asosiy kartadan yashirish.
  - `CAT-01` (🟠 P1): `product_form_screen.dart` da `initialStock` sync kutish (`waitUntilIdle()`) va `ReceiptCostCalculator` qayta ishlatish.
- **Tegiladigan asosiy fayllar:**
  - `lib/features/inventory/domain/receipt_models.dart`, `lib/features/inventory/domain/invoice_review_models.dart`
  - `lib/features/inventory/presentation/receipt_line_sheet.dart`, `lib/features/inventory/presentation/standalone_stock_receipt_screen.dart`
  - `lib/features/inventory/presentation/invoice_review_screen.dart`, `lib/features/inventory/presentation/inventory_controller.dart`
  - `lib/features/inventory/presentation/stocktaking_screen.dart`
  - `lib/features/shopping_list/presentation/shopping_list_controller.dart`, `lib/features/shopping_list/presentation/shopping_list_screen.dart`
  - `lib/features/products/presentation/product_form_screen.dart`
  - `lib/data/remote/inventory_api.dart`, `lib/core/network/dio_client.dart`
- **Qabul mezonlari:** `build_runner`, `flutter analyze` (0/0), `flutter test` (100% pass).

---

## [x] Phase 6 — Kassa, Xarajatlar, Nasiya Daftari va Yetkazib Beruvchilar
- **Maqsad:** Moliyaviy operatsiyalarda idempotency, kassa yopish xavfsizligi va nasiya nazoratini mustahkamlash.
- **Audit ID lar:**
  - `CASH-01` (🔴 P0): `alreadyClosed` bo‘lsa tugmani o‘chirish, kassa yopishdan oldin pending/failed tekshiruvi, yakuniy sync, fresh preview, `closureDate` uzatish va farq bo‘lsa izoh talab qilish.
  - `CASH-02` (🟠 P1): Xarajatlar ekraniga davr (`Bugun / 7 kun / 30 kun / Davr`) va kategoriya filtrlari.
  - `CASH-03` (🟠 P1): Xarajatni oddiy o‘chirish o‘rniga sababli bekor qilish UX (va `[KONTRAKT]` soft-void eslatmasi).
  - `FIN-05` (🔴 P0): Barcha moliyaviy operatsiyalarda barqaror `idempotencyKey` (yetkazib beruvchiga to‘lov, xarajat, kassa yopish, qaytarish, reviziya) va timeoutda aniq "holatni tekshiring" xabari.
  - `DEBT-01`..`DEBT-10`: Unique ID bilan tanlash, alohida qidiruv/izoh, telefon normalizatsiyasi, debounce va stale response bekor qilish, to‘lovdan oldin yangi balans + to‘lovdan keyingi qoldiq preview, muddat/limit va offline pending eslatmalari.
  - `CAT-02` (🟠 P1): `supplier_debts_and_expiry_screen.dart` — o‘zbekcha terminologiya, idempotent to‘lov va muddati o‘tgan partiyani write-off qilish havolasi.
  - `CAT-03` (🟡 P2): `users_management_screen.dart` — sozlamalar oqimiga moslash va token bekor qilish kontraktini hujjatlashtirish.
- **Tegiladigan asosiy fayllar:**
  - `lib/features/finance/presentation/cash_and_expenses_screen.dart`
  - `lib/features/finance/presentation/debt_ledger_screen.dart`
  - `lib/features/inventory/presentation/supplier_debts_and_expiry_screen.dart`
  - `lib/features/auth/presentation/users_management_screen.dart`
  - `lib/data/remote/finance_api.dart`, `lib/features/sales/presentation/sales_controller.dart`
- **Qabul mezonlari:** `flutter analyze` (0/0), `flutter test` (100% pass).

---

## [x] Phase 7 — Memory, Performance, Scanner va Android Native Update
- **Maqsad:** Xotira sarfini nazorat qilish, katta katalog/tarixda tezkor ishlashni ta’minlash, skaner ergonomikasini oshirish va update savdoni uzmasligini kafolatlash.
- **Audit ID lar:**
  - `MEM-01` (🟠 P1): `saleDetailProvider`, `saleItemsProvider` → `autoDispose.family`.
  - `MEM-02` (🟠 P1): Invoice rasmlarini fayl path + `cacheWidth/cacheHeight` + stream upload orqali ishlash.
  - `MEM-03` (🟠 P1): `sync_outbox` sonlarini SQL `SELECT status, COUNT(*) ... GROUP BY status` bilan kuzatish.
  - `MEM-04` (🟠 P1): `SyncCenterScreen` da `Column` o‘rniga `ListView.builder` / `SliverList.builder`.
  - `MEM-05` (🟡 P2): `MainActivity.kt` SHA-256 `Thread` → lifecycle-aware executor/cancellation.
  - `PERF-01` (🟠 P1): POS `CartSummary` ni savat o‘zgarganda bir marta hisoblash (`O(n²)` yo‘qotish).
  - `PERF-02` (🟠 P1): Qidiruvda debounce (150–250 ms), barcode exact lookup, o‘zbek apostrof normalizatsiyasi (`o‘/o'/oʻ/o\``).
  - `PERF-03` (🟠 P1): Katalog filter/sort/count larni memoized providerga o‘tkazish.
  - `PERF-04` (🟠 P1): Takrorlangan `watchActiveProducts()` streamlarini yagona `activeProductsProvider` da birlashtirish.
  - `PERF-05` (🟠 P1): Dashboard va cheklar tarixidagi katta eager `Column` larni lazy `SliverList`/`ListView.builder` ga o‘tkazish.
  - `PERF-06` (🟠 P1): `MainActivity.kt` `DownloadManager` pollingni IO dispatcherga ko‘chirish.
  - `SCAN-01`..`SCAN-04`: Cooldown + frame visibility lock, mahsulot topilgandan keyin feedback, yagona camera lifecycle coordinator, QR validatsiya.
  - `UPD-01` (🟠 P1): Faol savat/checkout/skaner paytida update modalini ochmaslik; non-blocking banner va session dismissalni hurmat qilish.
  - `UPD-02` (🟠 P1): `UpdateState` dagi hardcoded `1.2.7` defaultni olib tashlash.
  - `UPD-03` (🟠 P1): `MainActivity.kt` da `STATUS_PAUSED` sabablari va lifecycle xavfsizligi.
  - `UPD-04` (🟡 P2): `PackageReplacedReceiver.kt` BAL cheklovi uchun xavfsiz strategiya.
- **Tegiladigan asosiy fayllar:**
  - `lib/features/sales/presentation/sales_controller.dart`
  - `lib/data/local/daos/sync_dao.dart`, `lib/data/local/daos/product_dao.dart`, `lib/data/local/catalog_providers.dart`
  - `lib/features/sync_center/presentation/sync_center_screen.dart`
  - `lib/features/pos/presentation/pos_controller.dart`, `lib/features/pos/presentation/pos_screen.dart`
  - `lib/features/products/presentation/product_catalog_screen.dart`
  - `lib/features/scanner/domain/barcode_debouncer.dart`, `lib/features/scanner/domain/barcode_payload.dart`, `lib/features/scanner/presentation/android_camera_scanner.dart`
  - `lib/features/update/presentation/update_controller.dart`, `lib/features/update/presentation/update_dialog.dart`, `lib/app.dart`
  - `android/app/src/main/kotlin/uz/smartinventory/smart_inventory_app/MainActivity.kt`
  - `android/app/src/main/kotlin/uz/smartinventory/smart_inventory_app/PackageReplacedReceiver.kt`
- **Qabul mezonlari:** `flutter analyze` (0/0), `flutter test` (100% pass).

---

## [x] Phase 8 — Global UI/UX, Accessibility, Lokalizatsiya va Arxitektura Refaktoringi
- **Maqsad:** Kichik Android ekranlar, o‘qilish, kontrast, touch targetlar, yagona o‘zbekcha terminologiya va qayta ishlatiluvchi biznes servislarini tartibga solish.
- **Audit ID lar:**
  - `UX-01` (🟠 P1): Kichik shriftlarni (`10–11.5`) kamida `12–14 sp` darajaga keltirish va typography iyerarxiyasi.
  - `UX-02` (🟠 P1): Interaktiv touch targetlarni kamida `48×48 dp` ga yetkazish.
  - `UX-03` (🟠 P1): WCAG AA rang kontrasti (`action = 0xFF047857`, `danger = 0xFFB91C1C`, `warningInk = 0xFF92400E`).
  - `UX-04` (🟠 P1): Takrorlanuvchi double headerlarni bartaraf etish.
  - `UX-05` (🟠 P1): Logout tugmasini AppBar o‘ng burchagidan profil/sozlamalar menyusiga ko‘chirish.
  - `UX-06` (🟡 P2): Terminologiyani birxillashtirish (`Yetkazib beruvchi`, `Yaroqlilik muddati`, `Hisobdan chiqarish`, `Qaytarish`, `Bozorlik` va b.).
  - `L10N-01` (🟠 P1): `MaterialApp.router` ga `localizationsDelegates` va `supportedLocales` qo‘shish.
  - Umumiy servislar: `PackageCalculator`, `StockFormatter`, `BusinessDateFormatter`, `FailureMapper` va katta ekranlardan (`pos_screen`, `checkout_sheet`, `owner_dashboard_screen`) ajratilgan vidjetlar.
- **Tegiladigan asosiy fayllar:**
  - `lib/core/theme/app_tokens.dart`, `lib/core/theme/app_theme.dart`
  - `lib/core/constants/app_strings_uz.dart`, `lib/core/widgets/app_ui_components.dart`
  - `lib/app.dart`, `lib/features/shell/presentation/role_shell_screen.dart`
  - `lib/features/pos/presentation/pos_screen.dart`, `lib/features/pos/presentation/checkout_sheet.dart`
  - `lib/features/reports/presentation/owner_dashboard_screen.dart`
- **Qabul mezonlari:** `flutter analyze` (0/0), `flutter test` (100% pass).

---

## [x] Phase 9 — Yakuniy Regression Testlar, Audit Tasdiqlash va Release Tayyorlik
- **Maqsad:** Barcha P0/P1/P2 audit bandlari yopilganini tasdiqlash va production release checklistini to‘ldirish.
- **Bajariladigan ishlar:**
  - To‘liq `dart run build_runner build --delete-conflicting-outputs` (exit 0, 39s, 235 output).
  - Android Kotlin kompilyatsiyasi tekshiruvi (`.\gradlew.bat :app:compileDebugKotlin`): ushbu shell muhitida `JAVA_HOME` / `java` yo‘qligi sababli ishga tushmadi — release APK yig‘ishdan oldin `JAVA_HOME` o‘rnatilgan muhitda tekshirilishi kerak.
  - Statik invariant tekshiruvi: 6 ta domen kalkulyatorida `double` = 0, UI da `Spisaniya|Postavshik|Vozvrat` = 0, `android/app/build.gradle.kts` da debug signing fallback yo‘q (`android/key.properties` lokalda mavjud).
  - To‘liq `flutter analyze` (`No issues found!`, 0 xato, 0 ogohlantirish).
  - To‘liq `flutter test` (`193/193 All tests passed!`).
  - Har bir Audit ID bo‘yicha quyida yakuniy 100/100 status matritsasi to‘ldirildi.

---

## Yakuniy Audit ID Status Matritsasi (100/100)

- **Tuzatildi (klientda to‘liq yopilgan):** 84 ta
- **Tuzatildi (klient) + `[KONTRAKT]` (ixtiyoriy backend API yangilanishi):** 11 ta (`FIN-02`, `FIN-04`, `FIN-05`, `REP-04`, `SYNC-03`, `INV-07`, `INV-09`, `CASH-03`, `DEBT-08`, `DEBT-09`, `CAT-03`)
- **Tuzatildi (kod) + `[PROFILE]` (real Android qurilmada o‘lchov/QA tavsiya etiladi):** 5 ta (`MEM-02`, `PERF-05`, `SCAN-03`, `UPD-03`, `UPD-04`)

| Bo‘lim | Audit ID | Phase | Yakuniy Status |
| :--- | :--- | :---: | :--- |
| Moliyaviy | `FIN-01` | 1 | Tuzatildi |
| Moliyaviy | `FIN-02` | 4 | Tuzatildi (klient) + `[KONTRAKT]` |
| Moliyaviy | `FIN-03` | 1 | Tuzatildi |
| Moliyaviy | `FIN-04` | 1 | Tuzatildi (klient) + `[KONTRAKT]` |
| Moliyaviy | `FIN-05` | 6 | Tuzatildi (klient) + `[KONTRAKT]` |
| Moliyaviy | `FIN-06` | 1 | Tuzatildi |
| Moliyaviy | `FIN-07` | 1 | Tuzatildi |
| Hisobotlar | `REP-01` | 1 | Tuzatildi |
| Hisobotlar | `REP-02` | 1 | Tuzatildi |
| Hisobotlar | `REP-03` | 1 | Tuzatildi |
| Hisobotlar | `REP-04` | 1 | Tuzatildi (klient) + `[KONTRAKT]` |
| Hisobotlar | `REP-05` | 1 | Tuzatildi |
| Sinxronizatsiya | `SYNC-01` | 2 | Tuzatildi |
| Sinxronizatsiya | `SYNC-02` | 2 | Tuzatildi |
| Sinxronizatsiya | `SYNC-03` | 2 | Tuzatildi (klient) + `[KONTRAKT]` |
| Sinxronizatsiya | `SYNC-04` | 2 | Tuzatildi |
| Sinxronizatsiya | `SYNC-05` | 2 | Tuzatildi |
| Sinxronizatsiya | `SYNC-06` | 2 | Tuzatildi |
| Sinxronizatsiya | `SYNC-07` | 2 | Tuzatildi |
| Kesh | `CACHE-01` | 3 | Tuzatildi |
| Kesh | `CACHE-02` | 3 | Tuzatildi |
| Kesh | `CACHE-03` | 3 | Tuzatildi |
| Kesh | `CACHE-04` | 3 | Tuzatildi |
| Avtorizatsiya | `AUTH-01` | 3 | Tuzatildi |
| Avtorizatsiya | `AUTH-02` | 3 | Tuzatildi |
| Avtorizatsiya | `AUTH-03` | 3 | Tuzatildi |
| Xavfsizlik | `SEC-01` | 3 | Tuzatildi |
| Xavfsizlik | `SEC-02` | 3 | Tuzatildi |
| Xavfsizlik | `SEC-03` | 3 | Tuzatildi |
| Xavfsizlik | `SEC-04` | 3 | Tuzatildi |
| Xavfsizlik | `SEC-05` | 3 | Tuzatildi |
| POS / Kassa | `POS-01` | 4 | Tuzatildi |
| POS / Kassa | `POS-02` | 4 | Tuzatildi |
| POS / Kassa | `POS-03` | 4 | Tuzatildi |
| POS / Kassa | `POS-04` | 4 | Tuzatildi |
| POS / Kassa | `POS-05` | 4 | Tuzatildi |
| POS / Kassa | `POS-06` | 4 | Tuzatildi |
| POS / Kassa | `POS-07` | 4 | Tuzatildi |
| POS / Kassa | `POS-08` | 4 | Tuzatildi |
| POS / Kassa | `POS-09` | 4 | Tuzatildi |
| Ombor / Kirim | `INV-01` | 5 | Tuzatildi |
| Ombor / Kirim | `INV-02` | 5 | Tuzatildi |
| Ombor / Kirim | `INV-03` | 5 | Tuzatildi |
| Ombor / Kirim | `INV-04` | 5 | Tuzatildi |
| Ombor / Kirim | `INV-05` | 5 | Tuzatildi |
| Ombor / Kirim | `INV-06` | 5 | Tuzatildi |
| Ombor / Kirim | `INV-07` | 5 | Tuzatildi (klient) + `[KONTRAKT]` |
| Ombor / Kirim | `INV-08` | 5 | Tuzatildi |
| Ombor / Kirim | `INV-09` | 5 | Tuzatildi (klient) + `[KONTRAKT]` |
| AI Yuk xati | `AI-01` | 5 | Tuzatildi |
| AI Yuk xati | `AI-02` | 5 | Tuzatildi |
| AI Yuk xati | `AI-03` | 5 | Tuzatildi |
| AI Yuk xati | `AI-04` | 5 | Tuzatildi |
| AI Yuk xati | `AI-05` | 5 | Tuzatildi |
| Bozorlik | `SHOP-01` | 5 | Tuzatildi |
| Bozorlik | `SHOP-02` | 5 | Tuzatildi |
| Bozorlik | `SHOP-03` | 5 | Tuzatildi |
| Bozorlik | `SHOP-04` | 5 | Tuzatildi |
| Kassa / Xarajat | `CASH-01` | 6 | Tuzatildi |
| Kassa / Xarajat | `CASH-02` | 6 | Tuzatildi |
| Kassa / Xarajat | `CASH-03` | 6 | Tuzatildi (klient) + `[KONTRAKT]` |
| Nasiya daftari | `DEBT-01` | 6 | Tuzatildi |
| Nasiya daftari | `DEBT-02` | 6 | Tuzatildi |
| Nasiya daftari | `DEBT-03` | 6 | Tuzatildi |
| Nasiya daftari | `DEBT-04` | 6 | Tuzatildi |
| Nasiya daftari | `DEBT-05` | 6 | Tuzatildi |
| Nasiya daftari | `DEBT-06` | 6 | Tuzatildi |
| Nasiya daftari | `DEBT-07` | 6 | Tuzatildi |
| Nasiya daftari | `DEBT-08` | 6 | Tuzatildi (klient) + `[KONTRAKT]` |
| Nasiya daftari | `DEBT-09` | 6 | Tuzatildi (klient) + `[KONTRAKT]` |
| Nasiya daftari | `DEBT-10` | 6 | Tuzatildi |
| Katalog / Xodim | `CAT-01` | 5 | Tuzatildi |
| Katalog / Xodim | `CAT-02` | 6 | Tuzatildi |
| Katalog / Xodim | `CAT-03` | 6 | Tuzatildi (klient) + `[KONTRAKT]` |
| Xotira | `MEM-01` | 7 | Tuzatildi |
| Xotira | `MEM-02` | 7 | Tuzatildi (kod) + `[PROFILE]` |
| Xotira | `MEM-03` | 7 | Tuzatildi |
| Xotira | `MEM-04` | 7 | Tuzatildi |
| Xotira | `MEM-05` | 7 | Tuzatildi |
| Unumdorlik | `PERF-01` | 7 | Tuzatildi |
| Unumdorlik | `PERF-02` | 7 | Tuzatildi |
| Unumdorlik | `PERF-03` | 7 | Tuzatildi |
| Unumdorlik | `PERF-04` | 7 | Tuzatildi |
| Unumdorlik | `PERF-05` | 7 | Tuzatildi (kod) + `[PROFILE]` |
| Unumdorlik | `PERF-06` | 7 | Tuzatildi |
| Skaner | `SCAN-01` | 7 | Tuzatildi |
| Skaner | `SCAN-02` | 7 | Tuzatildi |
| Skaner | `SCAN-03` | 7 | Tuzatildi (kod) + `[PROFILE]` |
| Skaner | `SCAN-04` | 7 | Tuzatildi |
| Update / Native | `UPD-01` | 7 | Tuzatildi |
| Update / Native | `UPD-02` | 7 | Tuzatildi |
| Update / Native | `UPD-03` | 7 | Tuzatildi (kod) + `[PROFILE]` |
| Update / Native | `UPD-04` | 7 | Tuzatildi (kod) + `[PROFILE]` |
| UI / UX | `UX-01` | 8 | Tuzatildi |
| UI / UX | `UX-02` | 8 | Tuzatildi |
| UI / UX | `UX-03` | 8 | Tuzatildi |
| UI / UX | `UX-04` | 8 | Tuzatildi |
| UI / UX | `UX-05` | 8 | Tuzatildi |
| UI / UX | `UX-06` | 8 | Tuzatildi |
| Lokalizatsiya | `L10N-01` | 8 | Tuzatildi |

---

## [x] Phase 9.5 — Yakuniy Tozalash, Servislarni Ulash va Kotlin Tekshiruvi
- **Bajarilgan tuzatishlar:**
  - Umumiy servislar real `lib/` ekranlariga ulandi:
    - [failure_mapper.dart](file:///C:/Users/orvex/code/securestore/flutter/lib/core/network/failure_mapper.dart) (`2` lib import: `financial_error_helper.dart`, `owner_dashboard_screen.dart`).
    - [business_date_formatter.dart](file:///C:/Users/orvex/code/securestore/flutter/lib/core/utils/business_date_formatter.dart) (`3` lib import: `sync_center_screen.dart`, `sales_history_screen.dart`, `owner_dashboard_screen.dart`).
    - [stock_formatter.dart](file:///C:/Users/orvex/code/securestore/flutter/lib/core/utils/stock_formatter.dart) yaratildi va `stock_lookup_screen.dart` ga ulandi.
    - [package_calculator.dart](file:///C:/Users/orvex/code/securestore/flutter/lib/core/utils/package_calculator.dart) (`4` lib import).
  - `AUTH-03`: [sync_status_banner.dart](file:///C:/Users/orvex/code/securestore/flutter/lib/features/shell/presentation/sync_status_banner.dart) da `SessionTrustState.offlineGraceExpired` uchun aniq ogohlantiruvchi banner qo‘shildi va test bilan qoplandi.
  - `PERF-04`: [owner_dashboard_screen.dart](file:///C:/Users/orvex/code/securestore/flutter/lib/features/reports/presentation/owner_dashboard_screen.dart) `activeProductsProvider` ga o‘tkazildi (`watchActiveProducts()` endi faqat `catalog_providers.dart` da).
  - Dashboard modulyarizatsiya: [dashboard_financial_cards.dart](file:///C:/Users/orvex/code/securestore/flutter/lib/features/reports/presentation/widgets/dashboard_financial_cards.dart) (`DashboardExecutiveCard`, `DashboardQuickActionTile`) ajratildi.
  - `UX-02`: `pos_screen.dart`, `shopping_list_screen.dart`, `role_shell_screen.dart` dagi qolgan `32–46dp` tugmalar `48×48dp` ga yetkazildi (`money_field.dart` `48×44` qoldirildi — matn maydoni balandligini saqlash uchun).
  - `UX-06`: `Srok` / `srok` atamalari `lib/` bo‘ylab `Muddat` / `Yaroqlilik muddati` ga birxillashtirildi (`Spisaniya|Postavshik|Vozvrat|Srok|srok` = **`0` matches**).
  - Overflow fix: [sales_history_screen.dart](file:///C:/Users/orvex/code/securestore/flutter/lib/features/sales/presentation/sales_history_screen.dart) `_SalesDayHeaderRow` ga `Expanded` + `ellipsis` qo‘shildi.
  - Test izolyatsiyasi: [finance_and_retail_upgrades_test.dart](file:///C:/Users/orvex/code/securestore/flutter/test/features/finance/finance_and_retail_upgrades_test.dart) `AppRouter RBAC` testi `in-memory AppDatabase`, `SharedPreferences`, offline `ConnectivityWatcher` bilan to‘liq izolyatsiya qilindi.
  - **Real Android Kotlin kompilyatsiyasi:** Android Studio JBR (`C:\Program Files\Android\Android Studio\jbr`) bilan `.\gradlew.bat :app:compileDebugKotlin` → **`BUILD SUCCESSFUL in 1m 28s`**.

---

## Yakuniy Tekshiruv va Release Tavsiyasi

- **Test o‘sishi:** `125/125` (Phase 0 baseline) → **`195/195`** (`+70` yangi audit regression testlari).
- **Statik tahlil:** `flutter analyze` → **`No issues found!`** (`0` xato, `0` ogohlantirish).
- **Drift sxemasi:** `schemaVersion = 6`, `build_runner` toza va qayta tiklanuvchi (exit 0).
- **Kotlin kompilyatsiyasi:** `.\gradlew.bat :app:compileDebugKotlin` → **`BUILD SUCCESSFUL in 1m 28s`**.
- **Backend moslik:** Mavjud FastAPI endpointlari bilan 100% backward-compatible. Yuqoridagi 11 ta `[KONTRAKT]` band kelajakda backend API kengaytirilganda bosqichma-bosqich ulanadi.
- **Release oldidan majburiy amallar:**
  1. `JAVA_HOME="C:\Program Files\Android\Android Studio\jbr"` bilan `flutter build apk --release --split-per-abi --dart-define=API_BASE_URL=...` buyrug‘ini ishga tushiring (`android/key.properties` lokalda mavjudligi tasdiqlangan).
  2. Real Android telefonda [docs/ANDROID_RELEASE.md](file:///C:/Users/orvex/code/securestore/flutter/docs/ANDROID_RELEASE.md) dagi 7 ta majburiy dalaviy (field) QA ssenariyini tekshiring (offline sotuv, auto-sync, dublikat himoya, skaner debounce, fonar, RBAC, unsynced logout guard).
