---
title: "Chat with Multiple Frontier AI Models"
url: "https://arena.ai/c/01a2997c-dca3-7a69-bb9d-8410891f973b"
date: "2026-12-21"
site: "arena.ai"
---

## SMART OMBOR — Android ilovasining kompleks texnik auditi

**Senior Flutter Engineer · Software Architect · Android Engineer · UI/UX Product Designer · QA Engineer nuqtayi nazaridan**

| Ma’lumot | Qiymat |
| --- | --- |
| Loyiha | Smart Ombor / Smart Inventory |
| Versiya | 1.2.8+2026121801 |
| Platforma | Android |
| Texnologiya | Flutter / Dart / Kotlin |
| State management | Riverpod |
| Lokal baza | Drift / SQLite |
| Networking | Dio |
| Arxitektura modeli | Offline-first, Push-before-Pull |
| Taqdim etilgan fayllar | 97 ta |
| Production kod hajmi | 32 678 qator |
| Hujjat hajmi | 76 sahifa |
| Asosiy foydalanuvchilar | Do‘kon egasi va sotuvchi |
| Audit turi | Static code review, business logic, UX, reliability va production readiness |

* * *

## 1\. Executive summary — umumiy xulosa

Loyihani shunchaki Flutter dasturi sifatida emas, balki **real pul, real mahsulot va real qarzdorlik bilan ishlaydigan savdo tizimi** sifatida baholadim.

Loyihada oddiy boshlang‘ich dasturlarda kam uchraydigan bir qancha yaxshi muhandislik qarorlari mavjud:

-   Offline-first arxitektura.
-   SQLite tranzaksiyalari.
-   Sync Outbox pattern.
-   Optimistic stock hisoblash.
-   Pul qiymatlari uchun `Decimal`.
-   JWT refresh mexanizmi.
-   Role-based navigation.
-   Qoralamalarni saqlash.
-   Sotuv savatini vaqtincha kutishga qo‘yish.
-   AI orqali yuk xatini o‘qish.
-   Qadoq va dona konvertatsiyasi.
-   Nasiya daftari.
-   Kassa yopish.
-   Aqlli bozorlik ro‘yxati.
-   Mahsulot yaroqlilik muddati.
-   Android native yangilanish mexanizmi.

Bular loyiha yaxshi yo‘nalishda rivojlanganini ko‘rsatadi.

Lekin muhim muammo mavjud:

> **Ilovada funksiyalar soni va murakkabligi oshgan, ammo ushbu funksiyalar o‘rtasidagi ma’lumotlar yaxlitligi, moliyaviy aniqlik va foydalanuvchi xatolaridan himoyalanish bir xil darajada rivojlanmagan.**

Ayniqsa, quyidagi holatlar jiddiy:

-   Yalpi foyda sof foyda sifatida ko‘rsatilmoqda.
-   Aralash to‘lovning naqd va karta qismlari strukturali saqlanmayapti.
-   Qaytarish hisob-kitobida chegirmalar to‘liq inobatga olinmayapti.
-   Cheklar tarixidagi jami summa barcha cheklar summasi bo‘lmasligi mumkin.
-   Oflayn hisobot boshqa davrning ma’lumotlarini ko‘rsatishi mumkin.
-   Xato qaytarilgan operatsiyalarda lokal holat noto‘g‘ri qolishi mumkin.
-   Bir xil summadagi ikki savatning to‘lov qoralamalari aralashishi mumkin.
-   Ayrim Riverpod providerlari xotirada keragidan ortiq saqlanadi.
-   Kichik Android ekranlar uchun ayrim interfeyslar haddan tashqari zich.
-   Server va akkaunt almashish jarayonida ma’lumotlarni ajratish yetarlicha qat’iy emas.
-   Ilova yangilanishi savdo jarayoniga aralashishi mumkin.

### Yakuniy qat’iy baho

## **5.25 / 10 — Production readiness**

| Yo‘nalish | Baho |
| --- | --- |
| Mahsulot g‘oyasi | **9.0/10** |
| Kichik do‘kon ehtiyojlarini qamrab olish | **8.0/10** |
| Funksional imkoniyatlar | **8.0/10** |
| Hozirgi texnik ishonchlilik | **5.0/10** |
| UI/UX umumiy | **6.0/10** |
| Moliyaviy ishonchlilik | **4.0/10** |
| Production tayyorlik | **5.25/10** |
| Takomillashtirilgandan keyingi potensial | **9.0–9.5/10** |

**Mening qarorim:** loyihani qaytadan yozish kerak emas. Mavjud poydevorni saqlab, moliyaviy mantiqni, sinxronizatsiyani, ma’lumotlar yaxlitligini va UX oqimlarini bosqichma-bosqich mustahkamlash kerak.

Hozirgi holatida uni nazorat qilinadigan pilot do‘konda sinash mumkin, ammo barcha moliyaviy hisob-kitoblarning yagona ishonchli manbasi sifatida ishlatishga hali tavsiya bermayman.

### Audit chegaralari

Taqdim etilgan production kod asosida statik tahlil qilindi. Backend kodi, testlar, `pubspec.lock`, generatsiya qilingan Drift fayllari, ishlaydigan APK va haqiqiy ilova interfeysi skrinshotlari mavjud emas.

Shu sababli:

-   Koddan bevosita aniqlanadigan muammolar alohida ko‘rsatilgan.
-   Backendga bog‘liq muammolar xavf sifatida belgilangan.
-   Memory leak, FPS, RAM va batareya sarfi bo‘yicha real qurilma o‘lchovi talab qilinadigan joylar ajratilgan.
-   UI/UX bahosi widget daraxti, o‘lchamlar, navigatsiya va foydalanuvchi oqimlari asosida berilgan.
-   Tashqi internet orqali jonli bozor tadqiqoti o‘tkazilmadi; tavsiyalar amaliy mobil POS dizayn tamoyillari va quyida keltirilgan muhandislik standartlariga tayangan.

Bu hisobotni `SMART_OMBOR_AUDIT.md` nomi bilan saqlab, AI coding agentga asosiy texnik topshiriq sifatida berish mumkin.

* * *

## 2\. Baholash metodologiyasi

Oddiy subyektiv “yaxshi” yoki “yomon” baholari emas, quyidagi mezonlardan foydalandim.

| Ball | Talqin |
| --- | --- |
| 10 | Yetuk, o‘lchangan, testlangan, jiddiy kamchiliksiz |
| 9 | Production uchun yuqori darajada tayyor |
| 8 | Yaxshi, ayrim kichik va o‘rta kamchiliklar mavjud |
| 7 | Ishlatish mumkin, mustahkamlash talab qilinadi |
| 6 | Asosiy vazifalar ishlaydi, muhim edge caselar ochiq |
| 5 | Ishlaydigan MVP, real foydalanishda sezilarli xavflar bor |
| 4 | Muhim biznes yoki xavfsizlik xatolari mavjud |
| 3 | Ma’lumot yoki pul bilan bog‘liq kritik xavflar mavjud |
| 2 | Asosiy oqimlar ishonchsiz |
| 1 | Amalda ishlatish tavsiya etilmaydi |
| 0 | Funksiya mavjud emas yoki baholash mezoniga javob bermaydi |

## 2.1. Og‘irlik asosidagi umumiy baho

UI/UX Android ilovasi uchun asosiy ustuvorlik bo‘lgani sababli unga eng katta og‘irlik ajratildi.

| Yo‘nalish | Og‘irlik | Baho | Natijaga hissasi |
| --- | --- | --- | --- |
| UI/UX va foydalanish qulayligi | 30% | 6.0 | 1.80 |
| Moliyaviy va biznes mantiq | 20% | 4.0 | 0.80 |
| Offline va sinxronizatsiya | 15% | 5.0 | 0.75 |
| Security | 10% | 4.0 | 0.40 |
| Performance | 10% | 5.0 | 0.50 |
| Memory management | 5% | 6.0 | 0.30 |
| Arxitektura | 5% | 6.0 | 0.30 |
| Funksional qamrov | 5% | 8.0 | 0.40 |
| **Jami** | **100%** |  | **5.25/10** |

Bu baho real benchmark emas, statik auditga asoslangan muhandislik bahosidir. Mavjud, lekin taqdim etilmagan testlarga nol ball qo‘yilmadi.

* * *

## 3\. Muammolarni ustuvorlik bo‘yicha ajratish

| Daraja | Ma’nosi | Amal |
| --- | --- | --- |
| 🔴 P0 | Pul yo‘qotish, ma’lumot yo‘qolishi, noto‘g‘ri moliyaviy hisobot yoki kritik xavfsizlik xavfi | Release oldidan tuzatish |
| 🟠 P1 | Muhim funksiya xatosi, noto‘g‘ri operatsiya, jiddiy UX yoki performance muammosi | Birinchi navbatdagi sprintlar |
| 🟡 P2 | Samaradorlik, foydalanish qulayligi va maintainability muammosi | Rejalashtirilgan yaxshilash |
| 🔵 P3 | Kosmetik o‘zgarish, qo‘shimcha imkoniyat | Keyingi versiyalar |

Dalil turlari:

-   **\[KOD\]** — taqdim etilgan koddan aniqlanadi.
-   **\[KONTRAKT\]** — backend yoki biznes qoidalari bilan tekshirish kerak.
-   **\[PROFILE\]** — haqiqiy Android qurilmada o‘lchash talab etiladi.
-   **\[UX\]** — foydalanish oqimidagi ekspert bahosi.

* * *

## 4\. Eng kritik muammolar — birinchi navbatda tuzatilishi kerak

| ID | Muammo | Daraja | Asosiy fayl |
| --- | --- | --- | --- |
| FIN-01 | Yalpi foyda sof foyda sifatida ko‘rsatilmoqda | 🔴 P0 | `owner_dashboard_screen.dart` |
| FIN-02 | Aralash to‘lov strukturali saqlanmaydi | 🔴 P0 | `checkout_sheet.dart` |
| FIN-03 | Qaytarishda chegirma noto‘g‘ri hisoblanishi mumkin | 🔴 P0 | `sale_detail_screen.dart` |
| FIN-04 | Cheklar tarixidagi jami summa to‘liq emas | 🔴 P0 | `sales_history_screen.dart` |
| FIN-05 | Moliyaviy operatsiyalar takrorlanishi xavfi | 🔴 P0 | `finance_api.dart` |
| SYNC-01 | Xato operatsiyani qayta yuborishda stock delta tiklanmaydi | 🔴 P0 | `sync_dao.dart` |
| SYNC-02 | Xato qaytarish lokal chek holatini buzadi | 🔴 P0 | `sales_dao.dart` |
| SYNC-03 | Server tasdig‘idan keyin qoldiq eskicha qolishi mumkin | 🔴 P0 | `sync_engine.dart` |
| CACHE-01 | Boshqa davrning hisoboti ko‘rsatilishi mumkin | 🔴 P0 | `offline_cache.dart` |
| POS-01 | Bir xil summadagi savatlar qoralamasi aralashadi | 🔴 P0 | `checkout_sheet.dart` |
| INV-01 | Dona va qadoq almashganda tannarx buzilishi mumkin | 🔴 P0 | `receipt_line_sheet.dart` |
| INV-02 | AI kirim mavjud qo‘lda kiritilgan satrlarni yo‘qotishi mumkin | 🔴 P0 | `standalone_stock_receipt_screen.dart` |
| INV-03 | Kirimning takroriy saqlanish xavfi | 🔴 P0 | `inventory_controller.dart` |
| AUTH-01 | Akkauntlar orasida bozorlik holati saqlanib qolishi mumkin | 🔴 P0 | `shopping_list_controller.dart` |
| AUTH-02 | Majburiy logout sinxronlanmagan ma’lumotni o‘chiradi | 🔴 P0 | `auth_controller.dart` |
| SEC-01 | Production server konfiguratsiyasi yetarlicha ajratilmagan | 🔴 P0 | `app_config.dart` |
| SEC-02 | Release signing konfiguratsiyasida debug fallback | 🔴 P0 | `build.gradle.kts` |
| CASH-01 | Kassa yopish eski yoki tugallanmagan ma’lumot bilan bajarilishi mumkin | 🔴 P0 | `cash_and_expenses_screen.dart` |

Quyida bu muammolar chuqurroq tahlil qilinadi.

* * *

## 5\. Moliyaviy va biznes mantiq auditi

## Baho: 4.0/10

Bu loyihadagi eng muhim yo‘nalishlardan biri.

Chunki do‘kon egasi ilovaga birinchi navbatda dizayni uchun emas, **pul va mahsulot hisob-kitoblari to‘g‘ri bo‘lishi uchun** ishonadi.

* * *

## 🔴 FIN-01. Yalpi foyda sof foyda sifatida ko‘rsatilmoqda

**Dalil:** \[KOD\]

**Fayllar:**

-   `app_strings_uz.dart:188`
-   `owner_dashboard_screen.dart:1012–1044`
-   `owner_dashboard_screen.dart:1082–1099`
-   `reports_api.dart:541–584`

Mavjud kod:

dart

```
static const String grossProfitLabel = 'Sof foyda';
```

Dashboardda esa:

dart

```
DecimalUtils.formatUzs(report.grossProfit)
```

Bu yerda `grossProfit` — yalpi foyda. U sof foyda emas.

Bundan tashqari, haqiqiy `trueNetProfit` mavjud, ammo kichikroq matnda va ayrim shartlar bajarilgandagina ko‘rsatilmoqda.

### Real vaziyat

| Ko‘rsatkich | Summa |
| --- | --- |
| Sotuv | 10 000 000 so‘m |
| Sotilgan mahsulot tannarxi | 7 000 000 so‘m |
| Yalpi foyda | 3 000 000 so‘m |
| Ijara va boshqa xarajatlar | 800 000 so‘m |
| Hisobdan chiqarilgan mahsulot | 200 000 so‘m |
| Sof foyda | 2 000 000 so‘m |

Ilovaning hozirgi asosiy kartasi:

> Sof foyda: 3 000 000 so‘m

Aslida:

> Sof foyda: 2 000 000 so‘m

Do‘kon egasi 1 million so‘mga noto‘g‘ri moliyaviy qaror qabul qilishi mumkin.

### To‘g‘ri yechim

-   Asosiy ko‘rsatkich sifatida `trueNetProfit`.
-   `grossProfit` uchun “Yalpi foyda”.
-   `grossMarginPct` uchun “Yalpi marja”.
-   Xarajatlar alohida.
-   Hisobdan chiqarish alohida.
-   Qaytarishlar alohida.
-   Sof foyda o‘zgarishi faqat oldingi davr sof foydasi bilan taqqoslanishi kerak.

Muhim: `trueNetProfit` serverdan kelmasa uni avtomatik ravishda `grossProfit` bilan almashtirish mumkin emas.

Hozirgi DTO aynan shunday fallback qilish imkoniga ega. Bu noto‘g‘ri natijani yashirishi mumkin.

### Qabul mezoni

text

```
gross_profit = 3 000 000
total_expenses = 800 000
write_offs_cost = 200 000
true_net_profit = 2 000 000

Dashboard primary KPI = 2 000 000
Gross profit secondary KPI = 3 000 000
```

* * *

## 🔴 FIN-02. Aralash to‘lov noto‘g‘ri modellashtirilgan

**Dalil:** \[KOD\] + \[KONTRAKT\]

**Fayllar:**

-   `checkout_sheet.dart:290–308`
-   `pos_controller.dart:392–402`
-   `local_sales.dart`
-   `finance_api.dart`

Hozir karta va naqd summa matnga birlashtirilmoqda:

dart

```
final splitNote =
    'Karta: ${DecimalUtils.formatUzs(cardAmt)}, '
    'Naqd: ${DecimalUtils.formatUzs(cashAmt)}';
```

Serverga esa:

dart

```
{
  'payment_type': 'mixed',
  'note': finalNote,
}
```

ko‘rinishidagi ma’lumot boradi.

### Muammo

Naqd va karta miqdorlari alohida moliyaviy maydon sifatida saqlanmayapti.

Masalan:

-   Umumiy savdo: 150 000 so‘m.
-   Naqd: 50 000 so‘m.
-   Karta: 100 000 so‘m.

Kassa yopilganda tizim aynan 50 000 so‘m naqd pul tushganini bilishi kerak.

Buni oddiy izohdan aniqlash ishonchli moliyaviy model emas.

Backendda qo‘shimcha parsing mavjud yoki yo‘qligi noma’lum. Mobil klientning o‘zi strukturali ma’lumot yubormayapti.

### Tavsiya etilgan model

JSON

```
{
  "payment_type": "mixed",
  "total_amount": "150000.00",
  "payments": [
    {
      "method": "cash",
      "amount": "50000.00"
    },
    {
      "method": "card",
      "amount": "100000.00"
    }
  ]
}
```

Lokal bazaga ham alohida jadval kerak:

text

```
local_sale_payments
────────────────────
id
sale_id
method
amount
created_at
```

### Majburiy invariant

text

```
SUM(payments.amount) == finalSaleAmount
```

Bu qoida:

-   Flutter UI;
-   domain;
-   SQLite transaction;
-   backend;

darajalarida tekshirilishi zarur.

Backend kontraktini yangilamasdan yangi maydonlarni production APIga jo‘natmaslik kerak.

### Qo‘shimcha imkoniyat

Kelajakda quyidagi real holatni ham qo‘llab-quvvatlash tavsiya qilinadi:

text

```
Jami:     150 000
Naqd:      50 000
Karta:     70 000
Nasiya:    30 000
```

Kichik do‘konlarda bu juda foydali funksiya bo‘lishi mumkin.

* * *

## 🔴 FIN-03. Chegirmali mahsulotni qaytarishda noto‘g‘ri summa

**Dalil:** \[KOD\] + \[KONTRAKT\]

**Fayl:** `sale_detail_screen.dart:837–852`

Hozirgi mantiq:

dart

```
total += DecimalUtils.roundMoney(
  parsed * item.unitPrice,
);
```

So‘ng:

dart

```
if (rounded > widget.saleTotalAmount) {
  return widget.saleTotalAmount;
}
```

Bu faqat bitta qaytarish summasini chek umumiy summasi bilan cheklaydi.

Lekin chegirmani satrlarga taqsimlamaydi.

### Real edge case

Ikki mahsulot sotildi:

| Mahsulot | Narx |
| --- | --- |
| A | 50 000 |
| B | 50 000 |
| Chegirma | −20 000 |
| Mijoz to‘lagan | 80 000 |

Mijoz A mahsulotini qaytardi.

Hozirgi preview:

text

```
50 000 so‘m qaytariladi
```

Agar chek chegirmasi proporsional taqsimlangan bo‘lsa, to‘g‘ri qiymat:

text

```
40 000 so‘m
```

Keyinchalik B ham qaytarilsa, hozirgi UI yana 50 000 so‘m taklif qilishi mumkin.

Ya’ni 80 000 so‘mlik savdo uchun jami 100 000 so‘m qaytarish xavfi mavjud.

Backend amalda qancha qaytarishni hisoblayotgani alohida tekshirilishi kerak. Lekin sotuvchiga noto‘g‘ri preview ko‘rsatishning o‘zi ham kritik xato.

### Tuzatish

Har bir chek satrida:

text

```
gross_line_amount
allocated_discount
net_line_amount
returned_quantity
refunded_amount
remaining_refundable_amount
```

saqlanishi kerak.

Chegirma uchun yagona proporsional taqsimlash va yaxlitlash algoritmi bo‘lsin. Oxirgi satrga yaxlitlash qoldig‘i taqsimlansin.

### Majburiy invariant

text

```
0 <= totalRefundedAmount <= originalPaidAmount
```

Nasiya va aralash to‘lov qaytarilishida pulni qaytarish bilan qarzni kamaytirish alohida operatsiyalar sifatida yuritilsin.

* * *

## 🔴 FIN-04. Cheklar tarixidagi jami summa haqiqiy davr summasi emas

**Dalil:** \[KOD\]

**Fayllar:**

-   `sales_history_screen.dart:44`
-   `sales_history_screen.dart:135–154`
-   `sales_history_screen.dart:556–579`
-   `sales_dao.dart:42–47`

Hozir:

dart

```
static const int _pageSize = 50;
```

Jami summa esa yuklangan ma’lumotlar asosida hisoblanmoqda:

dart

```
for (final s in merged) {
  if (s.isReturned) continue;
  periodTotal += s.totalAmount;
}
```

### Real misol

Do‘konda bugun 300 ta chek mavjud.

Har biri 10 000 so‘mdan.

Haqiqiy tushum:

text

```
3 000 000 so‘m
```

Birinchi sahifada 50 ta chek keladi.

Ilova ko‘rsatishi mumkin:

text

```
Bugun • 50 ta chek
500 000 so‘m
```

Bu raqam foydalanuvchi “Ko‘proq yuklash” tugmasini bosgan sari ortadi.

**Hisobot summasi scroll yoki paginationga bog‘liq bo‘lmasligi kerak.**

Yana bir muammo: offline fallback faqat oxirgi 100 ta lokal sotuvdan foydalanadi.

### Tuzatish

Cheklar ro‘yxati va statistikani ajratish:

text

```
GET /sales
GET /sales/summary
```

Yoki yagona javob:

JSON

```
{
  "items": [],
  "pagination": {
    "total": 300,
    "limit": 50
  },
  "summary": {
    "sales_count": 300,
    "total_revenue": "3000000.00"
  }
}
```

Backend yangilanguncha UI:

> Yuklangan 50 ta chek summasi

deb ko‘rsatishi kerak.

Qo‘shimcha:

-   `failed` cheklar tasdiqlangan tushumga qo‘shilmasin.
-   `pending` cheklar alohida ko‘rsatilsin.
-   Lokal fallbackda qaytarilgan cheklar statusi ham hisobga olinsin.
-   Qisman qaytarilgan sotuvlarda summa semantikasi backend bilan moslashtirilsin.
-   Yangi chek qo‘shilganda offset pagination sababli takroriy satrlar chiqmasligi uchun ID bo‘yicha deduplication ishlatilsin.

* * *

## 🔴 FIN-05. Moliyaviy operatsiyalar takrorlanishi mumkin

**Fayllar:**

-   `finance_api.dart:460–480`
-   `finance_api.dart:506–525`
-   `finance_api.dart:550–564`
-   `sales_controller.dart:354–360`
-   `inventory_controller.dart:230–237`

Quyidagi operatsiyalarda idempotency bir xil standartda emas:

| Operatsiya | Holat |
| --- | --- |
| Offline sotuv | Event ID mavjud |
| Offline kirim | Event ID mavjud |
| Offline qaytarish | Event ID mavjud |
| Nasiya to‘lovi | Dialog davomida saqlanadigan kalit mavjud |
| Yetkazib beruvchiga to‘lov | Alohida idempotency kaliti ko‘rinmaydi |
| Xarajat yaratish | Alohida idempotency kaliti ko‘rinmaydi |
| Kassa yopish | Alohida idempotency kaliti ko‘rinmaydi |
| Online qaytarish | Har chaqiruvda yangi UUID |
| Reviziya | Har chaqiruvda yangi UUID |

### Real vaziyat

1.  Do‘kon egasi 500 000 so‘m xarajat kiritadi.
2.  Server operatsiyani saqlaydi.
3.  Internet uziladi.
4.  Telefon javobni olmaydi.
5.  Foydalanuvchi yana “Saqlash”ni bosadi.
6.  Ikkinchi xarajat yaratilishi mumkin.

`_submitting` yoki `_saving` bunday vaziyatni to‘liq hal qilmaydi.

### Yechim

Har bir biznes operatsiyasi uchun:

text

```
operationId
idempotencyKey
payloadFingerprint
status
createdAt
lastAttemptAt
serverReference
```

Bir xil operatsiya qayta yuborilganda aynan bir xil kalit ishlatilishi kerak.

Timeout sodir bo‘lsa:

text

```
Operatsiya bajarilmadi
```

deyishdan oldin, server natijasi noma’lum bo‘lishi mumkinligini hisobga olish kerak.

To‘g‘ri UX:

> To‘lov holatini tekshiryapmiz. Hozircha qayta to‘lov qilmang.

* * *

## 🟠 FIN-06. Noto‘g‘ri pul qiymati 0 ga aylantirilmoqda

**Fayllar:**

-   `finance_api.dart:13–16`
-   `reports_api.dart:13–16`
-   `inventory_api.dart:16–19`

Mavjud kod:

dart

```
return Decimal.tryParse(raw.toString())
    ?? Decimal.parse(fallback);
```

Moliyaviy qiymat buzilgan formatda kelsa, u `0` bo‘lib qolishi mumkin.

Bu:

-   foyda;
-   qarz;
-   tannarx;
-   xarajat;
-   kassadagi pul;

uchun xavfli.

### Yechim

Majburiy moliyaviy maydonlar uchun strict parsing:

dart

```
Decimal parseRequiredMoney(
  Object? raw,
  String field,
) {
  final value = raw == null
      ? null
      : Decimal.tryParse(raw.toString());

  if (value == null) {
    throw FormatException(
      'Invalid money field: $field',
    );
  }

  return value;
}
```

Noma’lum summa va haqiqiy nol bir xil ma’noga ega emas.

* * *

## 🟠 FIN-07. Chekda chegirma ko‘rsatilmaydi

**Fayllar:**

-   `sale_detail_screen.dart:312–336`
-   `sale_detail_screen.dart:614–632`
-   `decimal_utils.dart:89–135`
-   `local_sales.dart`

`discountAmount` remote model va detail metodiga berilgan, ammo UI va mijoz uchun nusxalanadigan chekda alohida chegirma satri mavjud emas.

Masalan:

text

```
Sut       20 000
Non       10 000
Shakar    30 000

Jami      55 000
```

Mijoz 5 000 so‘m qayerga ketganini tushunmaydi.

To‘g‘ri format:

text

```
Mahsulotlar:    60 000
Chegirma:       -5 000
To‘landi:       55 000
```

Shuningdek, ichki xodim izohi avtomatik ravishda mijozga beriladigan chek matniga qo‘shilmasligi kerak.

* * *

## 6\. Offline-first va Sync Engine auditi

## Baho: 5.0/10

Bu loyihaning eng yaxshi arxitektura qarorlaridan biri, lekin ayni paytda eng ko‘p ehtiyotkorlik talab qiladigan qism.

## 6.1. Yaxshi bajarilgan qismlar

`SalesDao.recordOfflineSale()`:

dart

```
await transaction(() async {
  await into(localSales).insert(sale);

  await batch((b) {
    b.insertAll(localSaleItems, items);
  });

  await into(syncOutbox).insert(outboxEvent);

  await batch((b) {
    b.insertAll(pendingStockDeltas, deltas);
  });
});
```

Bu yaxshi qaror.

Sotuv:

-   chek;
-   chek satrlari;
-   sinxronizatsiya hodisasi;
-   qoldiq o‘zgarishi;

bitta SQLite tranzaksiyasida saqlanadi.

Agar transaction muvaffaqiyatsiz bo‘lsa, uning bir qismi alohida saqlanib qolmasligi kerak.

Bu mexanizmni saqlash zarur.

* * *

## 🔴 SYNC-01. Failed → Retry vaqtida mahsulot qoldig‘i tiklanmaydi

**Fayl:** `sync_dao.dart:77–91,199–215`

Xato sodir bo‘lganda:

dart

```
await (delete(pendingStockDeltas)
  ..where((t) => t.eventId.equals(r.eventId)))
  .go();
```

Qayta yuborilganda esa:

dart

```
status: Value('pending')
```

qilinadi.

Lekin avval o‘chirilgan `pendingStockDeltas` qaytadan yaratilmaydi.

### Real vaziyat

text

```
Server qoldig‘i: 10 dona
Sotildi:          3 dona

Lokal qoldiq:     7 dona
```

Server xato qaytardi:

text

```
Delta o‘chirildi
Lokal qoldiq:    10 dona
```

Foydalanuvchi “Qayta yuborish”ni bosdi:

text

```
Status: pending
Lokal qoldiq: 10 dona
```

Kutilgan holat:

text

```
Status: pending
Lokal qoldiq: 7 dona
```

### Yechim

Delta ma’lumotlarini butunlay o‘chirib yuborish o‘rniga ularning qo‘llanish holatini boshqarish yoki ularni immutable event ma’lumotlaridan tiklash kerak.

text

```
Pending
   ↓
Sending
   ↓
Applied / Failed / Conflict
   ↓
Retry / Resolve / Cancel
```

Har bir status o‘zgarishi delta va boshqa lokal biznes ma’lumotlari bilan bir tranzaksiyada bajarilsin.

Muhim: real mahsulot sotilgan bo‘lsa, serverdagi texnik xato uni fizik jihatdan do‘konga qaytarmaydi. Shuning uchun server rad etgan operatsiyani qanday hisoblash biznes qoidasi sifatida ham belgilanishi kerak.

* * *

## 🔴 SYNC-02. Qaytarish rad etilsa, lokal chek noto‘g‘ri qoladi

**Fayllar:**

-   `sales_dao.dart:86–111`
-   `sales_controller.dart:244–327`
-   `sync_dao.dart:53–100`
-   `sync_dao.dart:217–231`

Offline qaytarishda:

dart

```
returnedQuantity: Value(upd.newReturnedQuantity)
```

darhol o‘zgartiriladi.

Lekin qaytarish hodisasi `failed` bo‘lsa:

-   Pending delta olib tashlanadi.
-   Outbox xato holatiga o‘tadi.
-   `returnedQuantity` avvalgi qiymatiga qaytmaydi.

Failed hodisa o‘chirilganda ham aynan shu muammo mavjud.

### Natija

text

```
Sotilgan: 5 dona
Qaytarildi: 2 dona
Server: rad etdi
```

Ilovada qaytarish mumkin bo‘lgan miqdor:

text

```
3 dona
```

Serverda:

text

```
5 dona
```

### Qo‘shimcha muammo

`getSaleItems()` validation uchun tranzaksiyadan tashqarida chaqiriladi.

Ikki operatsiya bir vaqtning o‘zida bir xil eski qiymatni o‘qishi mumkin.

### To‘g‘ri yechim

Alohida qaytarish modeli:

text

```
local_returns
local_return_items
```

Har bir qaytarish original chek satriga bog‘lansin.

text

```
confirmedReturnedQty
pendingReturnedQty
failedReturnedQty
```

Qaytarilishi mumkin bo‘lgan miqdor yagona hisoblash modelidan olinsin.

* * *

## 🔴 SYNC-03. Push muvaffaqiyatli, pull muvaffaqiyatsiz bo‘lganda qoldiq eskiradi

**Fayllar:**

-   `sync_dao.dart:61–76`
-   `sync_api.dart:64–87`
-   `sync_engine.dart:167–182`

`updatedProducts` majburiy emas:

dart

```
this.updatedProducts = const []
```

Server hodisani `applied` yoki `duplicate` deb qaytarsa, delta o‘chiriladi.

Ammo server yangi mahsulot qoldig‘ini qaytarmasa va keyingi pull ishlamasa, lokal bazada eski `serverStock` qoladi.

### Real holat

text

```
serverStock = 20
pendingDelta = -5
effectiveStock = 15
```

Push tasdiqlandi:

text

```
pendingDelta = 0
serverStock = 20
effectiveStock = 20
```

Internet uzildi.

Real qoldiq 15 bo‘lsa ham ilova 20 ko‘rsatadi.

### Yechim

Backend bilan quyidagi kontraktlardan birini qat’iy kelishish:

1.  Har bir stock-changing ACK yangi `serverStock` va `version` qaytaradi.
2.  Yoki tasdiqlangan, ammo hali server snapshotiga qo‘shilmagan delta alohida holatda saqlanadi.

Delta faqat uning server snapshotiga qo‘shilgani aniq bo‘lganda chiqariladi.

* * *

## 🟠 SYNC-04. `await syncNow()` haqiqiy sinxronizatsiyani kutmasligi mumkin

**Fayl:** `sync_engine.dart:89–93`

dart

```
if (_isSyncing) {
  _resyncRequested = true;
  return;
}
```

Bu single-flight uchun qisman to‘g‘ri, ammo funksiyani kutayotgan boshqa metodlar uchun noto‘g‘ri semantika.

Masalan:

dart

```
await syncNow();

final local = await productDao
    .watchProductById(createdId)
    .first;
```

Agar sinxronizatsiya allaqachon ishlayotgan bo‘lsa, `await` darhol tugaydi.

Mahsulot serverda yaratilgan, ammo lokal bazaga hali tushmagan bo‘lishi mumkin.

Natijada foydalanuvchi:

> Tovar yaratildi, lekin lokal bazaga kelmadi

xabarini oladi.

### Yechim

Alohida API:

dart

```
Future<SyncResult> requestSync();

Future<SyncResult> waitUntilIdle();

Future<EventSyncResult> waitForEvent(
  String eventId,
);

Future<SyncResult> forceFullSync();
```

`SyncResult` quyidagilarni farqlasin:

text

```
completed
offline
partial
failed
sessionChanged
timeout
```

Sinxronizatsiya tugashini kutish va uni ishga tushirish ikki xil operatsiya bo‘lishi kerak.

* * *

## 🟠 SYNC-05. Retry va backoff strategiyasi yetarli emas

`app.dart` har 60 soniyada sinxronizatsiya chaqiradi.

Bundan tashqari:

-   Login;
-   internet tiklanishi;
-   foregroundga qaytish;
-   sotuv;
-   kirim;
-   qaytarish;
-   katalog o‘zgarishi;

ham sync chaqiradi.

Bu keraksiz so‘rovlar va batareya sarfini oshirishi mumkin.

`retryCount` oshiriladi, ammo keyingi urinish vaqtini boshqaradigan to‘liq mexanizm ko‘rinmaydi.

### Tavsiya

text

```
1-urinish: darhol
2-urinish: 5 soniya
3-urinish: 15 soniya
4-urinish: 30 soniya
5-urinish: 1 daqiqa
6-urinish: 5 daqiqa
Keyingi: chegaralangan interval
```

Tasodifiy kichik kechikish — jitter qo‘shilsin.

Qo‘shimcha:

-   `429` uchun `Retry-After`.
-   `401` uchun sessiya tiklash.
-   `403` uchun ruxsat muammosi.
-   `409` uchun conflict resolution.
-   `422` uchun validation muammosi.
-   `5xx` uchun retry.
-   Tarmoq uzilganda intervalni isrof qilmaslik.
-   Androidda kerak bo‘lsa persistent background sync uchun WorkManager.

Hozirgi timer real background synchronization kafolati emas.

* * *

## 🟠 SYNC-06. Outbox javobining yaxlitligi yetarlicha tekshirilmagan

**Fayl:** `sync_engine.dart:165–183`

dart

```
await db.syncDao.applyPushResults(
  pushResp.results,
);
```

Natijalar avval bazaga qo‘llanadi, keyin returned IDlar tekshiriladi.

Quyidagi holatlar boshqarilishi kerak:

-   Server 100 ta eventdan 99 tasiga javob berdi.
-   Bo‘sh `results` keldi.
-   Bir event ID ikki marta keldi.
-   Kutilmagan status keldi.
-   Javobda ushbu batchga tegishli bo‘lmagan ID mavjud.
-   Server operatsiyani bajargan, lekin ACK to‘liq kelmagan.

### Yechim

Natijalarni bazaga yozishdan oldin validatsiya qilish.

text

```
requestedEventIds
returnedEventIds
missingEventIds
unexpectedEventIds
duplicateResultIds
```

Noma’lum natijada event avtomatik ravishda muvaffaqiyatli yoki yakuniy xato deb belgilanmasin.

* * *

## 🟠 SYNC-07. Full snapshot ma’lumotlar yaxlitligi

**Fayllar:**

-   `sync_api.dart:226–237`
-   `sync_dao.dart:111–128`

Server javobida `products` mavjud bo‘lmasa, DTO uni bo‘sh ro‘yxat sifatida qabul qiladi.

dart

```
final rawProducts =
    json['products'] as List<dynamic>? ?? const [];
```

Full snapshotda esa bo‘sh ro‘yxat barcha lokal mahsulotlarni o‘chirishga olib keladi.

### Yechim

Quyidagi holatlarni farqlash:

text

```
products mavjud emas → invalid response
products: null → invalid response
products: [] → valid empty snapshot, agar explicit tasdiqlangan bo‘lsa
```

Katta snapshot uchun:

-   snapshot ID;
-   `isComplete`;
-   expected count;
-   schema version;
-   server cursor;
-   staging table;

ishlatish tavsiya qilinadi.

`isNotIn(prodIds)` katta kataloglarda SQLite parametrlar limitiga duch kelishi ham mumkin. Staging table va `NOT EXISTS` bunday holatda yaxshiroq variant.

* * *

## 7\. Offline cache auditi

## Baho: 4.0/10

## 🔴 CACHE-01. Kechagi yoki o‘tgan oylik hisobot bugungi hisobot sifatida ko‘rsatilishi mumkin

**Fayl:** `offline_cache.dart:33–37,121–138,184–189`

Hozir:

dart

```
return path == '/api/v1/reports/summary' ||
    path == '/api/v1/reports/shopping-list';
```

Ushbu endpointlar exact cache topilmaganda faqat endpointga tegishli eng oxirgi javobni olishi mumkin.

### Real holat

1.  Do‘kon egasi internet orqali 30 kunlik hisobotni ochdi.
2.  Hisobot keshga saqlandi.
3.  Internet uzildi.
4.  Egasi “Bugun”ni tanladi.
5.  Bugungi exact cache mavjud emas.
6.  Oxirgi 30 kunlik response qaytishi mumkin.

Dashboardning tanlangan filtri esa:

text

```
Bugun
```

bo‘lib qoladi.

Retseptsiz eski hisobot ko‘rsatishdan ko‘ra ma’lumot mavjud emasligini ko‘rsatish xavfsizroq.

### Tuzatish

Moliyaviy hisobotlarda faqat exact cache:

text

```
storeId
userId
role
serverOrigin
endpoint
dateFrom
dateTo
filters
schemaVersion
```

bo‘yicha olinsin.

Mos kelmaydigan ma’lumotni avtomatik ishlatmaslik kerak.

### To‘g‘ri UX

text

```
Bugungi hisobot saqlanmagan.

Internetga ulaning yoki oxirgi
saqlangan hisobotni ko‘ring.

[ 1–30 iyun hisobotini ochish ]
```

* * *

## 🟠 CACHE-02. Offline response onlayn response sifatida ishlatilmoqda

**Fayllar:**

-   `offline_cache.dart:103–115`
-   `reports_api.dart`
-   `sales_api.dart`
-   `finance_api.dart`
-   `shopping_list_controller.dart:117–135`

Cache interceptor:

dart

```
statusCode: 200
```

bilan response qaytaradi.

`offlineCache: true` belgisi qo‘shilgan, lekin yuqoridagi API metodlari asosan faqat `response.data` qiymatini DTOga aylantirib qaytaradi.

Natijada UI ma’lumotning asl manbasini bilmay qoladi.

Bozorlik controlleri esa keshdan kelgan natijani:

dart

```
fromCache: false
```

deb saqlashi mumkin.

### Yechim

dart

```
enum DataSource {
  remote,
  localDatabase,
  cache,
}
```

dart

```
class DataSnapshot<T> {
  final T data;
  final DataSource source;
  final DateTime savedAt;
  final bool isStale;
}
```

Har bir moliyaviy ekranda:

text

```
Yangilangan: 14:32
Oflayn ma’lumot • 18 daqiqa oldin
```

ko‘rsatilishi kerak.

* * *

## 🟠 CACHE-03. SharedPreferences katta HTTP cache sifatida ishlatilgan

**Fayl:** `offline_cache.dart`

dart

```
static const int _maxEntries = 400;
```

400 ta yozuv 400 KB degani emas.

Masalan, bitta response 100 KB bo‘lsa, 400 ta response taxminan 40 MB ma’lumot hosil qiladi. Bu faqat potensial misol, haqiqiy hajm o‘lchanmagan.

Bundan tashqari:

-   JSON kodlash;
-   JSON dekodlash;
-   kalitlarni o‘qish;
-   eski yozuvlarni saralash;
-   har bir mutationdan keyin keshni tozalash;

ortiqcha CPU va xotira sarfi keltirib chiqarishi mumkin.

### Yechim

SharedPreferences faqat:

-   Oddiy sozlamalar.
-   UI preference.
-   Kichik konfiguratsiyalar.

uchun ishlatilsin.

HTTP cache Driftga ko‘chirilsin:

text

```
http_cache
──────────────
cache_key
scope_id
endpoint
payload
saved_at
expires_at
size_bytes
last_access_at
schema_version
```

Boshlang‘ich limit sifatida:

text

```
Max single response: 1–2 MB
Total cache budget: 10–20 MB
Eviction: LRU
```

Bu qiymatlar real qurilma profilingidan keyin sozlanishi kerak.

* * *

## 🟠 CACHE-04. Har bir mutation barcha HTTP cachelarni tozalashi mumkin

**Fayl:** `offline_cache.dart:55–65`

Har qanday muvaffaqiyatli:

text

```
POST
PUT
PATCH
DELETE
```

tegishli akkauntning keng doiradagi keshini invalidatsiya qiladi.

Bunga `/sync/push` ham kirishi mumkin.

Natijada sotuv sinxronlangach:

-   Eski dashboard;
-   nasiya ro‘yxati;
-   cheklar tarixi;
-   bozorlik;

keshlari birgalikda o‘chishi mumkin.

Keyin internet uzilsa, offline rejim kutilganidek ishlamaydi.

### Yechim

Endpointga bog‘liq targeted invalidation va stale marking.

Masalan:

text

```
New sale:
  sales → stale
  dashboard → stale
  shopping list → stale

Expense:
  finance → stale
  dashboard → stale

User update:
  users → stale
```

Keshni darhol yo‘q qilish o‘rniga eski ekanini belgilash ko‘p holatda qulayroq.

* * *

## 8\. POS — sotuv ekranining chuqur auditi

## Baho: 6.5/10

Sotuv ekrani ilovadagi eng ko‘p ishlatiladigan ekran bo‘lishi ehtimoli yuqori.

Shuning uchun u eng tez, eng sodda va eng ishonchli ekran bo‘lishi kerak.

## 8.1. Yaxshi tomonlari

| Funksiya | Baho |
| --- | --- |
| Offline sotuv saqlash | 8.5 |
| Barcode orqali qidiruv | 8.0 |
| Tezkor mahsulotlar | 8.0 |
| Savatni vaqtincha saqlash g‘oyasi | 9.0 |
| Narx tekshirish rejimi | 8.5 |
| Og‘irlik va summa bo‘yicha sotuv | 8.5 |
| Qaytim hisoblash | 8.0 |
| Chegirma tezkor tugmalari | 7.5 |
| Aralash to‘lov ma’lumot modeli | 3.0 |
| Savatning process death himoyasi | 3.0 |
| Kichik ekran uchun moslashuv | 5.0 |

* * *

## 🔴 POS-01. Turli savatlarning to‘lov qoralamasi aralashishi mumkin

**Fayl:** `checkout_sheet.dart:56–100`

dart

```
String get draftKey => 'checkout:draft';
```

Qoralama ayni savatga tegishli ekanini aniqlash uchun:

dart

```
if (savedSubtotal != currentSubtotal) {
  unawaited(clearDraft());
  return;
}
```

ishlatilgan.

Bu yetarli emas.

### Real vaziyat

Birinchi mijoz:

text

```
Savat: 100 000 so‘m
To‘lov: Nasiya
Mijoz: Akmal aka
Chegirma: 5 000 so‘m
```

Sotuvchi to‘lov oynasini yopadi va savatni kutishga qo‘yadi.

Ikkinchi mijoz:

text

```
Savat: 100 000 so‘m
To‘lov: Naqd
```

Ikkinchi savatning summasi bir xil bo‘lgani sababli birinchi mijozning:

-   ismi;
-   chegirmasi;
-   to‘lov turi;
-   nasiya IDsi;

tiklanishi mumkin.

Bu noto‘g‘ri odamga qarz yozilishiga olib kelishi mumkin.

### Yechim

Har bir savatda doimiy ID:

dart

```
class PosCart {
  final String cartId;
  final String userId;
  final int revision;
  final List<CartItem> items;
}
```

Qoralama kaliti:

dart

```
'checkout:$userId:$cartId:$revision'
```

Savat tarkibi o‘zgarganda to‘lov qoralamasining tegishli qismlari qayta validatsiya qilinishi kerak.

* * *

## 🟠 POS-02. Savatlar faqat RAMda saqlanmoqda

**Fayl:** `pos_controller.dart:16–27,301–347`

`items` va `heldCarts` Riverpod state ichida.

SQLite ichida faol savat yoki kechiktirilgan savatlar uchun persistence ko‘rinmaydi.

### Real vaziyat

-   Sotuvchi 25 ta mahsulot qo‘shdi.
-   Mijoz pul olishga ketdi.
-   Savat kutishga olindi.
-   Sotuvchi kamera yoki Telegramga o‘tdi.
-   Android RAM yetishmasligi sabab ilovani yopdi.
-   Savatlar yo‘qoldi.

### Tuzatish

text

```
local_carts
local_cart_items
```

Savat holatlari:

text

```
active
held
checking_out
completed
cancelled
```

`completeSale` tranzaksiyasida:

text

```
1. Sale yaratish
2. Sale items yaratish
3. Payments yaratish
4. Outbox yozish
5. Stock delta yozish
6. Cartni completed qilish
7. Checkout draftni tozalash
```

birgalikda bajarilishi kerak.

* * *

## 🟠 POS-03. Nasiya mijozlari har bir checkoutda yuklanmoqda

**Fayl:** `checkout_sheet.dart:124–151`

dart

```
unawaited(_loadDebtOptions());
```

Bu metod checkout ochilishi bilan ishlaydi.

Hatto foydalanuvchi:

-   Naqd;
-   Karta;
-   Aralash;

to‘lov qilsa ham barcha nasiya mijozlari so‘raladi.

Agar bir kunda 300 ta checkout ochilsa, shuncha ortiqcha API chaqiruvi yuz berishi mumkin.

### Yechim

Faqat `PaymentType.debt` tanlanganda:

dart

```
if (paymentType == PaymentType.debt) {
  await loadDebtCustomers();
}
```

Katta mijozlar ro‘yxatini to‘liq yuklash o‘rniga:

-   local searchable customer cache;
-   recent customers;
-   server-side search;
-   pagination;

ishlatish kerak.

* * *

## 🟠 POS-04. Mijozni faqat ism orqali avtomatik tanlash

**Fayl:** `checkout_sheet.dart:103–121`

dart

```
if (c.fullName.trim().toLowerCase() == note) {
  _selectedDebtCustomer = c;
  return;
}
```

### Real vaziyat

Do‘konda ikkita mijoz bor:

text

```
Akmal aka — 90 *** 12 34
Akmal aka — 93 *** 56 78
```

Ilova birinchi mos kelgan mijozni tanlashi mumkin.

Bundan tashqari, tanlangan mijoz nomi qo‘lda o‘zgartirilganda `_selectedDebtCustomer` tozalanadi, lekin `_draftDebtCustomerId` eski qiymatda qolishi mumkin.

### Yechim

-   Mijoz faqat unique ID orqali bog‘lansin.
-   Bir xil ismli mijozlar avtomatik tanlanmasin.
-   Telefon oxirgi 4 raqami ko‘rsatilsin.
-   Qidiruv va izoh ikki alohida field bo‘lsin.
-   Mijoz o‘zgarsa eski draft ID ham tozalansin.

* * *

## 🟠 POS-05. Narx tekshirish rejimi barcha tanlash usullarida ishlamaydi

**Fayl:** `pos_screen.dart:164–198,528–561,644–649`

Barcode skanerlanganda:

dart

```
if (_priceCheckMode) {
  await _showPriceCheckSheet(entry);
  return;
}
```

Lekin qidiruv orqali yoki quick pick orqali mahsulot tanlanganda to‘g‘ridan-to‘g‘ri:

dart

```
_onProductSelected(entry)
```

chaqiriladi.

### Natija

Sotuvchi narx tekshirish rejimida bo‘lsa ham, qidiruv natijasiga bosganda mahsulot savatga qo‘shilishi mumkin.

### Yechim

Yagona handler:

dart

```
Future<void> handleProductSelection(
  ProductWithEffectiveStock entry,
) async {
  if (_priceCheckMode) {
    await _showPriceCheckSheet(entry);
    return;
  }

  await _onProductSelected(entry);
}
```

Barcha kirish nuqtalari shu orqali ishlasin.

* * *

## 🟠 POS-06. Sotuv vaqtida ma’lumotlar qayta tekshirilmaydi

`CartItem` tarkibida mahsulot va qoldiq snapshot saqlanadi.

Savat ochiq turgan vaqtda:

-   Narx o‘zgarsa.
-   Mahsulot o‘chirilsa.
-   Boshqa sotuvchi barcha qoldiqni sotsa.
-   Qadoq o‘lchami o‘zgarsa.
-   Mahsulot birligi o‘zgarsa.

savatdagi ma’lumot eskirib qoladi.

### To‘g‘ri yondashuv

Checkout oldidan lokal DB orqali savat mahsulotlarini birgalikda qayta tekshirish.

text

```
Narx o‘zgardi:
12 000 → 13 000

[ Eski narxni saqlash ]
[ Yangi narxni qo‘llash ]
```

Eski narxni saqlashga ruxsat biznes qoidasiga bog‘liq bo‘lishi kerak.

Oflayn holatda boshqa qurilmadagi o‘zgarishni oldindan bilish mumkin emas, shuning uchun serverda conflict va audit mexanizmi ham zarur.

* * *

## 🟠 POS-07. Savatdagi turli mahsulotlar soni noto‘g‘ri atalgan

**Fayl:** `pos_controller.dart:37`

dart

```
int get totalLineCount => items.length;
```

UI:

text

```
5 xil mahsulot
```

Ammo bir xil kilogrammli mahsulot ikki marta qo‘shilsa, alohida satrlar yaratiladi.

Bu ikki xil mahsulot degani emas.

### Yechim

dart

```
int get uniqueProductCount =>
    items.map((e) => e.product.id).toSet().length;
```

UI:

text

```
4 xil mahsulot • 6 satr
```

* * *

## 🟠 POS-08. Dona mahsulotga kasr miqdor kiritish mumkin

**Fayllar:**

-   `pos_screen.dart:1300–1315`
-   `receipt_line_sheet.dart`
-   `stocktaking_screen.dart`
-   `write_off_screen.dart`
-   `sale_detail_screen.dart`

Deyarli barcha joyda:

dart

```
DecimalTextInputFormatter(decimalRange: 3)
```

ishlatilgan.

Natijada:

text

```
0.250 dona Coca-Cola
1.375 dona tuxum
0.800 dona shokolad
```

kabi qiymatlarni kiritish mumkin.

Agar biznesda donalab sotiladigan mahsulotlar bo‘linmaydigan bo‘lsa, bu noto‘g‘ri.

### Yechim

Yagona `QuantityPolicy`:

| Birlik | Minimal miqdor | Kasr |
| --- | --- | --- |
| Dona | 1 | Yo‘q |
| Kg | 0.001 | 3 xona |
| Litr | 0.001 | 3 xona |
| Blok | 1 | Odatda yo‘q |
| Qadoq | Biznes qoidasiga ko‘ra | Sozlanadigan |

Faqat input formatter emas, domain va server ham buni tekshirishi kerak.

* * *

## 🟠 POS-09. To‘lov validatsiyasi asosan UI ichida

**Fayl:** `pos_controller.dart:351–473`

Controller:

-   Bo‘sh savatni tekshiradi.
-   Parallel checkoutni tekshiradi.
-   Lekin barcha payment va discount biznes qoidalarini mustaqil tekshirmaydi.

Masalan:

dart

```
final totalAmount =
    subtotal > cleanDiscount
        ? DecimalUtils.roundMoney(
            subtotal - cleanDiscount,
          )
        : Decimal.zero;
```

Chegirma jami summaga teng bo‘lsa nol qiymatli savdo hosil bo‘lishi mumkin.

Naqd maydon bo‘sh bo‘lsa ham checkout imkoniyati mavjud. Bu ataylab qilingan bo‘lishi mumkin, ammo foydalanuvchiga aniq ko‘rsatilishi kerak.

### Yechim

text

```
CheckoutValidator
PaymentValidator
DiscountPolicy
QuantityPolicy
```

barcha qoidalarni Flutter widgetdan tashqarida ishlatsin.

text

```
subtotal > 0
discount >= 0
discount < subtotal
finalTotal > 0
cashReceived >= cashRequired
mixedPaymentSum == finalTotal
debtCustomerId mavjud
```

Bepul mahsulot berish kerak bo‘lsa, uni normal sotuvga 100% chegirma berish o‘rniga alohida ruxsatli operatsiya qilish ma’qul.

* * *

## 9\. Ombor va kirim auditi

## Baho: 5.5/10

## 🔴 INV-01. Dona → qadoq o‘tganda tannarx jiddiy buzilishi mumkin

**Fayl:** `receipt_line_sheet.dart:188–193,247–279`

dart

```
final currentCosts = _computeCosts();

final pack = _effectivePackQty;
```

Getter:

dart

```
if (_mode != ReceiptInputMode.package) {
  return Decimal.one;
}
```

Muammo shundaki, yangi rejimga o‘tishdan oldin eski rejim asosida qadoq qiymati olinmoqda.

### Real vaziyat

Mahsulot:

text

```
1 dona: 10 000 so‘m
1 blok: 6 dona
```

Foydalanuvchi dona rejimidan blok rejimiga o‘tadi.

Kutilgan:

text

```
1 blok narxi = 60 000 so‘m
```

Kod esa eski rejimdagi `pack = 1` qiymatini ishlatib:

text

```
1 blok narxi = 10 000 so‘m
```

qoldirishi mumkin.

Natijada:

text

```
1 dona tannarxi = 1 666.67 so‘m
```

Bu real foyda hisobotlarini keskin buzadi.

### Yechim

Qadoq miqdorini rejimdan mustaqil o‘qish:

dart

```
Decimal? get parsedPackageQty {
  final value = DecimalUtils.tryParse(
    _packQtyController.text,
  );

  if (value == null || value <= Decimal.zero) {
    return null;
  }

  return DecimalUtils.roundQty(value);
}
```

Rejim almashtirish alohida domain kalkulyatorga ko‘chirilsin.

### Majburiy testlar

text

```
1 dona = 10 000
1 blok = 6 dona

Dona → blok = 60 000
Blok → dona = 10 000
Dona → blok → dona = 10 000
```

Miqdor ham qanday o‘zgarishi aniq belgilansin: rejimni almashtirish fizik miqdorni saqlaydimi yoki yangi miqdor kiritishni talab qiladimi.

* * *

## 🔴 INV-02. AI yuk xati qo‘lda kiritilgan kirimni yo‘qotishi mumkin

**Fayllar:**

-   `standalone_stock_receipt_screen.dart:292–366`
-   `invoice_review_screen.dart:417–478`

Hozir AI review ekranida ikkita yo‘l mavjud:

text

```
Ro‘yxatga
Tasdiqlab kirim
```

Agar foydalanuvchi oldindan qo‘lda 10 ta mahsulot kiritgan bo‘lsa, so‘ng AI orqali yana 15 ta satrni o‘qitsa va “Tasdiqlab kirim”ni bossa:

AI review faqat o‘zidagi satrlarni yuboradi.

Keyin parent screen:

dart

```
if (result.committed) {
  await clearDraft();
  if (mounted) context.go(_backRoute);
  return;
}
```

Oldingi 10 ta satr saqlanmagan bo‘lsa ham qoralama tozalanadi va ekran yopiladi.

### Yechim

AI faqat kirimga ma’lumot kiritish vositasi bo‘lsin.

text

```
AI → OCR → Tekshirish → Kirim ro‘yxatiga qo‘shish
```

Barcha kirimlar yagona `ReceiptDraft` va yagona confirmation ekranidan o‘tsin.

Agar alohida kirim yaratish funksiyasi kerak bo‘lsa, u foydalanuvchiga aniq ko‘rsatilishi va oldingi qoralamani saqlab qolishi kerak.

* * *

## 🔴 INV-03. Kirim xatodan keyin ikki marta yaratilishi mumkin

**Fayllar:**

-   `inventory_controller.dart:130–192`
-   `standalone_stock_receipt_screen.dart:368–401`

Har safar submit qilinganda yangi UUID:

dart

```
final eventId = _uuid.v4();
```

Server eventni rad etsa:

-   Birinchi event failed holatda qoladi.
-   UI foydalanuvchiga yana saqlashga ruxsat beradi.
-   Yangi event ID bilan boshqa kirim yaratiladi.
-   Eski failed event ham keyin qayta yuborilishi mumkin.

### Yechim

Kirim hujjati IDsi saqlash bosilganda emas, kirim qoralamasi yaratilganda shakllantirilsin.

text

```
receiptId
revision
eventId
status
```

Qayta yuborish va tuzatilgan yangi versiya bir-biridan qat’iy farqlansin.

Yakunlangan operatsiya bilan qoralamani tozalash imkon qadar yagona lokal tranzaksiyada bajarilishi kerak.

* * *

## 🟠 INV-04. Jami summa orqali kiritilgan tannarx yaxlitlashda yo‘qoladi

**Fayllar:**

-   `receipt_line_sheet.dart:214–218,239–243,344–370`
-   `receipt_models.dart:58–66`

Misol:

text

```
3 dona mahsulot
Jami: 10 000 so‘m
```

Bir dona:

text

```
3 333.33 so‘m
```

Keyin draft:

text

```
3 × 3 333.33 = 9 999.99 so‘m
```

Asl jami saqlanmaydi.

Katta miqdorlarda farq kattalashishi mumkin.

### Yechim

`ReceiptLineDraft` tarkibiga:

text

```
costBasis
originalInputAmount
originalLineTotal
resolvedUnitCost
roundingAdjustment
```

qo‘shish.

Foydalanuvchi jami summani kiritgan bo‘lsa, shu summa authoritative qiymat bo‘lishi kerak.

* * *

## 🟠 INV-05. Nolga bo‘lish orqali UI exception ehtimoli

**Fayl:** `receipt_line_sheet.dart:224–243`

dart

```
final baseQty = DecimalUtils.roundQty(qty * pack);
```

Keyin:

dart

```
DecimalUtils.divideAndRound(
  lineTotal,
  baseQty,
  2,
);
```

Masalan:

text

```
qty = 0.001
pack = 0.001

baseQty = 0.000001
roundQty = 0.000
```

Natijada denominator nol bo‘ladi.

`divideAndRound` exception chiqaradi.

Ushbu hisoblash `build()` ichidan ham chaqiriladi.

### Yechim

-   Qadoq qiymatini biznes qoidasiga mos tekshirish.
-   Resolved quantity yaxlitlangandan keyin qayta tekshirish.
-   Nol denominator bilan hisoblamaslik.
-   Xatoni UI exception emas, field validation sifatida ko‘rsatish.

* * *

## 🟠 INV-06. Partial payment qoidalari UI va controllerda farq qiladi

UI:

dart

```
partialPaid >= totalCost
```

Controller:

dart

```
roundedPaid > totalCost
```

UI jami summaga teng qisman to‘lovni xato deb ko‘rsatadi.

Controller esa uni qabul qilishi mumkin.

### To‘g‘ri qoida

text

```
paid:
  paidAmount == totalCost

unpaid:
  paidAmount == 0

partial:
  0 < paidAmount < totalCost
```

Foydalanuvchi jami summani kiritsa, UI avtomatik yoki tasdiq orqali “To‘landi” holatiga o‘tsin.

* * *

## 🟠 INV-07. Sotuvchi kirim qilganida avtomatik “To‘landi” bo‘ladi

**Fayl:** `inventory_controller.dart:74–95`

dart

```
final effectivePaymentStatus =
    isOwner ? paymentStatus : 'paid';
```

### Real vaziyat

Yetkazib beruvchi 5 million so‘mlik mahsulotni qarzga tashlab ketdi.

Do‘kon egasi do‘konda yo‘q.

Sotuvchi kirim qiladi.

Ilova uni avtomatik `paid` deb yuboradi.

Bu yetkazib beruvchi qarzi hisobga olinmasligiga olib kelishi mumkin.

### Yechim

Ikki variant:

1.  Sotuvchiga to‘lov holatini kiritishga ruxsat, lekin tasdiqlash egadan.
2.  Sotuvchi kirimni “Tekshirish kutilmoqda” holatida yaratadi.

text

```
received
pending_owner_review
confirmed_paid
confirmed_unpaid
confirmed_partial
```

Ruxsat yo‘qligi haqiqiy to‘lov amalga oshirilganini anglatmaydi.

* * *

## 🟠 INV-08. AI orqali kirim va bozorlik orqali kirim default paid

AI kirim:

dart

```
.submitOfflineReceipt(
  lines: drafts,
  supplierNote: ...,
)
```

Bozorlikdan kirim:

dart

```
.submitOfflineReceipt(
  lines: lines,
  supplierNote: ...,
)
```

Ikkalasida ham `paymentStatus` berilmagan.

Default:

dart

```
String paymentStatus = 'paid'
```

Shu sababli oddiy kirimda mavjud bo‘lgan:

-   To‘landi;
-   Qarzga;
-   Qisman;

imkoniyatlari boshqa kirim oqimlarida yo‘qolmoqda.

Barcha kirimlar yagona confirmation ekranidan o‘tishi zarur.

* * *

## 🟠 INV-09. Reviziya vaqtida parallel sotuv

**Fayl:** `inventory_controller.dart:216–239`

Reviziyadan oldin pending eventlarni yuborish yaxshi qaror.

Lekin ikki telefonli do‘konda:

1.  Egasi 20 dona mahsulot sanadi.
2.  Sotuvchi parallel ravishda 2 dona sotdi.
3.  Egasi reviziyani tasdiqladi.
4.  Serverga `actualQty = 20` ketdi.

Agar server versiya va sanash vaqtini tekshirmasa, sotuv natijasi bekor bo‘lishi mumkin.

### Yechim

JSON

```
{
  "product_id": "...",
  "actual_qty": "20.000",
  "expected_version": 42,
  "counted_at": "...",
  "idempotency_key": "..."
}
```

Versiya o‘zgarganda:

> Sanash vaqtida ushbu mahsulotdan 2 dona sotildi. Qoldiqni qayta tekshiring.

* * *

## 10\. Nasiya daftari auditi

## Baho: 5.5/10

### Yaxshi tomonlari

-   Mijoz yaratish.
-   Telefon raqami.
-   Boshlang‘ich qarz.
-   Qisman to‘lov.
-   Naqd va karta orqali qaytarish.
-   Qarz tarixi.
-   Eslatma nusxalash.
-   To‘lovda idempotency kalitining mavjudligi.

### Kamchiliklar

| ID | Muammo | Daraja |
| --- | --- | --- |
| DEBT-01 | Mijozni ism orqali avtomatik aniqlash | P0 |
| DEBT-02 | Mijoz tanlash va izoh bir maydonda | P1 |
| DEBT-03 | Telefon normalizatsiyasi ko‘rinmaydi | P1 |
| DEBT-04 | Qidiruv faqat submit orqali serverga yuboriladi | P2 |
| DEBT-05 | Parallel qidiruv javoblarida eski natija ustun kelishi mumkin | P1 |
| DEBT-06 | To‘lovdan oldin balansning yangiligi kafolatlanmagan | P1 |
| DEBT-07 | Oflayn nasiya balansiga lokal pending sotuvlar integratsiyasi ko‘rinmaydi | P1 |
| DEBT-08 | Qarzni qaytarish muddati mavjud emas | P2 |
| DEBT-09 | Nasiya limiti mavjud emas | P2 |
| DEBT-10 | To‘lovdan keyingi qoldiq oldindan ko‘rsatilmaydi | P2 |

## 10.1. Qarz balansi va to‘lov xavfi

**Fayl:** `debt_ledger_screen.dart:498–552`

dart

```
final customer =
    _detail?.customer ?? widget.customer;
```

Detail hali yuklanmagan yoki xatolik yuz bergan bo‘lsa ham eski mijoz qiymatidan foydalaniladi.

To‘lov tugmasi:

dart

```
customer.currentBalance > Decimal.zero
```

sharti bilan faol bo‘lishi mumkin.

### Tuzatish

To‘lov uchun:

-   Yangi balans.
-   Oxirgi yangilangan vaqt.
-   To‘lovdan keyingi taxminiy qoldiq.
-   Tasdiqlash.
-   Serverdagi atomik balans tekshiruvi.

bo‘lishi kerak.

## 10.2. Tavsiya etilgan nasiya UI

text

```
┌────────────────────────────────┐
│ Akmal Karimov                  │
│ +998 90 *** 12 34              │
│                                │
│ Joriy qarz                     │
│  850 000 so‘m                  │
│                                │
│ Oxirgi to‘lov: 5 kun oldin     │
│ To‘lash muddati: 25-iyul       │
├────────────────────────────────┤
│ [To‘lov olish]   [Eslatma]     │
├────────────────────────────────┤
│ Bugun                          │
│ + 50 000   Nasiya savdo        │
│ -100 000   Naqd to‘lov         │
│                                │
│ Kecha                          │
│ +250 000   Nasiya savdo        │
└────────────────────────────────┘
```

Kichik do‘kon uchun qo‘shimcha CRM emas, aynan shu kabi oddiy qarz nazorati foydaliroq.

* * *

## 11\. Kassa va xarajatlar auditi

## Baho: 4.5/10

## 🔴 CASH-01. Kassa yopish xavfsizligi

**Fayl:** `cash_and_expenses_screen.dart:122–200,240–256,354–362`

Kassa allaqachon yopilgan bo‘lsa:

dart

```
if (preview.alreadyClosed)
```

faqat ogohlantirish ko‘rsatilmoqda.

Lekin tugma:

dart

```
onPressed: _submitting
    ? null
    : _submitClosure,
```

faol qoladi.

Bundan tashqari:

-   Pending sotuvlar tekshirilmaydi.
-   Failed operatsiyalar tekshirilmaydi.
-   Preview cached response bo‘lishi mumkin.
-   Preview olingandan keyin yangi savdo sodir bo‘lishi mumkin.
-   Kassa preview sanasi submit metodiga berilmaydi.

### Yarim tunda sodir bo‘ladigan edge case

text

```
23:59 — kassa preview ochildi.
00:01 — kassa yopish tasdiqlandi.
```

`closureDate` yuborilmagani sababli server default yangi sanani ishlatsa, boshqa kun yopilishi mumkin.

### Yechim

Kassa yopishdan oldin:

text

```
1. Lokal pending operatsiyalarni tekshirish.
2. Failed operatsiyalarni tekshirish.
3. Server bilan yakuniy sync.
4. Fresh closure preview olish.
5. Preview sanasini ko‘rsatish.
6. Kassa farqini hisoblash.
7. Farq bo‘lsa izoh talab qilish.
8. Idempotent submit.
9. Serverda sana/smena bo‘yicha unique constraint.
10. Tasdiqlangan closure natijasini ko‘rsatish.
```

Faqat ushbu telefondagi pending eventlarni tekshirish yetarli emas. Ko‘p qurilmali tizimda server ham late-arriving sales siyosatiga ega bo‘lishi kerak.

* * *

## 🟠 CASH-02. Xarajatlar uchun vaqt oralig‘i yo‘q

`FinanceApi.listExpenses()` quyidagilarni qo‘llab-quvvatlaydi:

dart

```
DateTime? dateFrom,
DateTime? dateTo,
String? category,
```

Lekin UI:

dart

```
.listExpenses();
```

deb chaqiradi.

### Natija

Do‘kon egasi:

-   Bugungi xarajat.
-   Haftalik xarajat.
-   Oylik xarajat.
-   Faqat ijara xarajati.
-   Faqat transport xarajati.

kabi tahlillarni xarajatlar ekranidan to‘liq bajara olmaydi.

Bu loyiha maqsadiga bevosita tegishli katta UX kamchiligi.

### Tavsiya

text

```
[Bugun] [7 kun] [30 kun] [Davr]

Jami xarajat: 1 850 000

Ijara          900 000
Oylik          500 000
Transport      250 000
Kommunal       150 000
Boshqa          50 000
```

* * *

## 🟠 CASH-03. Xarajatni o‘chirish o‘rniga bekor qilish

Moliya uchun tarixiy yozuvni oddiy `DELETE` qilish xavfli bo‘lishi mumkin.

Mobil klient:

dart

```
await _dio.delete(
  '/api/v1/finance/expenses/$expenseId',
);
```

chaqiradi.

Backend hard delete yoki soft delete ishlatayotgani noma’lum.

### Tavsiya

Moliyaviy operatsiyalarda:

text

```
active
voided
reversed
```

holatlaridan foydalanish.

Har bir bekor qilish:

text

```
Kim bekor qildi?
Qachon?
Nima sababdan?
Oldingi summa qancha edi?
```

savollariga javob berishi kerak.

* * *

## 12\. Security auditi

## Baho: 4.0/10

Bu bo‘lim himoyaviy arxitektura, xavfsiz konfiguratsiya va ma’lumotlarni minimallashtirishga qaratilgan. Backendning haqiqiy ruxsat tekshiruvlari ushbu paketda mavjud emas.

## 12.1. Yaxshi bajarilgan qismlar

| Himoya | Holat |
| --- | --- |
| `FlutterSecureStorage` | Yaxshi |
| Android cleartext traffic | O‘chirilgan |
| Android backup | O‘chirilgan |
| JWT refresh serialization | Yaxshi asos |
| Owner route guard | Mavjud |
| FileProvider exported | `false` |
| APK uchun hash tekshirish imkoniyati | Mavjud |
| Session expirationda outbox saqlanishi | Yaxshi |
| Parol o‘zgartirishda current password | Mavjud |

* * *

## 🔴 SEC-01. Production server konfiguratsiyasi

**Fayllar:**

-   `app_config.dart`
-   `server_url_dialog.dart`
-   `sync_center_screen.dart:313–322`
-   `dio_client.dart`
-   `app_database.dart`

Release versiyada HTTPS talabi mavjudligi yaxshi.

Lekin production uchun faqat HTTPS bo‘lishi yetarli konfiguratsiya siyosati emas.

Server identifikatori, sessiya, token storage, DB va outbox yagona scope ichida boshqarilishi kerak.

### Tavsiya

-   Oddiy production versiyada server URL tahrirlashni olib tashlash.
-   Zarur bo‘lsa faqat administratorga tegishli boshqariladigan konfiguratsiya qilish.
-   API manzillarini tasdiqlangan konfiguratsiya orqali boshqarish.
-   Server almashganda eski sessiya va lokal scope alohida yakunlanishi.
-   Sinxronlanmagan operatsiyalar mavjud bo‘lsa server almashishni bloklash.
-   Autentifikatsiya ma’lumotlarini faqat tegishli API originiga biriktirish.
-   Serverni tekshirish vaqtida konfiguratsiyani oldindan saqlamaslik.

`ServerUrlDialog`da hozir “Ulanishni tekshirish” ham avval URLni saqlaydi. Foydalanuvchi keyinchalik “Bekor qilish”ni bosishi eski qiymatni avtomatik tiklamaydi.

Bu ham UX, ham konfiguratsiya ishonchliligi muammosi.

* * *

## 🔴 SEC-02. Release APK debug signing bilan yig‘ilishi mumkin

**Fayl:** `android/app/build.gradle.kts:45–52`

Kotlin

```
signingConfig =
    if (keystorePropertiesFile.exists()) {
        signingConfigs.getByName("release")
    } else {
        signingConfigs.getByName("debug")
    }
```

Production build uchun bunday fallback bo‘lmasligi kerak.

### Tuzatish

Release signing mavjud bo‘lmasa:

text

```
Release build failed:
Release signing configuration is missing.
```

bo‘lishi kerak.

Debug build esa o‘zining debug signing konfiguratsiyasini ishlatishda davom etadi.

Muhim: agar amaldagi APK allaqachon foydalanuvchilarga tarqatilgan bo‘lsa, imzolash sertifikati mosligini tekshirmasdan kalitni almashtirmaslik kerak. Aks holda yangilanish o‘rnatilmasligi va ilovani o‘chirish zarurati sabab lokal ma’lumot yo‘qolishi mumkin.

* * *

## 🔴 AUTH-01. Bozorlik ma’lumotlari akkauntlar orasida qolishi mumkin

**Fayl:** `shopping_list_controller.dart:80–90`

dart

```
final shoppingListControllerProvider =
    NotifierProvider<
        ShoppingListController,
        ShoppingListState>(
  ShoppingListController.new,
);
```

dart

```
ShoppingListState build() =>
    const ShoppingListState();
```

Provider:

-   `autoDispose` emas.
-   Auth statusga bog‘lanmagan.
-   User IDga bog‘lanmagan.
-   Server scopega bog‘lanmagan.

`ShoppingListScreen` ochilganda:

dart

```
if (state.response == null && !state.isLoading) {
  ...
}
```

deb tekshiriladi.

Oldingi akkauntdan response qolgan bo‘lsa, yangi userga tegishli ma’lumot yuklanmasligi mumkin.

### Tuzatish

Sessionga tegishli barcha biznes providerlar yagona session scopega bog‘lansin.

text

```
User A logout
    ↓
Dispose session providers
    ↓
Clear sensitive in-memory state
    ↓
User B login
    ↓
Create new session scope
```

Faqat SQLite va tokenlarni tozalash yetarli emas. Riverpoddagi RAM state ham mavjud.

* * *

## 🔴 AUTH-02. Majburiy logout ma’lumotni yo‘qotadi

**Fayllar:**

-   `auth_controller.dart:189–205`
-   `app_database.dart:60–72`
-   `role_shell_screen.dart:120–139`

Owner:

dart

```
logout(force: true)
```

qilganda:

dart

```
await db.clearAllTables();
```

chaqiriladi.

Bu:

-   Sinxronlanmagan sotuvlar.
-   Pending kirimlar.
-   Qaytarishlar.
-   Hisobdan chiqarishlar.
-   Qoralamalar.

o‘chirilishiga olib keladi.

### Tavsiya

Production POS ilovasida oddiy logout moliyaviy operatsiyalarni o‘chirishi mumkin emas.

Yaxshiroq model:

text

```
Logout → Session locked
Unsynced data → Protected local storage
Relogin → Resume pending operations
```

Alohida ma’lumot tozalash funksiyasi bo‘lsa, u:

-   Faqat vakolatli administratorga.
-   Ma’lumotning serverda mavjudligi tekshirilgandan keyin.
-   Aniq yo‘qotish ogohlantirishi bilan.
-   Audit yozuvi bilan.

amalga oshirilishi kerak.

* * *

## 🟠 AUTH-03. Offline sessiya cheklovlari

**Fayl:** `auth_controller.dart:89–110`

dart

```
if (accessToken != null &&
    accessToken.isNotEmpty &&
    cachedUser != null) {
  state = AuthState.authenticated(cachedUser);
}
```

Sessiya tiklashda:

-   Token muddati.
-   Oxirgi muvaffaqiyatli server tekshiruvi.
-   Offline foydalanish muddati.
-   Cached userning aktivligi.

bo‘yicha to‘liq siyosat ko‘rinmaydi.

### Tavsiya

Do‘kon internet uzilganda ishlashni davom ettira olishi kerak. Shu sababli offline ishlashni butunlay taqiqlash kerak emas.

Lekin:

text

```
Online authenticated
Offline authorized
Offline grace expired
Session revoked
Session locked
```

holatlarini ajratish kerak.

Offline grace period davomiyligi biznes xavfiga ko‘ra belgilanadi.

Owner uchun qo‘shimcha:

-   PIN yoki biometrik himoya.
-   Sensitive ma’lumotlarni yashirish.
-   Moliyaviy operatsiyalarda qayta tasdiqlash.
-   Qurilma yo‘qolganda sessiyani serverdan bekor qilish.

* * *

## 🟠 SEC-03. Sensitive ma’lumotlarning lokal saqlanishi

`FlutterSecureStorage` tokenlar uchun mavjud.

Ammo:

-   HTTP cache SharedPreferencesda;
-   tannarx SQLite ichida;
-   qoralamalar SQLite ichida;
-   mijoz telefon raqamlari cache ichida;
-   nasiya va moliyaviy ma’lumotlar JSON ichida;

saqlanishi mumkin.

Ilova-private storage yaxshi boshlang‘ich himoya, ammo alohida ilova darajasidagi DB shifrlash konfiguratsiyasi ko‘rinmaydi.

### Tavsiya

-   Sensitive maydonlarni minimallashtirish.
-   Ishonchli, qo‘llab-quvvatlanadigan shifrlangan lokal storage yechimini threat model asosida tanlash.
-   Kalitlarni Android Keystore bilan boshqarish.
-   Mijoz va moliyaviy ma’lumotlar uchun retention policy.
-   Diagnostika loglarida PII va tokenlarni yashirish.
-   Serverga yuboriladigan AI invoice rasmlari uchun maxfiylik siyosati.

* * *

## 🟠 SEC-04. Sync Center xom JSON ko‘rsatmoqda

**Fayl:** `sync_center_screen.dart:45–100`

dart

```
SelectableText(formattedPayload)
```

Bu oddiy sotuvchi uchun keraksiz va tushunarsiz.

Ma’lumot minimallashtirish nuqtayi nazaridan ham barcha payloadni ko‘rsatish to‘g‘ri emas.

### Tavsiya

Hozirgi:

JSON

```
{
  "product_id": "...",
  "input_cost": "12000.00"
}
```

o‘rniga:

text

```
Kirim saqlanmadi

Mahsulot: Sut
Miqdor: 12 dona
Sabab: Mahsulot ma’lumotlari yangilangan.

[Qayta tekshirish]
```

Texnik ma’lumotlar faqat ruxsatli diagnostika rejimida, sensitive maydonlari yashirilgan holda ko‘rsatilsin.

* * *

## 🟠 SEC-05. Ruxsatni tekshirishda xavfsiz default

**Fayl:** `receipt_line_sheet.dart:826–837`

dart

```
var isOwner = true;

try {
  ...
} catch (_) {}
```

Role o‘qishda exception bo‘lsa, UI owner sifatidagi default qiymat bilan qolishi mumkin.

Controllerda qo‘shimcha sanitization mavjud, ammo UI ham xavfsiz bo‘lishi kerak.

### Tuzatish

dart

```
final isOwner =
    ref.watch(
      authControllerProvider.select(
        (s) => s.user?.role == UserRole.owner,
      ),
    );
```

Ruxsat aniqlanmagan holatda sensitive amal yopiq bo‘lishi kerak.

Frontendda ko‘rinmasligi serverdagi ruxsat tekshiruvining o‘rnini bosa olmaydi.

* * *

## 13\. Memory leak va xotira boshqaruvi

## Baho: 6.0/10

Statik audit asosida xotirada keragidan ortiq saqlanish ehtimoli mavjud joylar aniqlandi. Haqiqiy memory leak miqdorini faqat Android profiling orqali tasdiqlash mumkin.

## 13.1. Yaxshi bajarilgan qismlar

Ko‘p ekranlarda quyidagilar to‘g‘ri ishlatilgan:

dart

```
_controller.dispose();
```

dart

```
_timer?.cancel();
```

dart

```
WidgetsBinding.instance.removeObserver(this);
```

dart

```
ref.onDispose(db.close);
```

dart

```
ref.onDispose(() {
  dio.close();
});
```

Bu yaxshi.

Ammo eng katta xavf `TextEditingController`larda emas, providerlar, katta kolleksiyalar va rasmlar bilan ishlashda.

* * *

## 🟠 MEM-01. Riverpod family providerlar xotirada yig‘ilishi

**Fayl:** `sales_controller.dart:221–233`

dart

```
final saleDetailProvider =
    StreamProvider.family<LocalSale?, String>(
  ...
);
```

dart

```
final saleItemsProvider =
    StreamProvider.family<
        List<LocalSaleItem>,
        String>(
  ...
);
```

Har xil chek IDsi yangi provider instansiyasini hosil qiladi.

`autoDispose` bo‘lmagani sababli ular ekran yopilgandan keyin ham cached state sifatida saqlanishi mumkin.

### Real vaziyat

Do‘kon egasi bir kun davomida:

text

```
100 ta chekni ko‘rdi.
```

Bu 100 ta sale detail va 100 ta sale items parametrli provider holatini hosil qilishi mumkin.

Bu albatta shuncha faol DB stream ishlaydi degani emas, lekin saqlanadigan state hajmi nazoratsiz ortishi mumkin.

### Tuzatish

dart

```
final saleDetailProvider =
    StreamProvider.autoDispose
        .family<LocalSale?, String>(
  (ref, saleId) {
    return ref
        .watch(appDatabaseProvider)
        .salesDao
        .watchSaleById(saleId);
  },
);
```

`saleItemsProvider` uchun ham xuddi shunday.

Zarur bo‘lsa chegaralangan `keepAlive` strategiyasi qo‘llanadi.

* * *

## 🟠 MEM-02. Invoice rasmlarini RAMda saqlash

**Fayllar:**

-   `invoice_review_screen.dart`
-   `standalone_stock_receipt_screen.dart`

dart

```
final bytes = await file.readAsBytes();
```

dart

```
Image.memory(_imageBytes)
```

1800 × 1800 o‘lchamli rasm dekodlangan RGBA formatida nazariy jihatdan:

text

```
1800 × 1800 × 4
≈ 12.36 MiB
```

xotira egallashi mumkin.

Bunga:

-   JPEG bytes.
-   Flutter image cache.
-   Preview.
-   Native image processing.
-   Multipart upload.

ham qo‘shilishi mumkin.

`widget.imageBytes` original rasmni ushlab turadi; `_imageBytes` boshqa rasm tanlanganda almashtiriladi. Natijada ekran ochiq turganda original va yangi rasm bir muddat birga saqlanishi mumkin.

### Yechim

-   Fayl path orqali ishlash.
-   Thumbnail uchun `cacheWidth/cacheHeight`.
-   Upload uchun stream-based multipart.
-   OCR tugagandan keyin keraksiz original bytesni chiqarish.
-   Rasm almashtirilganda eski requestni bekor qilish.
-   `ImagePicker.retrieveLostData()` orqali Android process death recovery.
-   Katta rasm va noto‘g‘ri format uchun validation.
-   Vaqtinchalik invoice fayllarini tozalash.

* * *

## 🟠 MEM-03. Katta `sync_outbox` kolleksiyasini kuzatish

**Fayl:** `sync_dao.dart:242–255`

dart

```
return select(syncOutbox).watch().map((rows) {
  ...
});
```

Bu pending va failed sonini aniqlash uchun butun jadvalni o‘qiydi.

Unda esa katta JSON payloadlar ham mavjud.

### Yechim

SQLite agregatsiyasi:

SQL

```
SELECT status, COUNT(*) AS event_count
FROM sync_outbox
GROUP BY status;
```

Natijada Dartga barcha payloadlar emas, faqat kerakli sonlar keladi.

* * *

## 🟠 MEM-04. Sync ekranida barcha eventlar birdan yaratilmoqda

**Fayl:** `sync_center_screen.dart:547–610`

dart

```
Column(
  children: events.map(...).toList(),
)
```

1000 ta pending event bo‘lsa, barcha widget konfiguratsiyalari oldindan yaratiladi va `Column` katta layout hosil qiladi.

### Tuzatish

dart

```
ListView.builder(...)
```

yoki:

dart

```
CustomScrollView(
  slivers: [
    SliverToBoxAdapter(...),
    SliverList.builder(...),
  ],
)
```

Qo‘shimcha:

-   Pagination.
-   Batch retry.
-   Qisqa event summary.
-   Tafsilot ochilgandagina payloadni yuklash.

* * *

## 🟡 MEM-05. Kotlin background thread lifecycle

**Fayl:** `MainActivity.kt:134–156`

APK hash tekshirish background threadda bajarilayotgani yaxshi.

Lekin oddiy:

Kotlin

```
Thread {
    ...
    runOnUiThread { ... }
}.start()
```

Activity hayot sikli bilan bog‘lanmagan.

Uzoq ishlaydigan vazifa Activity yopilgandan keyin ham uni vaqtincha xotirada ushlab turishi mumkin.

### Tavsiya

-   Lifecycle-aware coroutine yoki boshqariladigan executor.
-   Activity destroy bo‘lganda cancellation.
-   Callbackni active engine bilan tekshirish.
-   IO operatsiyalarini main threaddan ajratish.

* * *

## 13.2. Majburiy memory profiling rejasi

Quyidagi testlar haqiqiy Android telefonda bajarilsin.

| Test | Takrorlash |
| --- | --- |
| Chek ochish va yopish | 200 marta |
| Checkout ochish va yopish | 200 marta |
| Scanner ochish va yopish | 100 marta |
| AI invoice rasm tanlash/almashtirish | 30 marta |
| Dashboard va ombor o‘rtasida o‘tish | 100 marta |
| Login/logout | 30 marta |
| 1000 pending event bilan Sync Center | 10 marta |
| Ilovani background/foreground qilish | 100 marta |

Tekshirish vositalari:

-   Flutter DevTools Memory.
-   Dart heap snapshots.
-   Retaining paths.
-   Android Studio Memory Profiler.
-   Native memory profiling.
-   LeakCanary — Kotlin host uchun zarur bo‘lsa.

### Qabul mezonlari

-   Bir xil test sikllaridan keyin retained memory doimiy chiziqli o‘smasligi.
-   Yopilgan cheklarning providerlari cheksiz yig‘ilmasligi.
-   Scanner yopilganda kamera resursi bo‘shatilishi.
-   Eski Activity instansiyalari ushlanib qolmasligi.
-   OCR natijasidan chiqilganda rasm xotirasi qayta foydalanish uchun bo‘shashi.

* * *

## 14\. Performance auditi

## Baho: 5.0/10

## 🟠 PERF-01. POSda takroriy hisoblash

**Fayllar:**

-   `pos_controller.dart:39–77`
-   `pos_screen.dart:943–948`

Har bir cart itemda:

dart

```
final willGoNegative = posState
    .negativeStockProductIds
    .contains(item.product.id);
```

Lekin `negativeStockProductIds` getter har chaqirilganda barcha satrlarni aylanib chiqadi va yangi `Map` hamda `Set` yaratadi.

Agar barcha n ta satr qurilsa, hisoblash murakkabligi `O(n²)` gacha boradi. Lazy listda amaldagi qiymat ko‘rinayotgan satrlar soniga ham bog‘liq.

### Tuzatish

dart

```
final negativeIds =
    posState.negativeStockProductIds;
```

Buni kamida `itemBuilder` tashqarisiga chiqarish.

Yaxshiroq variant:

text

```
CartSummary
├── subtotal
├── lineCount
├── uniqueProductCount
├── negativeProductIds
├── negativeProductNames
└── quantitiesByProduct
```

Faqat savat o‘zgarganda qayta hisoblanadi.

* * *

## 🟠 PERF-02. Mahsulot qidiruvi har bir harfda ishlaydi

**Fayllar:**

-   `pos_screen.dart:468–472`
-   `product_dao.dart:92–116`
-   `product_catalog_screen.dart:440–489`

Qidiruv:

dart

```
final pattern = '%$trimmed%';
```

`LIKE '%text%'` odatda oddiy B-tree indeksining prefix qidiruv afzalligidan foydalana olmaydi.

Bundan tashqari, har bir yangi query uchun barcha pending deltalar ham qayta olinadi.

### Yechim

Matnli qidiruv uchun:

text

```
Debounce: 150–250 ms
Initial result limit: 30–50
```

Barcode uchun:

text

```
Debounce yo‘q
Exact indexed lookup
```

Qidiruv ketma-ketligi:

1.  Barcode exact match.
2.  PLU exact match.
3.  Nomi bilan boshlanishi.
4.  So‘zlar bo‘yicha qidiruv.
5.  Zarur bo‘lsa substring qidiruv.

Katta katalog uchun SQLite FTS imkoniyatini tekshirish mumkin.

### O‘zbek tili uchun muhim

Qidiruv quyidagilarni bir xil ko‘ra olishi kerak:

text

```
O‘rik
O'rik
Oʻrik
O`rik
o‘rik
```

Lotin va kirill qidiruvini biznes ehtiyojiga ko‘ra qo‘shish ham foydali.

* * *

## 🟠 PERF-03. Katalog har rebuildda filter va sort qilinmoqda

**Fayl:** `product_catalog_screen.dart:246–258,440–489`

Quyidagilar qayta hisoblanmoqda:

text

```
lowCount
negativeCount
zeroCount
filteredProducts
sort
toLowerCase()
```

Bitta tugma, qidiruv yoki stream update butun ro‘yxatni qayta hisoblatishi mumkin.

### Yechim

-   Filterlarni query qatlamiga yaqinlashtirish.
-   `CatalogFilterState`.
-   `CatalogQuery`.
-   Memoized derived provider.
-   Countlar uchun alohida agregatsiya.
-   Search normalized name.
-   Tanlangan filter bo‘yicha pagination.

Muhim: hozir Decimal SQLite `TEXT` sifatida saqlanadi. Kelajakda sonlarni SQLda saralash va hisoblashga o‘tkazganda oddiy matnli tartiblash yoki floating-point `SUM()` ishlatilmasligi kerak.

Katta hajmli aniq hisoblashlar zarur bo‘lsa fixed-scale integer modeli ko‘rib chiqilsin.

* * *

## 🟠 PERF-04. Bir xil mahsulot streamlari takrorlangan

Quyidagi ekranlar alohida providerlar yaratadi:

text

```
_dashboardProductsProvider
_catalogProductsProvider
_stockLookupProductsProvider
_negativeStockProductsProvider
_stocktakingNegativeProvider
_allProductsStreamProvider
```

Ularning ko‘pchiligi:

dart

```
productDao.watchActiveProducts()
```

chaqiradi.

Bu bir xil hisoblashni bir nechta joyda takrorlashga va stream lifecycle boshqaruvining murakkablashishiga sabab bo‘ladi.

### Yechim

dart

```
final activeProductsProvider =
    StreamProvider.autoDispose<
        List<ProductWithEffectiveStock>>(
  (ref) {
    return ref
        .watch(appDatabaseProvider)
        .productDao
        .watchActiveProducts();
  },
);
```

Keyinchalik:

text

```
negativeStockProvider
lowStockProvider
stockSummaryProvider
quickPicksProvider
```

derived providerlar orqali olinadi yoki optimallashtirilgan maxsus querylardan foydalaniladi.

* * *

## 🟠 PERF-05. Dashboard va cheklar tarixidagi eager widgetlar

Quyidagi patternlar ko‘p uchraydi:

dart

```
Column(
  children: items.map(...).toList(),
)
```

dart

```
...List.generate(...)
```

Ayniqsa:

-   `owner_dashboard_screen.dart`
-   `sales_history_screen.dart`
-   `invoice_review_screen.dart`
-   `sale_detail_screen.dart`
-   `stocktaking_screen.dart`
-   `sync_center_screen.dart`

Katta tarixiy ro‘yxatlarda bu ortiqcha widget va layout ishlarini keltirib chiqaradi.

### Yechim

`SliverList`, `ListView.builder`, virtualized grouping.

Dashboardda ko‘p bo‘limlar uchun:

text

```
TOP 5
[Barchasini ko‘rish]
```

modeli.

* * *

## 🟠 PERF-06. Kotlin DownloadManager polling main threadda

**Fayl:** `MainActivity.kt:40–54,267–284`

Kotlin

```
Handler(Looper.getMainLooper())
```

har 600 ms da:

Kotlin

```
downloadManager.query(...)
```

chaqiradi.

Bu Android main threadda IPC va IO bilan bog‘liq kechikish xavfini oshiradi.

Fallback yuklash vaqtida polling qayta boshlanish mantiqini ham bir nechta callback zanjiri paydo bo‘lmasligi uchun tekshirish kerak.

### Yechim

-   DownloadManager queryni IO dispatcherga ko‘chirish.
-   UI ko‘rinmayotganda pollingni kamaytirish yoki to‘xtatish.
-   Tugallangan yuklash uchun event-based notification.
-   Bitta polling job.
-   `STATUS_PAUSED` uchun foydalanuvchiga aniq sabab.

* * *

## 14.1. Tavsiya etilgan performance mezonlari

Bu hozirgi natijalar emas, AI agent erishishi kerak bo‘lgan boshlang‘ich maqsadlardir.

| Ko‘rsatkich | Maqsad |
| --- | --- |
| Cold start, birinchi foydali ekran | ≤ 2.5 s |
| Warm start | ≤ 1 s |
| Lokal barcode lookup p95 | ≤ 100 ms |
| Mahsulotni savatga qo‘shish p95 | ≤ 150 ms |
| Checkout lokal commit p95 | ≤ 300 ms |
| Mahsulot qidiruv natijasi p95 | ≤ 300 ms |
| 60 Hz ekran uchun frame budget | 16.67 ms |
| Janky frames | < 1% maqsad |
| Crash-free sessions | ≥ 99.9% maqsad |
| Moliyaviy dublikat | 0 |
| Tasdiqlangan sotuv yo‘qolishi | 0 |
| Sinxronizatsiyadan keyingi qoldiq tafovuti | 0 |

Test ma’lumotlari:

text

```
10 000 mahsulot
100 000 chek
500 000 chek satri
1 000 nasiya mijoz
1 000 pending event
```

Kichik do‘kon uchun bu hajmning barchasi hozir kerak bo‘lmasligi mumkin, ammo bir necha yillik foydalanish va sekin Android telefonlarni hisobga olib stress-test qilish kerak.

* * *

## 15\. Architecture auditi

## Baho: 6.0/10

Hozirgi taxminiy struktura:

text

```
lib/
├── core/
├── data/
│   ├── local/
│   └── remote/
├── features/
│   ├── auth/
│   ├── finance/
│   ├── inventory/
│   ├── pos/
│   ├── products/
│   ├── reports/
│   ├── sales/
│   ├── scanner/
│   ├── shopping_list/
│   ├── sync_center/
│   └── update/
└── sync/
```

Bu yomon emas. Feature-based ajratish mavjud.

Lekin arxitekturada qatlamlarning javobgarligi aniq ajratilmagan.

## 15.1. Juda katta ekran fayllari

| Fayl | Qator |
| --- | --- |
| `shopping_list_screen.dart` | 1 709 |
| `invoice_review_screen.dart` | 1 569 |
| `pos_screen.dart` | 1 366 |
| `owner_dashboard_screen.dart` | 1 197 |
| `product_form_screen.dart` | 1 183 |
| `standalone_stock_receipt_screen.dart` | 1 173 |
| `checkout_sheet.dart` | 1 093 |
| `product_catalog_screen.dart` | 1 058 |
| `sale_detail_screen.dart` | 1 017 |
| `debt_ledger_screen.dart` | 965 |
| `receipt_line_sheet.dart` | 961 |
| `sales_history_screen.dart` | 920 |
| `cash_and_expenses_screen.dart` | 862 |
| `stocktaking_screen.dart` | 828 |

Fayl uzunligi o‘zi bug emas. Ammo bu yerda katta fayllar ichida:

-   UI.
-   API chaqiruvlari.
-   Validation.
-   Hisob-kitob.
-   Navigation.
-   Query.
-   Lokal cache.
-   Qoralama.
-   Business qoidalar.

aralashib ketgan.

Bu ayniqsa AI agent bilan loyiha rivojlantirishda muammo: agent bitta ekranni tuzatib, boshqa ekrandagi bir xil biznes qoidasini unutishi mumkin.

* * *

## 15.2. Takrorlangan biznes mantiqlari

| Takrorlangan mantiq | Tavsiya |
| --- | --- |
| Qadoqdan donaga hisoblash | `PackageCalculator` |
| Tannarx hisoblash | `ReceiptCostCalculator` |
| Narxga ustama | `PricingService` |
| Qadoq qoldig‘i matni | `StockFormatter` |
| Sana formatlash | `BusinessDateFormatter` |
| To‘lov turi labeli | `PaymentMethodFormatter` |
| Maxsus narx yaratish | `PriceSuggestionService` |
| Tezkor mahsulot yaratish | `QuickCreateProductSheet` |
| Nasiya mijoz yaratish | `CustomerEditorSheet` |
| Negative stock hisoblash | `StockProjection` |
| Pul validation | `MoneyPolicy` |
| Internet xatolari | `FailureMapper` |

* * *

## 15.3. Tavsiya etilgan yangi arxitektura

Loyihani haddan tashqari murakkab Clean Architecturega aylantirishni tavsiya qilmayman.

Kichik do‘kon ilovasi uchun quyidagicha pragmatic architecture yetarli.

text

```
lib/
├── app/
│   ├── router/
│   ├── bootstrap/
│   └── session/
│
├── core/
│   ├── config/
│   ├── design_system/
│   ├── errors/
│   ├── network/
│   ├── security/
│   ├── money/
│   ├── time/
│   └── validation/
│
├── data/
│   ├── database/
│   ├── migrations/
│   ├── api/
│   └── repositories/
│
├── features/
│   ├── pos/
│   │   ├── domain/
│   │   │   ├── cart.dart
│   │   │   ├── sale.dart
│   │   │   ├── payment.dart
│   │   │   ├── checkout_validator.dart
│   │   │   └── discount_policy.dart
│   │   ├── application/
│   │   │   ├── pos_controller.dart
│   │   │   ├── checkout_controller.dart
│   │   │   └── complete_sale.dart
│   │   └── presentation/
│   │       ├── pos_screen.dart
│   │       ├── checkout_sheet.dart
│   │       └── widgets/
│   │           ├── cart_item_tile.dart
│   │           ├── cart_summary_bar.dart
│   │           ├── quick_products_grid.dart
│   │           ├── payment_selector.dart
│   │           └── cash_payment_form.dart
│   │
│   ├── inventory/
│   ├── finance/
│   ├── debts/
│   ├── products/
│   ├── reports/
│   └── purchases/
│
└── sync/
    ├── engine/
    ├── outbox/
    ├── retry/
    └── reconciliation/
```

### Asosiy maqsad

text

```
UI
 ↓
Controller
 ↓
Business operation
 ↓
Repository
 ↓
Local DB / Remote API
```

Hozirgi kabi:

text

```
UI → API
UI → SQLite
UI → Business calculation
UI → SyncEngine
```

bog‘lanishlarini kamaytirish.

### Muhim qoida

Funksiyalarni faqat qatorlar soni kamayishi uchun bo‘lish kerak emas. Har bir komponent bitta aniq javobgarlikka ega bo‘lishi kerak.

* * *

## 16\. UI/UX — eng muhim audit

## Umumiy baho: 6.0/10

Sizning loyihangiz uchun yaxshi UI — chiroyli ranglar, gradientlar va animatsiyalar emas.

Yaxshi UI quyidagilarni ta’minlaydi:

-   Sotuvchi navbatdagi mijozni tez xizmat bilan ta’minlashi.
-   Bir qo‘l bilan ishlash.
-   Mahsulotni tez topish.
-   Xato mahsulotni tez tuzatish.
-   To‘lov turini chalkashtirmaslik.
-   Qaytimni bir qarashda tushunish.
-   Internet uzilganini bilish, ammo savdoni davom ettirish.
-   Do‘kon egasi 5 soniyada do‘kon holatini tushunishi.

## 16.1. UI/UX bo‘yicha batafsil baholar

| Mezon | Baho |
| --- | --- |
| Ranglar uyg‘unligi | 8.0 |
| Design tokenlar | 8.0 |
| Komponentlar bir xilligi | 7.0 |
| Vizual iyerarxiya | 6.5 |
| Matn o‘qilishi | 5.5 |
| Tugmalar bosish qulayligi | 5.5 |
| Kichik ekranlarga moslashuv | 5.0 |
| Katta shriftlarga moslashuv | 4.5 |
| Accessibility | 4.5 |
| Navigatsiya | 6.0 |
| Sotuv tezligi | 7.0 |
| Checkout qulayligi | 6.0 |
| Ma’lumotning tushunarliligi | 5.0 |
| Xatolardan himoya | 4.5 |
| Xatodan tiklanish | 5.0 |
| Qoralamalar | 5.5 |
| Offline UX | 5.5 |
| Mahalliylashtirish | 6.5 |
| Kichik do‘konga moslik | 8.0 |

* * *

## 17\. Global UI muammolari

## 🟠 UX-01. Juda kichik shriftlar

Kodda quyidagi qiymatlar ko‘p uchraydi:

dart

```
fontSize: 10
fontSize: 10.5
fontSize: 10.8
fontSize: 11
fontSize: 11.5
fontSize: 12
```

Kichik do‘kon egasi yoki sotuvchi kun bo‘yi ekran bilan ishlashi mumkin.

Ayniqsa:

-   40 yoshdan katta foydalanuvchilar.
-   Yoritilishi past joylar.
-   Telefon quyosh ostida ishlatilishi.
-   Arzon ekranli telefonlar.
-   Tez savdo jarayoni.

uchun bu noqulay.

### Tavsiya etilgan typography tizimi

| Element | Tavsiya |
| --- | --- |
| Asosiy sahifa sarlavhasi | 20–22 sp |
| Bo‘lim sarlavhasi | 16–18 sp |
| Mahsulot nomi | 15–16 sp |
| Asosiy narx | 17–20 sp |
| Savat jami | 24–30 sp |
| Qaytim | 28–36 sp |
| Oddiy matn | 14–16 sp |
| Ikkilamchi matn | 12–14 sp |
| Muhim tugma | 15–17 sp |
| Navigation label | 12–13 sp |

Muhim summalar hech qachon foydalanuvchi tushunmaydigan darajada `ellipsis` yoki `scaleDown` bilan qisqartirilmasin.

* * *

## 🟠 UX-02. Touch targetlar kichik

Misollar:

dart

```
minimumSize: const Size(44, 36)
```

dart

```
minWidth: 36
minHeight: 36
```

dart

```
height: 30
```

dart

```
minimumSize: Size.zero
```

dart

```
MaterialTapTargetSize.shrinkWrap
```

Ayrim joylarda:

-   `+000`.
-   Savatdagi `+/-`.
-   Qidiruvni tozalash.
-   Bozorlik filterlari.
-   Checkbox.
-   Qaytarish tugmalari.

kichik bosish maydoniga ega.

### Tavsiya

Android uchun interaktiv maydon:

text

```
Minimal: 48 × 48 dp
Ko‘p ishlatiladigan POS tugmalari: 52–56 dp
Asosiy checkout tugmasi: 56–64 dp
```

Ikonka vizual 18–24 dp bo‘lishi mumkin, ammo uning bosiladigan maydoni kamida 48 dp bo‘lsin.

* * *

## 🟠 UX-03. Rang kontrasti

Asosiy yashil:

dart

```
Color(0xFF059669)
```

Oq matn bilan kontrasti taxminan **3.8:1**.

Oddiy matn uchun WCAG AA maqsadi 4.5:1.

Asosiy buttonlar va kichik yashil matnlarda yaxshilash talab etiladi.

### Tavsiya etilgan ranglar

dart

```
class AppColors {
  static const primary =
      Color(0xFF1E293B);

  static const action =
      Color(0xFF047857);

  static const actionPressed =
      Color(0xFF065F46);

  static const danger =
      Color(0xFFB91C1C);

  static const warningInk =
      Color(0xFF92400E);

  static const textPrimary =
      Color(0xFF0F172A);

  static const textSecondary =
      Color(0xFF475569);
}
```

Mavjud `Slate + Emerald` identifikatsiyasini saqlash mumkin. To‘liq redesign yoki yangi ranglar tizimi shart emas.

* * *

## 🟠 UX-04. Bir-birini takrorlovchi headerlar

`RoleShellScreen` global AppBar ko‘rsatadi.

Ko‘plab ichki ekranlarda esa yana:

dart

```
AppSubPageHeader(...)
```

mavjud.

Natijada foydali vertikal maydon kamayadi.

Ayniqsa:

-   Kassa.
-   Nasiya.
-   Kirim.
-   Mahsulot tahrirlash.
-   Reviziya.
-   Chek tafsiloti.

ekranlarida ikki xil sarlavha chiqishi mumkin.

### Yechim

Root ekranda:

text

```
Global AppBar
Body
BottomNavigation
```

Ichki ekranda:

text

```
← Kirim                 [Saqlash]
Body
```

Bitta header yetarli.

Foydalanuvchi ismi va roli har bir ichki ekranda ko‘rsatilishi shart emas.

* * *

## 🟠 UX-05. Logout tugmasi juda ko‘rinadigan joyda

**Fayl:** `role_shell_screen.dart:272–282`

Logout deyarli har bir sahifada AppBarning yuqori o‘ng burchagida mavjud.

Sotuvchi kuniga yuzlab marta savdo qilishi mumkin, lekin logoutni kam ishlatadi.

Kam ishlatiladigan va ma’lumotlar bilan bog‘liq xavfi yuqori amal doimiy ko‘rinib turmasligi kerak.

### Tavsiya

text

```
AppBar:
[Sahifa nomi]      [Sync] [Avatar]
```

Avatar bosilganda:

text

```
Mening hisobim
Ekranni qulflash
Smenani yakunlash
Sozlamalar
Tizimdan chiqish
```

* * *

## 🟡 UX-06. Terminologiya bir xil emas

Hozir:

text

```
Postavshik
Srok
Spisaniya
Vozvrat
Opening
Nostabil
Bozorlik
Xarid rejasi
```

Bir necha til va terminologiya aralashgan.

O‘zbekistondagi do‘konlar uchun keng tarqalgan ruscha atamalarni birdan olib tashlash ham har doim foydali emas.

Yaxshi variant:

| Hozirgi | Tavsiya |
| --- | --- |
| Postavshik | Yetkazib beruvchi |
| Srok | Yaroqlilik muddati |
| Spisaniya | Hisobdan chiqarish |
| Vozvrat | Qaytarish |
| Opening | Boshlang‘ich naqd pul |
| Nostabil | Aloqa beqaror |
| Sync | Sinxronlash |
| Bozorlik / Xarid rejasi | Bitta nom — Bozorlik |
| Chekni yopish | Sotuvni yakunlash |
| Ming qo‘shish | ×1000 yoki 000 |

Barcha matnlar yagona localization tizimiga ko‘chirilsin.

`MaterialApp.router`da Flutterning lokalizatsiya delegatlari ham sozlanishi kerak, aks holda date picker yoki standart komponentlar boshqa tilda chiqishi mumkin.

* * *

## 18\. Ideal sotuvchi interfeysi

## 18.1. Tavsiya etilgan POS ekran

text

```
┌──────────────────────────────────┐
│ Sotuv                   ☁  ②  👤 │
├──────────────────────────────────┤
│ 🔍 Tovar yoki kod...       [▦]   │
├──────────────────────────────────┤
│ [Non] [Sut] [Cola] [Suv]  →     │
├──────────────────────────────────┤
│                                  │
│ SAVAT • 4 xil                    │
│                                  │
│ Coca-Cola 1.5L                   │
│ 2 × 14 000              28 000   │
│               [ − ]  2  [ + ]    │
│ ───────────────────────────────  │
│ Non                              │
│ 3 × 4 000               12 000   │
│               [ − ]  3  [ + ]    │
│ ───────────────────────────────  │
│ Guruch                           │
│ 0.850 kg × 20 000       17 000   │
│                   [Tahrirlash]   │
│                                  │
├──────────────────────────────────┤
│ [Savatni kutishga olish]         │
├──────────────────────────────────┤
│ JAMI                             │
│ 57 000 so‘m          [ TO‘LOV ]  │
├──────────────────────────────────┤
│ Sotuv   Ombor   Cheklar  Nasiya  │
└──────────────────────────────────┘
```

## 18.2. Asosiy o‘zgarishlar

-   Har bir mahsulotni juda katta card qilish shart emas.
-   Savatga ko‘proq mahsulot sig‘ishi kerak.
-   Mahsulot nomi, miqdori va jami narxi aniq ajralsin.
-   Eng oxirgi skanerlangan mahsulot qisqa muddat highlight qilinsin.
-   Savatdagi o‘chirilgan mahsulotni qayta tiklash imkoniyati.
-   Scanner ochilganda quick pick va boshqa ikkilamchi bloklar ixchamlashsin.
-   Keyboard ochilganda kamera uchun ajratilgan joy kamaytirilsin yoki kamera vaqtincha yopilsin.

Hozirgi scanner:

dart

```
height: 196
```

ustiga payment/price mode, search, quick picks, held carts, cart header, total bar va bottom navigation qo‘shilganda kichik telefonlarda savat uchun juda kam joy qoladi.

`LayoutBuilder` bilan mavjud balandlikka qarab moslashish kerak.

* * *

## 19\. Checkout — to‘lov oynasining tavsiya etilgan dizayni

Hozirgi checkout fayli 1093 qator.

Bitta bottom sheet ichida:

-   To‘lov turi.
-   Naqd pul.
-   Nasiya.
-   Yangi mijoz.
-   Aralash to‘lov.
-   Chegirma.
-   Yaxlitlash.
-   Qoralama.
-   Qaytim.

mavjud.

Bu kichik ekranlar uchun ortiqcha murakkab.

## 19.1. Naqd to‘lov

text

```
┌────────────────────────────────┐
│ To‘lov                    [×]  │
│                                │
│             JAMI               │
│          87 500 so‘m           │
│                                │
│ [Naqd] [Karta]                 │
│ [Nasiya] [Aralash]             │
│                                │
│ Mijoz bergan pul               │
│ ┌────────────────────────────┐ │
│ │ 100 000              000   │ │
│ └────────────────────────────┘ │
│                                │
│ [Aniq] [90 000] [100 000]      │
│                                │
│ QAYTIM                         │
│          12 500 so‘m           │
│                                │
│ + Chegirma                     │
├────────────────────────────────┤
│       SOTUVNI YAKUNLASH        │
└────────────────────────────────┘
```

### Eng muhim UX qoidalari

-   Qaytim sotuvchi uchun birinchi darajali ma’lumot.
-   Checkout tugmasi scrollning oxirida yo‘qolib qolmasin.
-   Keyboard ochilganda asosiy action ko‘rinib tursin.
-   To‘lov turi o‘zgarsa unga tegishli bo‘lmagan ma’lumotlar yuborilmasin.
-   Chegirma default holatda yopiq bo‘lishi mumkin.
-   Naqd pul bo‘sh bo‘lsa “Aniq summa olindi” kabi aniq action bo‘lsin.

## 19.2. Sotuvdan keyingi ekran

Hozir qaytim SnackBarda faqat bir necha soniya ko‘rsatiladi.

Bu muhim moliyaviy ma’lumot uchun yetarli emas.

### Yaxshiroq variant

text

```
✓ Sotuv saqlandi

Jami:       87 500 so‘m
Olindi:    100 000 so‘m

QAYTIM
12 500 so‘m

[Chek]        [Yangi sotuv]
```

Bu majburiy modal bo‘lishi shart emas. Keyingi mahsulot skanerlanganda avtomatik yo‘qoladigan ixcham persistent panel ham bo‘lishi mumkin.

* * *

## 20\. Scanner UX auditi

## Baho: 6.5/10

### 🟠 SCAN-01. Cooldown takroriy qo‘shishni to‘liq hal qilmaydi

**Fayl:** `barcode_debouncer.dart`

dart

```
Duration(milliseconds: 1500)
```

Sotuvchi bir xil mahsulotni kamera oldida 4–5 soniya ushlab tursa, kod qayta aniqlanishi va cooldown tugagach yana qabul qilinishi mumkin.

Boshqa tomondan, bir xil mahsulotning ikkita donasini tez skanerlaganda ikkinchi skan e’tiborsiz qolishi mumkin.

### Tavsiya

Faqat vaqtga emas, barcode ko‘rinish holatiga asoslangan model:

text

```
Detected
   ↓
Accepted
   ↓
Locked while visible
   ↓
Code left camera frame
   ↓
Ready for next scan
```

Buning amaliy bajarilishi scanner kutubxonasining frame va detection imkoniyatlari bilan tekshirilsin.

Qo‘shimcha:

text

```
[+1 yana qo‘shish]
```

tugmasi foydali.

### 🟠 SCAN-02. Scanner mahsulot topilmasdan oldin muvaffaqiyat feedback beradi

`android_camera_scanner.dart:121–125`:

dart

```
HapticFeedback.mediumImpact();
_triggerFlash();
widget.onCodeDetected(code);
```

Yashil flash mahsulot bazada mavjudligi aniqlanishidan oldin chiqadi.

Keyin POS yana haptic beradi.

Natijada:

-   Muvaffaqiyatli skanda ikki marta vibratsiya.
-   Topilmagan mahsulotda ham muvaffaqiyatga o‘xshash signal.

### Tavsiya

| Holat | Signal |
| --- | --- |
| Kod o‘qildi | Neytral feedback |
| Mahsulot topildi va qo‘shildi | Yashil + bitta vibratsiya |
| Mahsulot topilmadi | Qizil + boshqacha signal |
| Takroriy kod | Qo‘shmaslik, yengil indication |
| Narx tekshirish | Alohida neytral signal |

### 🟠 SCAN-03. Scanner modal oynalar ochilganda to‘liq boshqarilmaydi

`_scannerPaused` callbackni e’tiborsiz qoldirish uchun ishlatiladi.

Lekin bu har doim kameraning jismonan to‘xtaganini anglatmaydi.

Ayrim dialoglar, masalan dona miqdorini o‘zgartirish yoki savatni tozalash, scanner pause bilan yagona boshqaruvga ega emas.

### Tavsiya

Scanner faqat quyidagi barcha shartlarda aktiv bo‘lsin:

text

```
App resumed
AND
POS visible
AND
Scanner expanded
AND
No blocking modal
AND
Not checking out
AND
Camera permission granted
```

Kamera uchun bitta lifecycle coordinator ishlatish kerak.

### 🟡 SCAN-04. QR validation bir xil emas

`BarcodePayload` oddiy barcode uchun uzunlik va formatni tekshiradi.

QR rejimi yoqilganda esa birinchi bo‘sh bo‘lmagan raw qiymat qaytarilishi mumkin.

QR uchun ham alohida mahsulot identifikatorlari siyosati, maksimal uzunlik va foydalanuvchiga tushunarli validation bo‘lsin.

* * *

## 21\. Do‘kon egasi Dashboard UX auditi

## Baho: 5.5/10

Dashboardda juda ko‘p yaxshi ma’lumot bor. Lekin ular bir ekranda ustuvorlik bo‘yicha to‘liq ajratilmagan.

Hozirgi dashboard taxminan quyidagilardan iborat:

-   Davr tanlash.
-   Moliyaviy karta.
-   Insights.
-   Kirim.
-   Reviziya.
-   Xarid rejasi.
-   Cheklar.
-   Nasiya.
-   Kassa.
-   Srok/Qarz.
-   Xodimlar.
-   Nasiya summasi.
-   Yetkazib beruvchi qarzi.
-   Xarajat.
-   Yaroqlilik muddati.
-   Ombor holati.
-   Chart.
-   Kategoriyalar.
-   To‘lov turlari.
-   Manfiy qoldiqlar.
-   Sotuvchilar faoliyati.
-   TOP-10 mahsulot.
-   Sotilmayotgan tovarlar.

Bu kichik do‘kon uchun ma’lumotlar jihatidan yaxshi, ammo bosh ekran uchun ko‘p.

## 21.1. Do‘kon egasining asosiy savollari

Egasi ilovani ochganda quyidagilarni bilishi kerak:

1.  Bugun qancha sotdim?
2.  Qancha sof foyda qildim?
3.  Qancha xarajat qildim?
4.  Kassada qancha pul bo‘lishi kerak?
5.  Mijozlar qancha qarzdor?
6.  Men yetkazib beruvchilarga qancha qarzdorman?
7.  Qaysi mahsulotlar tugayapti?
8.  Qanday muammoni bugun hal qilishim kerak?

Qolgan barcha tahlillar secondary drill-down bo‘lishi mumkin.

## 21.2. Tavsiya etilgan dashboard

text

```
┌──────────────────────────────────┐
│ Smart Ombor             ☁   👤   │
│ Bugun • 14:32 da yangilandi      │
├──────────────────────────────────┤
│ [Bugun] [Kecha] [7 kun] [Oy]    │
├──────────────────────────────────┤
│                                  │
│ SOF FOYDA                        │
│ 1 245 000 so‘m        ↑ 12.4%    │
│                                  │
│ Sotuv             8 450 000      │
│ Tannarx           6 780 000      │
│ Xarajat             425 000      │
│                                  │
│ 126 chek • O‘rtacha 67 063       │
├──────────────────────────────────┤
│ Naqd              Karta          │
│ 4 250 000         3 200 000      │
│                                  │
│ Nasiyaga sotildi                 │
│ 1 000 000 so‘m                   │
├──────────────────────────────────┤
│ BUGUN E’TIBOR KERAK              │
│                                  │
│ 🔴 3 ta manfiy qoldiq        >   │
│ 🟠 12 ta tugayotgan tovar    >   │
│ 🟠 5 ta muddati yaqin        >   │
│ 🔴 2 ta yuborilmagan amal    >   │
├──────────────────────────────────┤
│ [Kirim]     [Xarajat]            │
│ [Nasiya]    [Kassa yopish]       │
├──────────────────────────────────┤
│ Savdo dinamikasi                 │
│       ▃  ▅  ▂  ▇  ▆  ▄  █        │
│                                  │
│ [Batafsil hisobotlar →]          │
└──────────────────────────────────┘
```

### Muhim o‘zgarishlar

-   Dashboardni qisqartirish.
-   Xodimlarni sozlamalarga ko‘chirish.
-   TOP-10 va kategoriya tahlilini hisobot bo‘limiga o‘tkazish.
-   Muammolarni bitta “E’tibor kerak” blokiga birlashtirish.
-   Hozirgi qarz va ma’lum davr savdosini farqlash.
-   Oflayn ma’lumotning sanasini aniq ko‘rsatish.

* * *

## 21.3. Dashboarddagi qo‘shimcha buglar

### REP-01. Ixtiyoriy davr cheklar ekraniga uzatilmaydi

**Fayl:** `owner_dashboard_screen.dart:579–582`

dart

```
'/sales?payment=${e.key}&period=${_period.name}'
```

Foydalanuvchi 1–15 iyun oralig‘ini tanlagan bo‘lsa, route faqat `period=custom` uzatadi.

Aniq `from` va `to` qiymatlari yo‘q.

Cheklar ekrani bugungi sana yoki avvalgi custom range bilan ishlashi mumkin.

**Yechim:** routega `dateFrom` va `dateTo` uzatish.

### REP-02. Sana hisoblash bir xil emas

Dashboard:

dart

```
DateTime.now().toUtc().add(
  const Duration(hours: 5),
);
```

Sales history:

dart

```
DateTime.now();
```

Chek:

dart

```
soldAt.toLocal();
```

Telefon vaqt zonasi o‘zgarsa, bir xil operatsiya turli kunlarga tushishi mumkin.

Yagona `BusinessClock` va `Asia/Tashkent` biznes vaqt zonasi ishlatilsin.

### REP-03. Manfiy foyda grafikda noto‘g‘ri ifodalanadi

`analytics_charts.dart`:

dart

```
pt.profit > Decimal.zero
    ? ...
    : 0.0;
```

Zarar grafikda nol balandlikka tushadi.

Matnda zarar ko‘rinishi mumkin, lekin grafikda zarar va nol foyda ajratilmaydi.

**Yechim:**

-   Zero baseline.
-   Musbat ustun.
-   Manfiy ustun.
-   Rangdan tashqari minus belgisi.
-   TalkBack uchun har bir nuqta tavsifi.

### REP-04. TOP-10 saralash haqiqiy TOP-10 bo‘lmasligi mumkin

`_sortedTopProducts` serverdan kelgan 10 ta mahsulotni qayta saralaydi.

Agar server faqat tushum bo‘yicha TOP-10 qaytarsa, foyda bo‘yicha qayta saralash butun katalogdagi eng foydali 10 ta mahsulotni bermaydi.

Backend quyidagilarni qo‘llashi kerak:

text

```
sort=revenue
sort=profit
sort=quantity
```

### REP-05. Ombor qiymati to‘liq bo‘lmasligi mumkin

Tannarxi mavjud bo‘lmagan yoki nol bo‘lgan mahsulotlar umumiy qiymat hisobiga qo‘shilmaydi.

UI quyidagicha bo‘lishi kerak:

text

```
Ombor qiymati: 28 500 000 so‘m

Tannarxi mavjud: 425/450 mahsulot
25 ta mahsulot hisobga olinmagan.
```

* * *

## 22\. Bozorlik funksiyasi tahlili

## G‘oya: 9.0/10

## Hozirgi implementatsiya: 6.0/10

Bu loyihaning bozorda ajralib turishi mumkin bo‘lgan eng foydali funksiyalaridan biri.

Ayniqsa:

-   3, 7, 14 kunlik reja.
-   Byudjet.
-   Shoshilinch mahsulotlar.
-   Tavsiya qilingan miqdor.
-   Olindi statusi.
-   Kirimga aylantirish.

juda yaxshi g‘oya.

Biroq bozorlikni yanada sodda va ishonchli qilish mumkin.

### SHOP-01. Belgilangan mahsulotlar process deathda yo‘qoladi

`pickedItems` controller state ichida saqlanadi.

Bozorda foydalanuvchi ilovani bir necha soat ishlatadi. Telegram, telefon qo‘ng‘irog‘i, bank ilovasi va kamera o‘rtasida almashadi.

Android ilovani yopsa, belgilangan mahsulotlar yo‘qolishi mumkin.

**Yechim:** `ShoppingSession`ni SQLitega saqlash.

### SHOP-02. Filtrda ko‘rinmayotgan mahsulotlar kirimga qo‘shilishi

`visiblePickedCount` va `pickedCount` farq qiladi.

`convertPickedToReceipt()` barcha saqlangan `pickedItems`ni birlashtiradi.

Davr yoki filter o‘zgartirilganda ayrim oldingi tanlangan mahsulotlar joriy ro‘yxatda ko‘rinmay qolishi, lekin kirimga yuborilishi mumkin.

**Yechim:** yakuniy confirmationda barcha kirim satrlarini ko‘rsatish.

### SHOP-03. Nusxalangan ro‘yxat va summa mos emas

dart

```
final targets =
    remaining.isNotEmpty
        ? remaining
        : resp.items;
```

Faqat qolganlar nusxalansa ham:

dart

```
resp.totalPackageBudget
```

to‘liq ro‘yxat byudjeti sifatida yoziladi.

Barcha mahsulot olingan bo‘lsa esa yana barcha mahsulotlar nusxalanadi.

### Tavsiya

text

```
Nimani nusxalash kerak?

○ Qolgan mahsulotlar
○ Olingan mahsulotlar
○ Barcha mahsulotlar
```

Har bir tanlovga mos summa hisoblanishi kerak.

### SHOP-04. Byudjet foydalanuvchiga yetarlicha tushunarli emas

text

```
≈ 1.8 mln / 2 mln
```

foydali, lekin foydalanuvchiga real xarid davomida yana qancha pul qolganini bilish muhimroq.

### Yangi UX

text

```
Bozorlik • 7 kun

Byudjet:        2 000 000
Sarflandi:      1 350 000
Qoldi:            650 000

████████████░░░░░

12 / 20 mahsulot olindi
```

Mahsulot kartasi:

text

```
Shakar
Qoldiq: 3 kg • 1 kunga yetadi

Olish kerak: 1 qop (25 kg)
Taxminiy narx: 325 000 so‘m

[Olindi]
```

ABC klassifikatsiyasi backendda ishlashi mumkin, ammo oddiy foydalanuvchi uchun `A`, `B`, `C` harflarini asosiy kartada ko‘rsatish shart emas.

* * *

## 23\. AI invoice funksiyasi auditi

## G‘oya: 8.5/10

## Implementatsiya: 5.5/10

OCR funksiyasi foydali. Lekin AI tomonidan o‘qilgan narx yoki miqdor pulga ta’sir qilgani uchun oddiy “Mos” belgisi yetarli emas.

### Kamchiliklar

-   Low confidence satr avtomatik included.
-   OCRdan kelgan noto‘g‘ri pul qiymati `0` ga aylanishi mumkin.
-   Hujjat summasi farq qilsa faqat ogohlantirish.
-   Rasm almashganda mavjud tahrirlar yo‘qolishi mumkin.
-   OCR tugagunga qadar process death recovery yetarli emas.
-   Oldindan mavjud kirim bilan birlashtirish mantiqi ishonchsiz.
-   Bir xil hujjat qayta skanerlanganini aniqlash mexanizmi ko‘rinmaydi.
-   Bir mahsulot boshqasiga qayta bog‘langanda oldingi qadoq override yoki yangi sotuv narxi saqlanib qolishi mumkin.
-   `401` refreshdan so‘ng multipart so‘rovni qayta ishlatish xavfi mavjud; yangi `FormData` va `MultipartFile` yaratish strategiyasi test qilinsin.

### To‘g‘ri AI oqimi

text

```
Rasm olish
    ↓
Rasm sifatini tekshirish
    ↓
OCR
    ↓
Mahsulotlarni aniqlash
    ↓
Shubhali satrlarni ajratish
    ↓
Miqdor va narxlarni tekshirish
    ↓
Jami summani solishtirish
    ↓
Kirim ro‘yxatiga qo‘shish
    ↓
To‘lov holatini tanlash
    ↓
Tasdiqlash
```

### Tavsiya etilgan UI

text

```
Yuk xati tekshiruvi

✓ 18 ta tovar aniqlandi
⚠ 2 ta shubhali satr (tekshirish kerak)
✕ 1 ta mahsulot katalogda topilmadi

Hujjatdagi jami:   4 250 000 so‘m
Hisoblangan jami:  4 235 000 so‘m
Farq:                 15 000 so‘m

[Shubhalilarni ko‘rish]
[Kirim ro‘yxatiga qo‘shish]
```

### AI invoice audit ID jadvali

| ID | Muammo | Daraja | Dalil | Asosiy fayl / yechim |
| --- | --- | --- | --- | --- |
| AI-01 | Low-confidence OCR satrlari avtomatik `included` bo‘lib kirimga qo‘shiladi | 🟠 P1 | \[KOD\] | `invoice_review_screen.dart`, `invoice_review_models.dart` — shubhali satrlar foydalanuvchi tasdiqlamaguncha `included = false` bo‘lsin |
| AI-02 | OCRdan kelgan noto‘g‘ri yoki bo‘sh narx/miqdor jim `0` ga aylanishi mumkin | 🟠 P1 | \[KOD\] | `invoice_review_models.dart`, `inventory_api.dart` — strict parsing va qizil field validatsiyasi |
| AI-03 | Satr boshqa mahsulotga qayta bog‘langanda eski `packageQtyOverride` va `newSellingPrice` saqlanib qoladi | 🟠 P1 | \[KOD\] | `invoice_review_screen.dart` — mahsulot qayta tanlanganda bog‘liq override qiymatlarni tozalash |
| AI-04 | `401` token refreshdan keyin multipart so‘rov (`FormData`/`MultipartFile`) qayta ishlatilishi xavfi | 🟠 P1 | \[KOD\] | `dio_client.dart`, `inventory_api.dart` — Dio stream bir martalik bo‘lgani uchun refresh retry paytida `FormData` factory orqali yangi nusxa yaratish |
| AI-05 | Rasm bytes RAMda saqlanishi, process death recovery va dublikat hujjat nazorati yo‘q | 🟡 P2 | \[KOD\] + \[UX\] | `invoice_review_screen.dart`, `standalone_stock_receipt_screen.dart` — fayl yo‘li orqali ishlash, `ImagePicker.retrieveLostData()`, yetkazib beruvchi + sana + jami summa bo‘yicha dublikat ogohlantirishi |

* * *

## 24\. Ilova yangilanishi va Android Native qatlami auditi

## Baho: 5.5/10

Ilovada ichki Android APK yangilanish mexanizmi (`DownloadManager` + `FileProvider` + SHA-256 tekshiruv) mavjudligi yaxshi muhandislik qarori. Lekin savdo jarayoniga aralashmaslik va Android lifecycle xavfsizligi bo‘yicha bir qancha muhim kamchiliklar bor.

| ID | Muammo | Daraja | Dalil | Asosiy fayl |
| --- | --- | --- | --- | --- |
| UPD-01 | Har `resumed` da yangilanish dialogi majburiy ochilib, savdo jarayonini uzadi | 🟠 P1 | \[KOD\] + \[UX\] | `app.dart:57–63,79–93`, `update_controller.dart:131–139,369–374`, `update_dialog.dart:231–236` |
| UPD-02 | `UpdateState` default versiyasi eski qiymatda qotib qolgan (`1.2.7`) | 🟠 P1 | \[KOD\] | `update_controller.dart:23–24` |
| UPD-03 | `MainActivity.kt` da main thread `DownloadManager` polling, nazoratsiz `Thread` va `STATUS_PAUSED` sababi yo‘qligi | 🟠 P1 | \[KOD\] | `MainActivity.kt:40–54,134–156,330–332` |
| UPD-04 | `PackageReplacedReceiver.kt` Android 10+ BAL chekloviga uchrashi mumkin | 🟡 P2 | \[KOD\] | `PackageReplacedReceiver.kt:12–25` |

### 🟠 UPD-01. Yangilanish dialogi savdo jarayoniga aralashishi

`app.dart` har `AppLifecycleState.resumed` da `checkForUpdate(silent: true, forcePrompt: true)` chaqiradi. Bu `dismissedForSession` bayrog‘ini bekor qiladi va `PopScope(canPop: false)` bilan yopilmaydigan modal oynani ochadi.

Sotuvchi mijozga chek urayotganda (faol savat, checkout yoki kamera skaneri ochiq paytda) Telegram yoki kalkulyatorga o‘tib qaytsa, savdo jarayoni darhol to‘sib qo‘yiladi.

**Yechim:**
- `forceUpdate == false` bo‘lsa sessiya davomida qayta bezovta qilmaslik (yoki 6–12 soatlik cooldown).
- Faol savat, checkout yoki skaner ochiq paytda modal o‘rniga non-blocking banner/badge ko‘rsatish.
- Modal dialog faqat idle holatda yoki foydalanuvchi bannerni bosganda ochilishi.

### 🟠 UPD-02. Hardcoded eski versiya qiymatlari

`update_controller.dart:23–24` da default sifatida:

- `installedVersionName = '1.2.7'`
- `installedVersionCode = 2026121601`

ko‘rsatilgan, vaholanki `pubspec.yaml` da joriy versiya `1.2.8+2026121801`.

**Yechim:** real `getAppInfo()` javobi kelguncha hardcoded eski raqamni ko‘rsatmaslik (`nullable` / bo‘sh default qiymat ishlatish).

### 🟠 UPD-03. Android native download va hash tekshiruv lifecycle

- `DownloadManager` query main threaddagi `Handler` orqali har 600 ms da chaqirilmoqda (`PERF-06`).
- `computeFileSha256` oddiy `Thread` bilan ishlaydi va Activity yopilganda bekor qilinmaydi (`MEM-05`).
- `STATUS_PAUSED` holatida `COLUMN_REASON` tahlil qilinmaydi — foydalanuvchi nega yuklash to‘xtaganini (Wi-Fi kutilmoqda, navbatda, tarmoq uzilgan) bilmaydi.

**Yechim:** `ExecutorService` yoki lifecycle-aware coroutine, `onDestroy` da bekor qilish, bitta polling job va `STATUS_PAUSED` uchun aniq o‘zbekcha sabab xabarlari.

### 🟡 UPD-04. Yangilanishdan keyin ilovani qayta ochish (BAL)

`PackageReplacedReceiver.kt` ichidagi `startActivity` Android 10+ da Background Activity Launch (BAL) cheklovlari sabab ko‘p qurilmalarda bloklanadi.

**Yechim:** xavfsiz silent fallbackni saqlab, zarur bo‘lsa foydalanuvchiga "Smart Ombor yangilandi — ochish uchun bosing" bildirishnomasini ko‘rsatish strategiyasini rejalashtirish.

* * *

## 25\. Mahsulot katalogi, Yaroqlilik muddati, Xodimlar va Lokalizatsiya auditi

## Baho: 6.0/10

| ID | Muammo | Daraja | Dalil | Asosiy fayl |
| --- | --- | --- | --- | --- |
| CAT-01 | `product_form_screen.dart` da `initialStock` yaratilganda `syncNow()` race condition va haddan tashqari katta forma | 🟠 P1 | \[KOD\] | `product_form_screen.dart` |
| CAT-02 | Yetkazib beruvchi qarzlari va yaroqlilik ekranida ruscha atamalar (`Srok`, `Postavshik`), to‘lovda idempotency yo‘qligi va write-off oqimining yo‘qligi | 🟠 P1 | \[KOD\] + \[UX\] | `supplier_debts_and_expiry_screen.dart` |
| CAT-03 | Xodim bloklanganda tokenlarni darhol bekor qilish backend bilan tasdiqlanmagan; xodimlar bo‘limi dashboarddan sozlamalarga ko‘chirilishi kerak | 🟡 P2 | \[KOD\] + \[KONTRAKT\] | `users_management_screen.dart` |
| L10N-01 | `MaterialApp.router` da `localizationsDelegates` va `supportedLocales` sozlanmagan | 🟠 P1 | \[KOD\] + \[UX\] | `app.dart:96–102` |

### 🟠 CAT-01. Mahsulot yaratish va boshlang‘ich qoldiq oqimi

`product_form_screen.dart` 1183 qatorli fayl bo‘lib, uning ichida UI, forma validatsiyasi, qadoq konvertatsiyasi, qoralama va boshlang‘ich kirim mantiqlari aralashgan. Yangi mahsulot + `initialStock` yaratilganda `await syncNow()` chaqirilishi `SYNC-04` tufayli race condition keltirib chiqarishi mumkin.

**Yechim:** `waitUntilIdle()`/`waitForEvent()` semantikasiga o‘tish va qadoq/tannarx hisobini yagona domain servisga chiqarish.

### 🟠 CAT-02. Yaroqlilik muddati va yetkazib beruvchi qarzlari

`supplier_debts_and_expiry_screen.dart` da:
- Sarlavha va tablarda ruscha atamalar (`Srok`, `Postavshik`) ishlatilgan.
- Yetkazib beruvchiga to‘lovda idempotency kaliti mavjud emas (`FIN-05`).
- Muddati o‘tgan partiyani bir bosishda hisobdan chiqarish (write-off) oqimi mavjud emas.

**Yechim:** yagona o‘zbekcha terminologiya ("Yaroqlilik muddati", "Yetkazib beruvchi qarzlari"), idempotent to‘lov kaliti va tezkor write-off yo‘li.

### 🟡 CAT-03. Xodimlarni boshqarish va sessiya xavfsizligi

`users_management_screen.dart` orqali sotuvchi bloklanganda uning amaldagi `access`/`refresh` tokenlari serverda darhol bekor qilinishi backend bilan tasdiqlanishi kerak (`[KONTRAKT]`). UI jihatidan esa xodimlar boshqaruvi dashboard asosiy ekranidan sozlamalar bo‘limiga ko‘chirilishi lozim.

### 🟠 L10N-01. Global Flutter lokalizatsiyasi

`app.dart:96–102` dagi `MaterialApp.router` da `localizationsDelegates` va `supportedLocales` ko‘rsatilmagan. Shu sababli `DatePicker`, matn tanlash menyulari va standart Material komponentlari ingliz tilida chiqadi.

**Yechim:** `flutter_localizations` delegatlari va tegishli `Locale` konfiguratsiyasini qo‘shish hamda sanalarni `BusinessDateFormatter` orqali formatlash.

* * *

## 26\. Testlash, sifat nazorati va release tayyorlik strategiyasi

Loyihadagi har bir tuzatish quyidagi avtomatlashtirilgan test qatlamlari bilan tasdiqlanishi shart:

### 26.1. Majburiy test qatlamlari

| Qatlam | Asosiy test ssenariylari |
| --- | --- |
| Domain / Unit | `Decimal` exact arifmetika, `RefundCalculator` (proporsional chegirma taqsimoti), `ReceiptCostCalculator` (`dona ↔ qadoq`, nolga bo‘lish himoyasi), `CheckoutValidator`, `QuantityPolicy`, `BusinessClock` (`Asia/Tashkent`) |
| Database (Drift `NativeDatabase.memory()`) | Optimistik qoldiq proyeksiyasi, `failed → retry` da delta tiklanishi, `local_sale_payments` (`SUM == total`), `local_carts`, `http_cache`, qaytishlar (`local_returns`) |
| SyncEngine | Push-before-Pull tartibi, `awaiting_pull` holati, `waitUntilIdle()` va `waitForEvent()`, batch javob yaxlitligi, bo‘sh snapshotdan himoya, backoff + jitter |
| Widget & RBAC | `owner` vs `cashier` ko‘rinuvchanligi, `logout` da session isolation (`AUTH-01`/`AUTH-02`), faol savat paytida update dialog bloklanishi (`UPD-01`), `FIN-01` sof foyda / yalpi foyda ajratilishi |

### 26.2. Har bir bosqich uchun majburiy tekshiruv (gate)

1. `dart run build_runner build --delete-conflicting-outputs` — Drift jadvallari yoki generatsiya qilingan fayllar o‘zgarganda.
2. `flutter analyze` — **0 ta xato, 0 ta ogohlantirish**.
3. `flutter test` — **100% muvaffaqiyatli**.

### 26.3. Backend kontrakt xavfsizligi qoidasi

`[KONTRAKT]` belgisi qo‘yilgan bandlarda backend API yangilanmaguncha breaking JSON maydonlarini production so‘rovlariga qo‘shmaslik kerak. Bunday holatlarda avval klient tarafda to‘liq model, lokal saqlash, validatsiya, testlar va backward-compatible adapter tayyorlanadi.

* * *

## 27\. Bosqichma-bosqich bajarish yo‘l xaritasi va yakuniy xulosa

| Bosqich | Asosiy maqsad | Audit ID lar | Kutilgan ta’sir |
| --- | --- | --- | --- |
| **Phase 0** | Audit xulosasini yakunlash va Master rejani tuzish | Hujjatlashtirish | Yagona yo‘l xaritasi |
| **Phase 1** | Moliyaviy aniqlik va hisobot invariantlari | `FIN-01`, `FIN-03`, `FIN-04`, `FIN-06`, `FIN-07`, `REP-01`..`REP-05` | Moliyaviy baho 4.0 → 7.5+ |
| **Phase 2** | Offline-first Sync Engine va optimistik qoldiq yaxlitligi | `SYNC-01`..`SYNC-07` | Sync baho 5.0 → 8.5+ |
| **Phase 3** | Offline cache, session isolation va xavfsizlik | `CACHE-01`..`CACHE-04`, `AUTH-01`..`AUTH-03`, `SEC-01`..`SEC-05` | Security/Cache 4.0 → 8.0+ |
| **Phase 4** | POS, checkout, aralash to‘lov va savat barqarorligi | `POS-01`..`POS-09`, `FIN-02` | POS 6.5 → 8.5+ |
| **Phase 5** | Ombor, kirim, AI yuk xati, bozorlik va reviziya | `INV-01`..`INV-09`, `AI-01`..`AI-05`, `SHOP-01`..`SHOP-04`, `CAT-01` | Ombor/AI 5.5 → 8.5+ |
| **Phase 6** | Kassa, xarajatlar, nasiya daftari va yetkazib beruvchilar | `CASH-01`..`CASH-03`, `FIN-05`, `DEBT-01`..`DEBT-10`, `CAT-02`, `CAT-03` | Kassa/Nasiya 5.0 → 8.5+ |
| **Phase 7** | Memory, performance, scanner va Android native update | `MEM-01`..`MEM-05`, `PERF-01`..`PERF-06`, `SCAN-01`..`SCAN-04`, `UPD-01`..`UPD-04` | Barqarorlik & tezlik 5.5 → 8.5+ |
| **Phase 8** | Global UI/UX, accessibility, lokalizatsiya va refaktoring | `UX-01`..`UX-06`, `L10N-01`, umumiy servislar | UI/UX 6.0 → 8.5–9.0 |
| **Phase 9** | Yakuniy regression testlar, audit tasdiqlash va release tayyorlik | Barcha P0/P1/P2 bandlar | **Umumiy 5.25 → 9.0+/10** |

### Yakuniy muhandislik xulosasi

Smart Ombor loyihasining asosiy poydevori (Offline-first, Drift, Sync Outbox, `Decimal`, RBAC) to‘g‘ri tanlangan. Uni noldan qayta yozishga hojat yo‘q. Yuqoridagi 9 bosqichli rejani qat’iy tartibda, har bir bosqichni `flutter analyze` va `flutter test` bilan tasdiqlab bajarish orqali ilova real kichik do‘konlar uchun **moliyaviy jihatdan ishonchli, tezkor va production darajasidagi** tizimga aylanadi.