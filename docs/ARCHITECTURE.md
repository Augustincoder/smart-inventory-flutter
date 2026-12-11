# Smart Inventory Android (Flutter) — Arxitektura va Offline-First Spetsifikatsiya

Ushbu hujjat Android ilovasining lokal ma’lumotlar bazasi, sinxronizatsiya dvigateli, ekranlar oqimi va backend bilan o‘zaro ishlash shartnomasini qat’iy belgilaydi.

---

## 1. Umumiy arxitektura va qatlamlar

Ilova **Offline-First Single Source of Truth (SSOT)** tamoyilida ishlaydi: barcha ekranlar ma’lumotni to‘g‘ridan-to‘g‘ri API dan emas, **Drift (SQLite) reactive stream** laridan (`watch()`) o‘qiydi. Tarmoq faqat `SyncEngine` va onlayn-maxsus egasi hisobotlari (`reports`, `users`) uchun ishlatiladi.

```text
+-----------------------------------------------------------------------+
|                       UI LAYER (Flutter Widgets)                      |
|  POS & Scanner  |  Bozorlik & Kirim  |  Catalog & Audit  |  Reports   |
+-----------------------------------+-----------------------------------+
                                    |  Riverpod Controllers (Notifier)
                                    v
+-----------------------------------------------------------------------+
|                     DOMAIN & SYNC ORCHESTRATION                       |
|  - DumbScaleCalculator (Decimal)      - SyncEngine (Mutex Push->Pull) |
|  - Optimistic Stock Projection        - Connectivity + Lifecycle Hook |
+------------------+---------------------------------+------------------+
                   |                                 |
      Reactive SQL | (SSOT)                          | HTTPS + JWT (Dio)
                   v                                 v
+------------------------------------+  +-------------------------------+
|       LOCAL STORAGE (Android)      |  |    REMOTE BACKEND (FastAPI)   |
|  - Drift (SQLite): Catalog, Outbox |  |  - /api/v1/sync/push & /pull  |
|  - SecureStorage: Access & Refresh |  |  - /api/v1/reports/*          |
+------------------------------------+  +-------------------------------+
```

---

## 2. Lokal Ma’lumotlar Bazasi Sxemasi (Drift / SQLite)

Barcha `Decimal` qiymatlar SQLite da **`TEXT`** ustunida (`DecimalConverter` orqali) saqlanadi. Barcha vaqt ustunlari **UTC ISO-8601** (`DateTime`) formatida yoziladi.

### 2.1. `local_categories`
| Ustun | Drift Tipi | Izoh |
| :--- | :--- | :--- |
| `id` | `TextColumn` (PK) | Server UUID |
| `name` | `TextColumn` | Toifa nomi |
| `sortOrder` | `IntColumn` | Tartib |
| `updatedAt` | `DateTimeColumn` | UTC |
| `deletedAt` | `DateTimeColumn` (nullable) | Soft-delete filtri uchun |

### 2.2. `local_products`
| Ustun | Drift Tipi | Izoh |
| :--- | :--- | :--- |
| `id` | `TextColumn` (PK) | Server UUID |
| `categoryId` | `TextColumn` (nullable) | FK `local_categories.id` |
| `barcode` | `TextColumn` (nullable, indexed) | Shtrix-kod |
| `shortCode` | `TextColumn` (nullable, indexed) | PLU qisqa kod (`1`, `101`) |
| `name` | `TextColumn` | Mahsulot nomi |
| `unitType` | `TextColumn` | `pcs`, `kg`, `l` |
| `packageName` | `TextColumn` (nullable) | `blok`, `quti`, `qop` |
| `packageQty` | `TextColumn` (`Decimal`) | 1 qadoqdagi asosiy birlik soni |
| `costPrice` | `TextColumn` (`Decimal`, nullable) | `cashier` uchun doim `null`! |
| `sellingPrice` | `TextColumn` (`Decimal`) | Sotuv narxi (UZS) |
| `minStock` | `TextColumn` (`Decimal`) | Bozorlik chegarasi |
| `serverStock` | `TextColumn` (`Decimal`) | **FAQAT `/sync/pull` orqali yangilanadi!** |
| `isQuickPick` | `BoolColumn` | Tezkor tugma belgisi |
| `version` | `IntColumn` | Server versiyasi |
| `updatedAt` | `DateTimeColumn` | UTC |
| `deletedAt` | `DateTimeColumn` (nullable) | Soft-delete |

### 2.3. `sync_outbox` (Offline Hodisalar Navbati)
| Ustun | Drift Tipi | Izoh |
| :--- | :--- | :--- |
| `eventId` | `TextColumn` (PK) | Client yaratgan `UUIDv4` (idempotency key) |
| `eventType` | `TextColumn` | `sale`, `return`, `write_off`, `receipt` |
| `payloadJson` | `TextColumn` | Backend `/sync/push` kontraktiga 100% mos JSON |
| `occurredAt` | `DateTimeColumn` | Real operatsiya vaqti (UTC) |
| `status` | `TextColumn` | `pending`, `syncing`, `failed` |
| `retryCount` | `IntColumn` | Urinishlar soni |
| `lastErrorCode` | `TextColumn` (nullable) | Masalan: `FORBIDDEN`, `VALIDATION_ERROR` |
| `lastErrorMessage` | `TextColumn` (nullable) | Foydalanuvchi uchun tushunarli izoh |
| `createdAt` | `DateTimeColumn` | FIFO tartiblash uchun |

### 2.4. `pending_stock_deltas` (Optimistik Qoldiq Loyihasi)
Offline operatsiyalar paytida qoldiqni aniq ko‘rsatish va `/sync/pull` bilan poyga (race condition) bo‘lmasligi uchun alohida jadval:

| Ustun | Drift Tipi | Izoh |
| :--- | :--- | :--- |
| `id` | `IntColumn` (PK, autoIncrement) | |
| `eventId` | `TextColumn` (indexed) | Tegishli `sync_outbox.eventId` |
| `productId` | `TextColumn` (indexed) | `local_products.id` |
| `delta` | `TextColumn` (`Decimal`) | Sotuv/spisaniya `-`, kirim/qaytarish `+` |

**Ko‘rsatiladigan qoldiq formulasi (UI uchun):**
$$S_{\text{display}}(p) = S_{\text{server}}(p) + \sum_{d \in \text{pending\_deltas}(p)} d$$

- Offline sotuv qilindi (`-2.000`): `sync_outbox` + `pending_stock_deltas` ga atomik yoziladi → UI da qoldiq darhol `-2` ga kamayadi.
- Internet yondi, `push` muvaffaqiyatli (`applied` yoki `duplicate`): `sync_outbox` va `pending_stock_deltas` dan shu `eventId` o‘chiriladi, darhol `pull` ishlab yangi `serverStock` ni oladi.
- Agar `push` tarmoq xatosi bilan uzilib qolsa: `pending_stock_deltas` saqlanib turadi, UI qoldig‘i buzilmaydi.

### 2.5. `local_sales` va `local_sale_items`
Sotuvchi bugungi cheklarni offline paytda ham ko‘ra olishi va qaytarish (vozvrat) qila olishi uchun lokal sotuv tarixi (oxirgi 30 kun saqlanadi).
- `local_sales`: `id` (= `eventId`), `totalAmount`, `paymentType`, `note`, `soldAt`, `syncStatus` (`pending`/`synced`/`failed`), `warningsJson`.
- `local_sale_items`: `id`, `saleId`, `productId`, `productNameSnapshot`, `unitTypeSnapshot`, `quantity`, `returnedQuantity`, `unitPrice`, `lineTotal`.

### 2.6. `sync_metadata`
Kalit-qiymat jadvali (`key` PK, `value`):
- `last_pull_at`: oxirgi muvaffaqiyatli `/sync/pull` dan kelgan `server_time` (UTC ISO-8601).
- `last_sync_success_at`: UI da "Oxirgi sinxronizatsiya: 2 daqiqa oldin" ko‘rsatish uchun.
- `current_user_id`, `current_user_role`: session mosligini tekshirish uchun.

---

## 3. Sync Engine Holat Mashinasi (Push-Before-Pull)

```text
[Trigger: App Start / Resume / Online / Timer 60s / Manual Tap / Post-Sale]
                                    |
                                    v
                       Is _isSyncing == true? ---Yes---> [Skip / Coalesce]
                                    | No
                                    v
                      Check Network & Valid Auth
                                    |
                     +--------------+--------------+
                     | Offline / Unauth            | Online
                     v                             v
             [State: Offline]        1. PUSH PHASE (loop while pending > 0)
                                        - Fetch up to 100 'pending' events (FIFO)
                                        - POST /api/v1/sync/push
                                        - Inside single Drift transaction:
                                          * 'applied' / 'duplicate':
                                              delete from sync_outbox
                                              delete from pending_stock_deltas
                                              mark local_sales.syncStatus = 'synced'
                                          * 'error':
                                              set status = 'failed', save error_code/msg
                                              delete from pending_stock_deltas
                                              (so UI reflects real server state)
                                    |
                                    v
                                     2. PULL PHASE
                                        - GET /api/v1/sync/pull?since={last_pull_at}
                                        - Inside single Drift transaction:
                                          * Upsert local_categories & local_products
                                          * Save last_pull_at = response.server_time
                                          * Save last_sync_success_at = now()
                                    |
                                    v
                              [State: Idle]
```

### Tarmoq xatolari vs Biznes xatolari
- **Tarmoq xatosi (`DioException` timeout / no internet / `5xx`):** Event holati `pending` bo‘lib qoladi (`retryCount += 1`), keyingi ulanishda avtomatik qayta uriniladi.
- **`401 Unauthorized`:** `Dio` queued interceptor bitta marta `/api/v1/auth/refresh` ni chaqiradi; barcha parallel so‘rovlar navbatda kutadi va yangi `access_token` bilan qayta yuboriladi. Agar `refresh_token` ham eskirgan bo‘lsa, foydalanuvchiga "Qayta kirish kerak" banneri chiqadi (lekin **lokal `sync_outbox` ASLO o‘chirilmaydi!**).
- **Biznes/Validatsiya xatosi (`status: "error"`):** Event `failed` ga o‘tadi, cheksiz qayta yuborish (infinite retry loop) to‘xtaydi va `SyncCenterScreen` da egasiga ko‘rinadi.

---

## 4. Android UX / UI Oqimlari va Ergonomika

Ilova real oziq-ovqat do‘konida bir qo‘lda va shoshilinch sharoitda ishlatiladi. Barcha matnlar **O‘zbek tilida (lotin)**, barcha tugmalar kamida `48dp` balandlikda, pul summalari esa bo‘sh joyli formatda (`14 500 so‘m`) ko‘rsatiladi.

### 4.1. Rolga mos navigatsiya (`GoRouter` + BottomNavigationBar)

**Sotuvchi (`cashier`) — 3 ta tab:**
1. **Sotuv (POS):** Skaner + Tezkor tugmalar (PLU) + Savat + Qaytim kalkulyatori.
2. **Tarix:** Bugungi sotuvlar (cheklar), Qaytarish (Vozvrat), Spisaniya.
3. **Sinxron:** Offline holat, kutilayotgan cheklar soni, tezkor sinxronizatsiya va profil.

**Do‘kon egasi (`owner`) — 5 ta tab:**
1. **Asosiy (Dashboard):** Bugungi tushum, sof foyda, manfiy qoldiq ogohlantirishlari, tezkor amallar (Kirim / Reviziya / Xodimlar).
2. **Bozorlik:** Smart Shopping List → bozorda belgilab chiqish → **1 ta tugma bilan Kirimga (Receipt) aylantirish**.
3. **Sotuv (POS):** To‘liq kassa/skaner funksiyasi (egasi o‘zi ham sotishi mumkin).
4. **Ombor (Katalog):** Shtrix-kod skaner bilan mahsulot qidirish/qo‘shish/tahrirlash, qoldiq va tannarx nazorati, Reviziya.
5. **Sinxron & Sozlamalar:** Sync Center, xodimlar (`cashier` qo‘shish/bloklash), server ulanish holati.

### 4.2. Android Kamera Skaneri Ergonomikasi (`mobile_scanner`)
- **Uzluksiz rejim (POS ekrani):**
  - Ekranning yuqori 35% qismida kompakt kamera oynasi (yig‘ib qo‘yish/ochish tugmasi bilan — batareyani tejash uchun!).
  - Shtrix-kod o‘qilganda: `1500 ms` per-barcode debounce + `HapticFeedback.mediumImpact()` + yashil ramka chaqnashi + qisqa "pip" tovushi.
  - Agar tovar `unit_type == 'pcs'` bo‘lsa → darhol savatga `+1` qo‘shiladi.
  - Agar tovar `unit_type == 'kg'` bo‘lsa → darhol **Oddiy Tarozi BottomSheet** ochiladi.
  - Agar shtrix-kod bazada topilmasa → `cashier` ga *"Tovar topilmadi"* xabari, `owner` ga esa *"Yangi tovar qo‘shish"* tezkor tugmasi chiqadi (shtrix-kod avtomatik to‘ldirilgan holda!).
- **Bir martalik rejim (Kirim / Katalog / Reviziya):** Kod o‘qilishi bilan skaner avtomatik yopiladi va tanlangan mahsulotni qaytaradi.

### 4.3. Oddiy Tarozi BottomSheet (`kg` mahsulotlar uchun)
Sotuvchi tarozidan qarab eng qulay usulni tanlaydi:
- Yuqorida 2 ta katta segment tugma: **`Summa (so‘m)`** (default — tezroq!) | **`Og‘irlik (kg)`**.
- **Summa rejimi:** Sotuvchi `6500` teradi → pastda jonli ko‘rinadi: `≈ 0.448 kg × 14 500 so‘m`. Tezkor tugmalar: `5 000`, `10 000`, `20 000`.
- **Og‘irlik rejimi:** Sotuvchi `0.5` teradi → pastda jonli ko‘rinadi: `7 250 so‘m`. Tezkor tugmalar: `0.25 kg`, `0.5 kg`, `1 kg`.
- Backendga yuborish: Summa rejimida `{"product_id": ..., "line_total": "6500.00", "unit_price": "14500.00"}`, Og‘irlik rejimida `{"product_id": ..., "quantity": "0.500", "unit_price": "14500.00"}`.

### 4.4. "Bozorlik → Tezkor Kirim" Yopiq Sikli (Do‘kon egasi uchun asosiy qiymat)
1. Egasi bozorga ketishdan oldin **Bozorlik** tabini ochadi (`GET /api/v1/reports/shopping-list` onlayn olinadi va lokal keshlanadi — bozorda internet yomon bo‘lsa ham ro‘yxat ochiq turadi!).
2. Ro‘yxatda har bir tugayotgan tovar: nomi, joriy qoldiq, tavsiya etilgan miqdor (masalan, `2 blok (12 dona)`), taxminiy summa va pastda umumiy **Taxminiy byudjet** ko‘rinadi.
3. Egasi bozorda mahsulotni olgach, uning ustiga bosadi:
   - `Blok/Quti` yoki `Dona/Kg` rejimini tanlaydi.
   - Nechta olganini (`input_qty`) va qanchadan olganini (`unit/package cost`) kiritib **"Olindi"** tugmasini bosadi.
4. Bozorlik tugagach, **"Omborga kirim qilish (N ta tovar)"** tugmasini bosadi → barcha belgilangan tovarlar bitta `receipt` hodisasi sifatida `sync_outbox` ga tushadi (offline ham ishlaydi!), internet topilishi bilan serverga yuborilib WAC tannarxi va qoldiqlar avtomatik yangilanadi.

---

## 5. Kelajakdagi Windows Desktop uchun tayyorlik (Multi-Platform Hook)

`features/scanner/` ichida skaner interfeysi ajratiladi:
- Hozir Androidda `AndroidCameraScannerWidget` (`mobile_scanner`) ishlaydi.
- Keyingi bosqichda Windows Desktop qo‘shilganda, xuddi shu POS ekrani global `HardwareKeyboard` HID listener (`Windows2dScannerListener`) ni ulaydi — `Drift`, `SyncEngine`, `Riverpod` controllerlar va `Decimal` logika **100% o‘zgarmasdan** ishlaydi.