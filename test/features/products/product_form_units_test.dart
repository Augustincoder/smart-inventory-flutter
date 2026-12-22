import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/security/token_storage.dart';
import 'package:smart_inventory_app/core/theme/app_theme.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/catalog_api.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/products/domain/unit_presets.dart';
import 'package:smart_inventory_app/features/products/presentation/product_form_screen.dart';
import 'package:smart_inventory_app/sync/connectivity_watcher.dart';

class _MockCatalogApi extends Mock implements CatalogApi {}

class _MockSyncApi extends Mock implements SyncApi {}

class _FakeProductUpsertRequest extends Fake implements ProductUpsertRequest {}

class _FakeOfflineConnectivity implements ConnectivityWatcher {
  @override
  Future<bool> isOnline() async => false;

  @override
  Stream<bool> get onOnlineChanged => const Stream<bool>.empty();
}

class _FakeTokenStorage implements TokenStorage {
  _FakeTokenStorage(this._session);

  TokenResponseModel? _session;

  @override
  Future<void> clearAll() async => _session = null;

  @override
  Future<String?> getAccessToken() async => _session?.accessToken;

  @override
  Future<UserModel?> getCachedUser() async => _session?.user;

  @override
  Future<String?> getRefreshToken() async => _session?.refreshToken;

  @override
  Future<void> saveSession(TokenResponseModel session) async =>
      _session = session;
}

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeProductUpsertRequest());
  });

  group('UnitSpec presets', () {
    test('provides distinct descriptions, toggle titles, hints, and presets for pcs/kg/l', () {
      final pcs = UnitSpec.forType('pcs');
      final kg = UnitSpec.forType('kg');
      final liter = UnitSpec.forType('l');

      expect(pcs.shortLabel, 'dona');
      expect(kg.shortLabel, 'kg');
      expect(liter.shortLabel, 'litr');

      expect(pcs.descriptionUz, contains('donalab'));
      expect(kg.descriptionUz, contains('Tarozida'));
      expect(liter.descriptionUz, contains('Quyib'));

      expect(pcs.packageToggleTitle, contains('blok'));
      expect(kg.packageToggleTitle, contains('Qop'));
      expect(liter.packageToggleTitle, contains('Kanistra'));

      expect(pcs.presets.first.name, 'blok');
      expect(pcs.presets.first.qty, Decimal.fromInt(6));
      expect(kg.presets.any((p) => p.name == 'qop' && p.qtyValue == 50), isTrue);
      expect(liter.presets.any((p) => p.name == 'kanistra' && p.qtyValue == 20), isTrue);

      expect(UnitSpec.isPresetPackName('blok'), isTrue);
      expect(UnitSpec.isPresetPackName('Qop'), isTrue);
      expect(UnitSpec.isPresetPackName('maxsus'), isFalse);
    });
  });

  group('ProductFormScreen dynamic unit, package & initial stock', () {
    late AppDatabase db;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'device_id': 'android-form-test',
      });
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'switching units updates UI dynamically, package preset + initial stock records ledger receipt',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final now = DateTime.now().toUtc();
        final mockCatalogApi = _MockCatalogApi();
        final mockSyncApi = _MockSyncApi();

        when(() => mockCatalogApi.createProduct(any())).thenAnswer(
          (_) async => <String, dynamic>{'id': 'new-prod-1', 'name': 'Cola 1.5L'},
        );

        final session = TokenResponseModel(
          accessToken: 'tok',
          refreshToken: 'ref',
          tokenType: 'bearer',
          expiresIn: 1800,
          user: UserModel(
            id: 'owner-1',
            username: 'owner',
            fullName: 'Ega',
            role: UserRole.owner,
            isActive: true,
            createdAt: now,
            updatedAt: now,
          ),
        );

        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            tokenStorageProvider.overrideWithValue(_FakeTokenStorage(session)),
            appDatabaseProvider.overrideWithValue(db),
            catalogApiProvider.overrideWithValue(mockCatalogApi),
            syncApiProvider.overrideWithValue(mockSyncApi),
            connectivityWatcherProvider.overrideWithValue(
              _FakeOfflineConnectivity(),
            ),
          ],
        );
        addTearDown(container.dispose);

        container.read(authControllerProvider);
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));

        final router = GoRouter(
          initialLocation: '/owner/products/new',
          routes: [
            GoRoute(
              path: '/owner/products/new',
              builder: (_, _) => const Scaffold(body: ProductFormScreen()),
            ),
            GoRoute(
              path: '/owner/inventory',
              builder: (_, _) => const Scaffold(body: Text('CatalogPage')),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: AppTheme.light(),
              routerConfig: router,
            ),
          ),
        );
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();

        // Default is Dona (pcs)
        expect(find.text(UnitSpec.pcs.packageToggleTitle), findsOneWidget);

        // Switch to Kg -> dynamic toggle title updates without long description
        await tester.tap(find.text('Kg'));
        await tester.pump();
        expect(find.text(UnitSpec.kg.packageToggleTitle), findsOneWidget);

        // Switch to Litr -> dynamic toggle title updates without long description
        await tester.tap(find.text('Litr'));
        await tester.pump();
        expect(find.text(UnitSpec.liter.packageToggleTitle), findsOneWidget);

        // Switch back to Dona
        await tester.tap(find.text('Dona'));
        await tester.pump();

        // Enter product name & selling price (scroll down so Narx va zaxira is built in ListView)
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Mahsulot nomi *'),
          'Cola 1.5L',
        );
        final sellingFinder = find.widgetWithText(
          TextFormField,
          "1 dona sotuv narxi (so'm) *",
        );
        await tester.scrollUntilVisible(
          sellingFinder,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(sellingFinder, '14000');

        // Scroll back up to package switch & tap Blok (6 dona)
        final pkgSwitch = find.widgetWithText(
          SwitchListTile,
          UnitSpec.pcs.packageToggleTitle,
        );
        await tester.scrollUntilVisible(
          pkgSwitch,
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(pkgSwitch);
        await tester.pump();

        final blokChip = find.text('Blok (6 dona)');
        await tester.scrollUntilVisible(
          blokChip,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(blokChip);
        await tester.pump();

        expect(
          find.text('1 blok = 6 dona'),
          findsOneWidget,
        );

        // Toggle initial stock to blok mode and enter 1 -> +6 dona preview
        final blokSegment = find.text('blok (6 dona)');
        await tester.scrollUntilVisible(
          find.widgetWithText(FilledButton, 'Saqlash'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(blokSegment);
        await tester.pump();
        await tester.tap(blokSegment);
        await tester.pump();

        final oneBlokChip = find.widgetWithText(ActionChip, '1 blok');
        await tester.scrollUntilVisible(
          oneBlokChip,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(oneBlokChip);
        await tester.pump();

        expect(
          find.textContaining("Omborga darhol qo'shiladi: +6 dona (1 blok)"),
          findsOneWidget,
        );

        // Save
        final saveBtn = find.widgetWithText(FilledButton, 'Saqlash');
        await tester.scrollUntilVisible(
          saveBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(saveBtn);
        await tester.pump();
        await tester.tap(saveBtn);
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();

        final captured =
            verify(() => mockCatalogApi.createProduct(captureAny())).captured.single
                as ProductUpsertRequest;
        final payloadJson = captured.toJson();
        expect(payloadJson.containsKey('current_stock'), isFalse);
        expect(payloadJson['package_name'], 'blok');
        expect(payloadJson['package_qty'], '6.000');

        // Verify ledger-first receipt event + pending delta (+6.000) recorded in Drift
        final outbox = await tester.runAsync(() => db.syncDao.getPendingBatch());
        expect(outbox, hasLength(1));
        expect(outbox!.first.eventType, 'receipt');

        final deltas = await tester.runAsync(
          () => db.select(db.pendingStockDeltas).get(),
        );
        expect(deltas, hasLength(1));
        expect(deltas!.first.productId, 'new-prod-1');
        expect(deltas.first.delta, Decimal.fromInt(6));
      },
    );

    testWidgets(
      'optional expiry date (srok) validates initial stock, can be cleared, and attaches expiry_date to receipt outbox',
      (tester) async {
        final now = DateTime.now().toUtc();
        final mockCatalogApi = _MockCatalogApi();
        final mockSyncApi = _MockSyncApi();

        when(() => mockCatalogApi.createProduct(any())).thenAnswer(
          (_) async => <String, dynamic>{'id': 'new-prod-srok', 'name': 'Sut 1L'},
        );

        final session = TokenResponseModel(
          accessToken: 'tok',
          refreshToken: 'ref',
          tokenType: 'bearer',
          expiresIn: 1800,
          user: UserModel(
            id: 'owner-1',
            username: 'owner',
            fullName: 'Ega',
            role: UserRole.owner,
            isActive: true,
            createdAt: now,
            updatedAt: now,
          ),
        );

        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            tokenStorageProvider.overrideWithValue(_FakeTokenStorage(session)),
            appDatabaseProvider.overrideWithValue(db),
            catalogApiProvider.overrideWithValue(mockCatalogApi),
            syncApiProvider.overrideWithValue(mockSyncApi),
            connectivityWatcherProvider.overrideWithValue(
              _FakeOfflineConnectivity(),
            ),
          ],
        );
        addTearDown(container.dispose);

        container.read(authControllerProvider);
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));

        final router = GoRouter(
          initialLocation: '/owner/products/new',
          routes: [
            GoRoute(
              path: '/owner/products/new',
              builder: (_, _) => const Scaffold(body: ProductFormScreen()),
            ),
            GoRoute(
              path: '/owner/inventory',
              builder: (_, _) => const Scaffold(body: Text('CatalogPage')),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: AppTheme.light(),
              routerConfig: router,
            ),
          ),
        );
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Mahsulot nomi *'),
          'Sut 1L',
        );
        final sellingFinder = find.widgetWithText(
          TextFormField,
          "1 dona sotuv narxi (so'm) *",
        );
        await tester.scrollUntilVisible(
          sellingFinder,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(sellingFinder, '12000');

        // Scroll to optional expiry date button and pick a date without initial stock
        final expiryBtn = find.text('Yaroqlilik muddati (ixtiyoriy)');
        await tester.scrollUntilVisible(
          expiryBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(expiryBtn);
        await tester.pumpAndSettle();

        // Confirm default date (now + 30 days) in DatePicker
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        final expectedDate = DateTime.now().add(const Duration(days: 30));
        final expectedStr =
            '${expectedDate.year.toString().padLeft(4, '0')}-'
            '${expectedDate.month.toString().padLeft(2, '0')}-'
            '${expectedDate.day.toString().padLeft(2, '0')}';
        expect(find.text('Muddat: $expectedStr'), findsOneWidget);
        expect(
          find.textContaining("Yaroqlilik muddati saqlanishi uchun boshlang'ich qoldiqni ham kiriting"),
          findsOneWidget,
        );

        // Saving without initial stock should fail validation without calling API
        final saveBtn = find.widgetWithText(FilledButton, 'Saqlash');
        await tester.scrollUntilVisible(
          saveBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(saveBtn);
        await tester.pump();
        expect(
          find.text("Yaroqlilik muddati ko'rsatilganda boshlang'ich qoldiq 0 dan katta bo'lishi kerak"),
          findsOneWidget,
        );
        verifyNever(() => mockCatalogApi.createProduct(any()));

        // Clear expiry date -> clears cleanly, then re-pick and add initial stock
        await tester.scrollUntilVisible(
          find.byTooltip('Muddatni tozalash'),
          -150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byTooltip('Muddatni tozalash'));
        await tester.pump();
        expect(find.text('Yaroqlilik muddati (ixtiyoriy)'), findsOneWidget);

        await tester.tap(find.text('Yaroqlilik muddati (ixtiyoriy)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        final fiveChip = find.widgetWithText(ActionChip, '5 dona');
        await tester.scrollUntilVisible(
          fiveChip,
          -150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(fiveChip);
        await tester.pump();

        expect(
          find.textContaining("Omborga darhol qo'shiladi: +5 dona • Muddat: $expectedStr"),
          findsOneWidget,
        );

        await tester.scrollUntilVisible(
          saveBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(saveBtn);
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();

        verify(() => mockCatalogApi.createProduct(any())).called(1);
        final outbox = await tester.runAsync(() => db.syncDao.getPendingBatch());
        expect(outbox, hasLength(1));
        final payload = jsonDecode(outbox!.first.payloadJson) as Map<String, dynamic>;
        final items = payload['items'] as List<dynamic>;
        expect((items.first as Map<String, dynamic>)['expiry_date'], expectedStr);
      },
    );
  });
}
