# Smart Inventory Android (Flutter) — Gemini CLI Bosqichma-Bosqich Roadmap

Ushbu roadmap Android ilovasini **Gemini CLI** yordamida noldan tayyor release `.apk` gacha 7 bosqichda qurish uchun tuzilgan.

## Agent bilan ishlash oltin qoidasi (Har bosqichda)
1. Joriy bosqich promptini Gemini CLI ga bering.
2. Agent kod yozib, `dart run build_runner build` (kerak bo‘lsa), `flutter analyze` va `flutter test` ni ishga tushirishini kuting.
3. Har bosqichdan keyin emulyator yoki real Android telefonda 1 daqiqa tekshiring va `git commit` qiling.

---

## 0-bosqich: Flutter loyihasini yaratish (Bajarilgan)

```bash
flutter create --org uz.smartinventory --project-name smart_inventory_app --platforms android .
# Hujjatlar joylashuvi:
# GEMINI.md -> ildizga
# ARCHITECTURE.md, ROADMAP.md, ANDROID_RELEASE.md -> docs/ papkasiga
git init -b main
git add .
git commit -m "chore: initialize flutter android project and updated engineering specs"
```

---

## 1-bosqich: Core, Decimal Utils, Drift DB, Dio Client va Auth/RBAC

### Maqsad
Loyiha poydevori: aniq `Decimal` utilitalari, Drift SQLite bazasi (barcha 7 ta jadval + optimistik qoldiq loyihasi), token yangilovchi `Dio` klienti va `owner`/`cashier` login tizimi.

### Gemini CLI Prompt (Nusxalab bering)
```text
GEMINI.md va docs/ARCHITECTURE.md ni to'liq o'qib chiq va 1-bosqichni amalga oshir:
1. pubspec.yaml ga kerakli paketlarni qo'sh: flutter_riverpod, drift, drift_flutter, sqlite3, path_provider, path, dio, go_router, mobile_scanner, flutter_secure_storage, shared_preferences, connectivity_plus, decimal, uuid, intl, hamda dev_dependencies: drift_dev, build_runner, mocktail.
2. core/config/app_config.dart: --dart-define=API_BASE_URL (default Northflank yoki localhost) va SharedPreferences orqali runtime da server URL ni saqlash/o'zgartirish imkoniyati.
3. core/utils/decimal_utils.dart: Decimal uchun ROUND_HALF_UP (scale 2 va scale 3), toApiMoneyString(), toApiQtyString(), formatUzs() ("14 500 so'm") funksiyalarini yoz.
4. core/utils/device_id.dart: birinchi ishga tushganda "android-{uuid}" yaratib SharedPreferences da saqlovchi helper.
5. data/local/ da Drift bazasini (app_database.dart, DecimalConverter, barcha 7 ta jadval: local_categories, local_products, sync_outbox, pending_stock_deltas, local_sales, local_sale_items, sync_metadata) hamda ProductDao (effective_stock = serverStock + SUM(pending_deltas) hisoblaydigan reactive watch query bilan!) va SyncDao ni yoz. build_runner ni ishga tushir.
6. core/security/token_storage.dart (flutter_secure_storage) va core/network/dio_client.dart (QueuedInterceptor bilan 401 da avtomatik /api/v1/auth/refresh) ni yarat.
7. features/auth/ (Login ekrani O'zbek tilida, server URL sozlash dialogi, AuthController, GoRouter role guard) ni yoz.
   DIQQAT: Logout paytida sync_outbox bo'sh bo'lmasa ogohlantirib to'xtatsin; tasdiqlangan logoutda esa secure storage va barcha Drift jadvallari tozalansin.
8. Unit testlar yoz (test/core/decimal_utils_test.dart, test/data/product_dao_test.dart in-memory Drift DB bilan optimistik qoldiqni tekshirish). flutter analyze va flutter test ni ishga tushir.
```

### Tekshiruv
- [ ] `flutter analyze` → 0 xato, 0 ogohlantirish.
- [ ] `flutter test` 100% yashil.
- [ ] Real Northflank URL orqali `owner` va `cashier` login qila oladi.
- [ ] `git commit -m "feat(phase-1): core, drift db, dio jwt refresh, auth and rbac"`

---

## 2-bosqich: Offline-First Sync Engine (Push-Before-Pull) va Sync Center

### Maqsad
Ilovaning yuragi: tarmoq o‘zgarishini tinglovchi, mutex bilan himoyalangan, dublikatsiz va xatolarni yutib yubormaydigan `SyncEngine` hamda `SyncCenter` ekrani.

### Gemini CLI Prompt (Nusxalab bering)
```text
GEMINI.md va docs/ARCHITECTURE.md (3-bo'lim) asosida 2-bosqichni bajar:
1. data/remote/sync_api.dart:
   - pull(DateTime? since) -> GET /api/v1/sync/pull
   - push(String deviceId, List<SyncEventDto> events) -> POST /api/v1/sync/push
2. sync/sync_engine.dart va sync/sync_state.dart (Riverpod Notifier):
   - Single-flight mutex (_isSyncing) — bir vaqtda 2 ta sync hech qachon ishlamasin.
   - Har doim avval PUSH (maks 100 ta pending event, FIFO), keyin PULL (since: last_pull_at).
   - PUSH javobini yagona Drift tranzaksiyasida qayta ishla:
     * applied / duplicate -> sync_outbox va pending_stock_deltas dan o'chir, local_sales statusini 'synced' qil.
     * error -> sync_outbox da status='failed', error_code/message saqla, pending_stock_deltas dan o'chir.
   - Tarmoq uzilib qolsa (DioException) event 'pending' qolsin va retryCount += 1.
   - Connectivity listener (connectivity_plus), WidgetsBindingObserver (AppLifecycleState.resumed) va 60 soniyalik foreground timer bilan avtomatik syncNow() ulansin.
3. features/shell/: Rolga mos BottomNavigationBar (cashier: 3 tab, owner: 5 tab) va yuqorida doimiy ixcham Offline / Pending Sync Banner ("Offline rejim • 3 ta chek kutilmoqda" yoki "Sinxronlandi").
4. features/sync_center/: Kutilayotgan va xatolik bergan (failed) hodisalar ro'yxati, "Hozir sinxronlash" tugmasi, failed event tafsilotini ko'rish, qayta urinish ("pending" ga qaytarish) yoki faqat owner o'chirishi.
5. test/sync/sync_engine_test.dart: Mocktail + in-memory Drift DB bilan quyidagilarni test qil:
   - Push-before-Pull ketma-ketligi.
   - applied, duplicate va error javoblarida outbox va pending_stock_deltas to'g'ri tozalanishi.
   - Parallel 2 ta syncNow() chaqirilganda mutex faqat 1 tasini bajarishi.
   - Tarmoq xatosida outbox va pending_deltas saqlanib qolishi.
   flutter analyze va flutter test ni ishga tushir.
```

### Tekshiruv
- [ ] Login qilgach `pull` avtomatik ishlab, serverdagi barcha kategoriya va mahsulotlarni lokal Drift DB ga yuklaydi.
- [ ] `flutter test` da barcha SyncEngine testlari 100% o‘tadi.
- [ ] `git commit -m "feat(phase-2): offline-first sync engine, shell banner, sync center"`

---

## 3-bosqich: Android Kamera Skaner, Oddiy Tarozi va Tezkor POS (Sotuv)

### Maqsad
Sotuvchi va do‘kon egasi uchun yashin tezligida, 100% offline ishlaydigan kassa/sotuv ekrani.

### Gemini CLI Prompt (Nusxalab bering)
```text
GEMINI.md va docs/ARCHITECTURE.md (4.2 va 4.3-bo'limlar) asosida 3-bosqichni bajar:
1. core/utils/dumb_scale_calc.dart:
   - fromLineTotal(lineTotal, unitPrice) -> quantity (scale 3, ROUND_HALF_UP), < 0.001 bo'lsa validatsiya xatosi.
   - fromQuantity(quantity, unitPrice) -> lineTotal (scale 2, ROUND_HALF_UP).
2. features/scanner/presentation/android_camera_scanner.dart:
   - mobile_scanner bilan qayta ishlatiladigan skaner komponenti (continuous mode va single-scan mode).
   - Continuous rejimda bir xil shtrix-kod uchun 1500ms debounce, HapticFeedback.mediumImpact(), fonar (torch) tugmasi va kamera yig'ish/ochish tugmasi.
3. features/pos/:
   - PosController (Riverpod): savat holati, shtrix-kod/PLU/nom bo'yicha Drift dan oniy qidiruv, Quick-Picks (is_quick_pick=true) gorizontal/grid paneli.
   - DumbScaleSheet (BottomSheet): "Summa (so'm)" (default) va "Og'irlik (kg)" segmentlari, tezkor tugmalar (5000/10000/20000 yoki 0.25/0.5/1 kg), jonli Decimal hisob-kitob.
   - CheckoutSheet: Jami summa, to'lov turi (Naqd / Karta / Nasiya / Aralash), Nasiya bo'lsa mijoz ismi (note) maydoni, Naqd to'lovda "Mijoz bergan pul" -> avtomatik **Qaytim** hisoblash.
   - "Sotuvni yakunlash": bitta Drift tranzaksiyasida sync_outbox ('sale'), pending_stock_deltas (har bir tovar uchun manfiy delta) va local_sales/local_sale_items ga yozadi, savatni tozalaydi va fonda syncNow() chaqiradi (tarmoqni kutmaydi!).
   - Manfiy qoldiqqa tushsa sotuvni TO'XTATMA, faqat yumshoq sariq ogohlantirish ko'rsat.
4. test/core/dumb_scale_calc_test.dart (masalan 6500 / 14500 = 0.448 kg, 0 narxda xato) va test/features/pos/pos_checkout_test.dart (offline sotuv -> outbox + pending_deltas + local_sales atomik yozilishi).
   flutter analyze va flutter test ni ishga tushir.
```

### Tekshiruv
- [ ] Telefonni **Airplane Mode** ga qo‘yib, kamera bilan shtrix-kod va tarozili mahsulotni sotib ko‘ring — sotuv 1 soniyada yakunlanishi va qoldiq darhol kamayishi kerak.
- [ ] Internetni yoqqanda chek avtomatik Northflank serveriga tushishi kerak.
- [ ] `git commit -m "feat(phase-3): camera scanner, dumb scale sheet, offline-first pos"`

---

## 4-bosqich: Sotuvlar Tarixi, Qaytarish (Vozvrat) va Spisaniya

### Maqsad
Kundalik real do‘kon operatsiyalarini (mijoz tovar qaytardi, mahsulot sindi/muddati o‘tdi) offline-first tarzda boshqarish.

### Gemini CLI Prompt (Nusxalab bering)
```text
docs/ARCHITECTURE.md va GEMINI.md asosida 4-bosqichni bajar:
1. features/sales/:
   - SalesHistoryScreen: local_sales jadvalidan kunlar bo'yicha sotuvlar ro'yxati, har bir chekning sinxron holati (Sinxronlandi / Kutilmoqda / Xato) va to'lov turi nishoni.
   - SaleDetailScreen: chek tarkibi va "Qaytarish (Vozvrat)" tugmasi.
   - ReturnFlow: foydalanuvchi qaysi mahsulotdan qancha qaytarilishini tanlaydi (returned_quantity + new_return <= quantity qat'iy nazorati). Tasdiqlanganda bitta Drift tranzaksiyasida sync_outbox ('return', payload backend POST /sync/push kontraktiga mos), pending_stock_deltas (musbat delta) va local_sale_items.returnedQuantity yangilanadi.
   - WriteOffScreen (Spisaniya): skaner yoki qidiruv bilan mahsulot tanlash, miqdor (pcs/kg) va majburiy sabab (masalan: "Muddati o'tgan", "Singan", "Uyga olindi" tezkor chiplari + erkin matn). Tasdiqlanganda sync_outbox ('write_off') + pending_stock_deltas (manfiy delta).
2. Unit testlar yoz (ortiqcha miqdorda vozvratni bloklash, write-off da sabab bo'sh bo'lsa bloklash, pending_deltas musbat/manfiy qiymatlari).
   flutter analyze va flutter test ni ishga tushir.
```

### Tekshiruv
- [ ] Offline vozvrat va spisaniya yaratilgach, qoldiq darhol to‘g‘ri yo‘nalishda (`+` / `-`) o‘zgaradi va internet yonganda serverga dublikatsiz sinxronlanadi.
- [ ] `git commit -m "feat(phase-4): sales history, partial returns, offline write-offs"`

---

## 5-bosqich: Bozorlik Ro‘yxati → Tezkor Kirim (Qadoq/Dona) va Reviziya (Owner)

### Maqsad
Loyihaning eng muhim biznes qiymati: do‘kon egasining bozorga chiqib, ro‘yxat bo‘yicha tovar olib, bitta tugma bilan omborga kirim qilishi va reviziya o‘tkazishi.

### Gemini CLI Prompt (Nusxalab bering)
```text
docs/ARCHITECTURE.md (4.4-bo'lim) va GEMINI.md asosida 5-bosqichni bajar (faqat owner uchun):
1. data/remote/reports_api.dart va inventory_api.dart:
   - getShoppingList(coverageDays, lookbackDays) -> GET /api/v1/reports/shopping-list
   - createAdjustment(productId, actualQty, note, idempotencyKey) -> POST /api/v1/inventory/adjustments
2. features/shopping_list/:
   - ShoppingListScreen: serverdan bozorlik ro'yxatini yuklaydi va oxirgi ro'yxatni lokal keshlaydi (bozorda internet kuchsiz bo'lganda ham ishlashi uchun!).
   - Har bir qatorda: nomi, joriy qoldiq, tavsiya etilgan miqdor (qadoq va dona), taxminiy narx, "Olindi" checkbox/tugmasi.
   - Tovar ustiga bosilganda modal ochilib: input_mode ('package' yoki 'unit', agar package_qty > 1 bo'lsa), input_qty va kelish narxini kiritish imkoniyati.
   - Ekran pastida: Jami taxminiy byudjet va "Omborga kirim qilish (N ta tovar)" tugmasi — bosilganda barcha belgilangan tovarlarni bitta `receipt` event sifatida sync_outbox + pending_stock_deltas (musbat delta, package bo'lsa package_qty ga ko'paytirib!) ga yozadi va syncNow() chaqiradi.
3. features/inventory/:
   - StandaloneStockReceiptScreen: bozorliksiz ham skaner bilan to'g'ridan-to'g'ri nakladnoy (kirim) qilish (supplier_note, unit/package toggle, jami summa).
   - StocktakingScreen (Reviziya): skaner yoki qidiruv bilan mahsulot tanlab, tizimdagi qoldiq yoniga haqiqiy sanalgan miqdorni (actual_qty) kiritish, farqni (+/-) aniq ko'rsatib serverga yuborish (onlayn operatsiya + muvaffaqiyatdan keyin pull).
4. Testlar yoz (bozorlik -> receipt payload konversiyasi, package_qty ko'paytirish aniqligi, cashier ga route bloklanishi).
   flutter analyze va flutter test ni ishga tushir.
```

### Tekshiruv
- [ ] Bozorlik ro‘yxatidan 2 ta tovarni (`1 blok` va `5 kg`) belgilab "Omborga kirim qilish" bosilganda serverda `stock_receipts` yaratiladi va `cost_price` (WAC) yangilanib `pull` orqali telefonga qaytadi.
- [ ] `git commit -m "feat(phase-5): smart shopping list to receipt loop and stocktaking"`

---

## 6-bosqich: Owner Katalog (CRUD), Hisobotlar va Xodimlarni Boshqarish

### Maqsad
Do‘kon egasi kompyutersiz ham telefondan yangi mahsulot qo‘shishi, narx o‘zgartirishi, kunlik sof foydani ko‘rishi va sotuvchilarni boshqarishi.

### Gemini CLI Prompt (Nusxalab bering)
```text
docs/ARCHITECTURE.md va GEMINI.md asosida 6-bosqichni bajar (faqat owner uchun):
1. data/remote/catalog_api.dart va auth_api.dart (users endpointlari):
   - Categories CRUD, Products CRUD (POST/PATCH/DELETE).
   - Users list/create/toggle-active (GET/POST/PATCH /api/v1/users).
   - Reports summary (GET /api/v1/reports/summary?date_from=...&date_to=...).
2. features/products/:
   - ProductCatalogScreen: qidiruv, kategoriya filtri, "Faqat kam qolganlar" va "Manfiy qoldiq" chiplari, skaner bilan darhol topish.
   - ProductFormScreen: kamera bilan shtrix-kod o'qib to'ldirish, short_code (PLU), kategoriya, unit_type (pcs/kg/l), package_name/package_qty, cost_price, selling_price, min_stock, is_quick_pick. Saqlangach avtomatik sync pull chaqirilsin. Soft-delete tasdiqlash dialogi.
3. features/reports/:
   - OwnerDashboardScreen: davr tanlash (Bugun / Kecha / 7 kun / 30 kun / Ixtiyoriy), 4 ta asosiy karta (Jami tushum, Jami tannarx, Sof foyda, Cheklar soni), to'lov turlari taqsimoti (Naqd/Karta/Nasiya), TOP-10 eng ko'p sotilgan mahsulotlar va "Manfiy qoldiqli tovarlar" (1-bosishda Reviziyaga o'tish!).
4. features/auth/presentation/users_management_screen.dart: sotuvchilar ro'yxati, yangi sotuvchi (cashier) yaratish va faol/bloklangan holatini o'zgartirish.
5. Widget va unit testlar yoz (owner vs cashier RBAC UI testlari: cashier da cost_price va owner tablari umuman render bo'lmasligini tekshir).
   flutter analyze va flutter test ni ishga tushir.
```

### Tekshiruv
- [ ] Yangi tovar kamera bilan shtrix-kod o‘qib qo‘shilgach, POS ekranida darhol skanerlanadi.
- [ ] `cashier` akkauntida `cost_price`, `Sof foyda`, `Bozorlik` va `Xodimlar` ekranlari mutlaqo ko‘rinmaydi.
- [ ] `git commit -m "feat(phase-6): owner catalog crud, profit dashboard, users management"`

---

## 7-bosqich: Android Polish, Xavfsizlik, Real Qurilma Audit va Release APK

### Maqsad
Do‘konda kundalik foydalanishga tayyor, barqaror, tezkor va imzolangan Android APK chiqarish.

### Gemini CLI Prompt (Nusxalab bering)
```text
docs/ANDROID_RELEASE.md va GEMINI.md talablariga muvofiq 7-bosqichni bajar:
1. android/app/src/main/AndroidManifest.xml: faqat zarur ruxsatlarni (CAMERA, INTERNET, ACCESS_NETWORK_STATE, VIBRATE) tekshir, android:usesCleartextTraffic="false" (faqat HTTPS) qilib xavfsizla, ilova nomini "Smart Ombor" qilib sozla.
2. android/app/build.gradle.kts: minSdk = 24, compileSdk = 36, targetSdk = 36, release build uchun signing config (key.properties mavjud bo'lsa o'qiydigan) va ProGuard/R8 (proguard-rules.pro) sozlamalarini qo'sh.
3. UX Polish:
   - Barcha ro'yxatlarda chiroyli bo'sh holat (empty state) va xatolik holati (Qayta urinish tugmasi bilan).
   - Barcha pul va og'irlik inputlarida raqamli klaviatura va to'g'ri input formatterlar.
   - AppLifecycleState va kamera resurslarini to'g'ri dispose qilish (xotira sizib chiqishini oldini olish).
4. README.md yoz: lokal ishga tushirish, Northflank URL bilan ulanish (--dart-define=API_BASE_URL=...), testlarni yuritish va release APK yig'ish buyruqlari.
5. To'liq tekshiruv: flutter analyze, flutter test va flutter build apk --debug (yoki --release --split-per-abi) muvaffaqiyatli o'tishini tasdiqla.
```

### Tekshiruv
- [ ] `flutter analyze` → 0 muammo.
- [ ] `flutter test` → 100% yashil.
- [ ] `flutter build apk --release --split-per-abi` → `app-arm64-v8a-release.apk` tayyor (< 30 MB).
- [ ] `git commit -m "feat(phase-7): android hardening, proguard, release build ready"`