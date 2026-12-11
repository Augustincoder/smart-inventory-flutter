# Smart Ombor — Offline-First Android Client

O‘zbekiston chakana oziq-ovqat va xo‘jalik mollari do‘koni uchun **Offline-First** Flutter Android ilovasi (`Smart Inventory Backend` bilan ishlaydi).

## Texnologik stek
- **SDK:** Flutter 3.50+ / Dart 3.14+ (`minSdk = 24`, `targetSdk = 36`)
- **State Management:** `flutter_riverpod` (`Notifier` / `AsyncNotifier`)
- **Lokal baza:** `drift` + `drift_flutter` + `sqlite3` (aniq `Decimal` `TEXT` saqlash, optimistik qoldiq loyihasi)
- **Tarmoq & Auth:** `dio` (single-flight `QueuedInterceptor` JWT refresh) + `flutter_secure_storage` (Android Keystore)
- **Navigatsiya:** `go_router` (`owner` vs `cashier` RBAC himoyasi)
- **Skaner:** `mobile_scanner` (1500 ms debounce, fonar, tezkor PLU/qidiruv)

## Hujjatlar
- [GEMINI.md](GEMINI.md) — Muhandislik shartnomasi va qoidalar
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — Offline-first sinxronizatsiya va Drift sxemasi
- [docs/ROADMAP.md](docs/ROADMAP.md) — 7 bosqichli rivojlantirish rejasi
- [docs/ANDROID_RELEASE.md](docs/ANDROID_RELEASE.md) — Android xavfsizlik, imzolash va do‘kon QA check-list

## Lokal ishga tushirish
```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run --dart-define=API_BASE_URL=https://p01--smart-inventory--y84zd8ypcccq.code.run
```

## Tekshiruv va testlar
```bash
flutter analyze
flutter test
```

## Release APK yig‘ish (Split-per-ABI)
1. Keystore yarating va `android/key.properties` faylini sozlang (qarang: [docs/ANDROID_RELEASE.md](docs/ANDROID_RELEASE.md)).
2. Production APK yig‘ing:
```bash
flutter build apk --release --split-per-abi \
  --dart-define=API_BASE_URL=https://p01--smart-inventory--y84zd8ypcccq.code.run
```
Tayyor fayllar `build/app/outputs/flutter-apk/` papkasida chiqadi (`app-arm64-v8a-release.apk`, `app-armeabi-v7a-release.apk`).
