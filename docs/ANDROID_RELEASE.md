# Android Release, Xavfsizlik va Do‘konda Sinovdan O‘tkazish Yo‘riqnomasi

Ushbu hujjat Flutter Android ilovasini xavfsiz yig‘ish, Northflank serveriga bog‘lash va do‘konga topshirishdan oldin majburiy dalaviy (field) sinovlardan o‘tkazish tartibini belgilaydi.

---

## 1. Android Xavfsizlik va Manifest Sozlamalari

### Ruxsatlar (`AndroidManifest.xml`)
Faqat minimal zarur ruxsatlar qoldiriladi:
```xml
<uses-permission android:name="android.permission.INTERNET" />
<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
<uses-permission android:name="android.permission.CAMERA" />
<uses-permission android:name="android.permission.VIBRATE" />

<uses-feature android:name="android.hardware.camera" android:required="false" />
<uses-feature android:name="android.hardware.camera.autofocus" android:required="false" />
```
- `android:usesCleartextTraffic="false"` — Northflank HTTPS beradi, shuning uchun shifrlanmagan HTTP trafik production buildda taqiqlanadi (debug build uchun alohida `android/app/src/debug/AndroidManifest.xml` da `true` qilinishi mumkin).

### ProGuard / R8 qoidalari (`android/app/proguard-rules.pro`)
Release buildda `mobile_scanner` (ML Kit) va `sqlite3` (native assets) klasslari o‘chib ketmasligi uchun:
```proguard
-keep class com.google.mlkit.** { *; }
-keep class dev.steenbakker.mobile_scanner.** { *; }
-keep class androidx.camera.** { *; }
-dontwarn com.google.errorprone.annotations.**
```

---

## 2. APK Imzolash (Release Signing)

Bir marta keystore yarating va uni **Git ga hech qachon qo‘shmang** (`.gitignore` ga `*.jks` va `key.properties` ni yozing):

```bash
keytool -genkey -v -keystore ~/smart-inventory-release.jks \
  -keyalg RSA -keysize 2048 -validity 10000 \
  -alias smart_inventory
```

`android/key.properties` faylini yarating:
```properties
storePassword=KUCHLI_PAROL
keyPassword=KUCHLI_PAROL
keyAlias=smart_inventory
storeFile=/to-liq/yol/smart-inventory-release.jks
```

---

## 3. Production APK Yig‘ish Buyrug‘i

Northflank dagi backend URL ni build vaqtida kiritib, yengil ABI bo‘yicha ajratilgan APK yig‘ing:

```bash
flutter build apk --release --split-per-abi \
  --dart-define=API_BASE_URL=https://p01--smart-inventory--y84zd8ypcccq.code.run
```

Natija `build/app/outputs/flutter-apk/` ichida chiqadi:
- `app-arm64-v8a-release.apk` — zamonaviy Android telefonlar (95% qurilmalar, eng kichik hajm).
- `app-armeabi-v7a-release.apk` — eski 32-bit Android telefonlar uchun.

---

## 4. Do‘konga Topshirishdan Oldin Majburiy QA Check-list

Real Android telefonda quyidagi 7 ta ssenariyni qo‘lda sinab ko‘rmasdan do‘konga bermang:

| # | Ssenariy | Kutilgan natija |
| :-: | :--- | :--- |
| 1 | **Airplane Mode Sotuv** | Wi-Fi/Mobil internetni o‘chiring. 5 ta turli chek (naqd, karta, nasiya, `kg` tarozi summasi) uring. Har biri `< 1s` da yopilishi, qoldiq darhol kamayishi, tepada `Offline • 5 ta chek` ko‘rinishi kerak. |
| 2 | **Internet Qaytganda Avto-Sinxron** | Internetni yoqing. 5–10 soniya ichida 5 ta chek o‘zi serverga tushishi va banner yashilga o‘tishi kerak. |
| 3 | **Dublikat Himoyasi (Flaky Network)** | Sync ketayotganda internetni o‘chirib qayta yoqing. Server bazasida chek 2 marta yozilmasligi va qoldiq 2 marta kamaymasligi shart. |
| 4 | **Skaner Debounce** | Kamerani bitta Coca-Cola shtrix-kodiga 2 soniya tutib turing — savatga 10 ta emas, aniq `1` dona qo‘shilishi va 1.5 soniyadan keyin ikkinchisini o‘qishi kerak. |
| 5 | **Xira yorug‘lik + Fonar** | Do‘kon omborida fonar (torch) tugmasi skaner ichida muammosiz yonishi va yirtilgan shtrix-kodda qo‘lda qidirish 2 bosishda ochilishi kerak. |
| 6 | **RBAC Tekshiruvi** | `owner` dan chiqib `cashier` bilan kiring: `cost_price`, `Sof foyda`, `Bozorlik`, `Kirim` va `Reviziya` hech qayerda ko‘rinmasligi kerak. |
| 7 | **Unsynced Logout Himoyasi** | Offline holatda 1 ta sotuv qilib, chiqish (Logout) tugmasini bosing — ilova sotuv yo‘qolmasligi uchun chiqishni bloklab ogohlantirishi kerak. |