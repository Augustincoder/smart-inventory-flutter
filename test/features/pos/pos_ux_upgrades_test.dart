import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/constants/app_strings_uz.dart';
import 'package:smart_inventory_app/core/security/token_storage.dart';
import 'package:smart_inventory_app/core/theme/app_theme.dart';
import 'package:smart_inventory_app/core/utils/decimal_utils.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/local/daos/product_dao.dart';
import 'package:smart_inventory_app/data/remote/finance_api.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/pos/presentation/checkout_sheet.dart';
import 'package:smart_inventory_app/features/pos/presentation/pos_controller.dart';
import 'package:smart_inventory_app/features/pos/presentation/pos_screen.dart';
import 'package:smart_inventory_app/features/scanner/presentation/android_camera_scanner.dart';
import 'package:smart_inventory_app/sync/connectivity_watcher.dart';

class _MockSyncApi extends Mock implements SyncApi {}

class _FakeFinanceApi implements FinanceApi {
  _FakeFinanceApi(this.customers);

  final List<DebtCustomerDto> customers;

  @override
  Future<DebtCustomersListDto> listDebtCustomers({
    String? search,
    bool onlyWithBalance = false,
  }) async {
    return DebtCustomersListDto(
      customers: customers,
      totalReceivable: Decimal.zero,
      debtorsCount: 0,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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
  late AppDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'device_id': 'android-ux-test',
    });
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('DecimalUtils.toInputMoneyString strips .00 and keeps fractional decimals', () {
    expect(DecimalUtils.toInputMoneyString(Decimal.parse('50000.00')), '50000');
    expect(DecimalUtils.toInputMoneyString(Decimal.parse('14500.50')), '14500.50');
    expect(DecimalUtils.toInputMoneyString(Decimal.zero), '0');
    expect(DecimalUtils.toApiMoneyString(Decimal.parse('50000')), '50000.00');
  });

  test('DecimalUtils.formatCustomerReceiptText formats receipt without cost/profit', () {
    final text = DecimalUtils.formatCustomerReceiptText(
      saleId: 'abcdef123456',
      soldAt: DateTime.utc(2026, 12, 12, 10, 30),
      paymentLabel: 'Naqd',
      totalAmount: Decimal.parse('28000.00'),
      note: 'Akmal aka',
      items: [
        (
          name: 'Coca-Cola 1.5L',
          quantity: Decimal.fromInt(2),
          unitType: 'pcs',
          unitPrice: Decimal.parse('14000.00'),
          lineTotal: Decimal.parse('28000.00'),
        ),
      ],
    );

    expect(text, contains('Smart Ombor'));
    expect(text, contains('#ABCDEF'));
    expect(text, contains('Coca-Cola 1.5L'));
    expect(text, contains("28 000 so'm"));
    expect(text, contains('Naqd'));
    expect(text, contains('Akmal aka'));
    expect(text.toLowerCase(), isNot(contains('tannarx')));
    expect(text.toLowerCase(), isNot(contains('foyda')));
  });

  test('PosController holdCurrentCart, resumeHeldCart swap, max 3 limit, and discardHeldCart', () async {
    final now = DateTime.now().toUtc();
    await db.productDao.upsertProducts([
      LocalProductsCompanion.insert(
        id: 'p1',
        name: 'Non',
        unitType: 'pcs',
        packageQty: Decimal.one,
        sellingPrice: Decimal.parse('4000.00'),
        minStock: Decimal.one,
        serverStock: Decimal.ten,
        updatedAt: now,
      ),
      LocalProductsCompanion.insert(
        id: 'p2',
        name: 'Sut',
        unitType: 'pcs',
        packageQty: Decimal.one,
        sellingPrice: Decimal.parse('10000.00'),
        minStock: Decimal.one,
        serverStock: Decimal.ten,
        updatedAt: now,
      ),
    ]);

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        appDatabaseProvider.overrideWithValue(db),
        syncApiProvider.overrideWithValue(_MockSyncApi()),
        connectivityWatcherProvider.overrideWithValue(
          _FakeOfflineConnectivity(),
        ),
      ],
    );
    addTearDown(container.dispose);

    final p1 = (await db.productDao.watchProductById('p1').first)!;
    final p2 = (await db.productDao.watchProductById('p2').first)!;
    final pos = container.read(posControllerProvider.notifier);

    // Empty cart cannot be held
    expect(pos.holdCurrentCart(), isFalse);

    // Hold cart 1 (Non)
    pos.addUnitProduct(p1);
    expect(pos.holdCurrentCart(), isTrue);
    expect(container.read(posControllerProvider).items, isEmpty);
    expect(container.read(posControllerProvider).heldCarts, hasLength(1));

    // Serve customer 2 (Sut), then swap back to cart 1 -> customer 2 is safely parked
    pos.addUnitProduct(p2);
    final heldId1 = container.read(posControllerProvider).heldCarts.first.id;
    pos.resumeHeldCart(heldId1);
    expect(container.read(posControllerProvider).items.single.product.id, 'p1');
    expect(container.read(posControllerProvider).heldCarts, hasLength(1));
    expect(
      container.read(posControllerProvider).heldCarts.first.items.single.product.id,
      'p2',
    );

    // Hold up to max 3
    expect(pos.holdCurrentCart(), isTrue); // 2 held
    pos.addUnitProduct(p1);
    expect(pos.holdCurrentCart(), isTrue); // 3 held
    pos.addUnitProduct(p1);
    expect(pos.holdCurrentCart(), isFalse); // max 3 reached

    // Discard one held cart
    final firstHeldId = container.read(posControllerProvider).heldCarts.first.id;
    pos.discardHeldCart(firstHeldId);
    expect(container.read(posControllerProvider).heldCarts, hasLength(2));
  });

  testWidgets('CheckoutSheet supports Aralash split auto-calculation and Nasiya recent customer chips', (tester) async {
    final now = DateTime.now().toUtc();
    late ProductWithEffectiveStock p1;
    await tester.runAsync(() async {
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'p1',
          name: 'Choy',
          unitType: 'pcs',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('50000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.ten,
          updatedAt: now,
        ),
      ]);
      await db.into(db.localSales).insert(
            LocalSalesCompanion.insert(
              id: 'old-debt-1',
              totalAmount: Decimal.parse('25000.00'),
              paymentType: 'debt',
              note: const Value('Akmal aka'),
              soldAt: now.subtract(const Duration(hours: 2)),
            ),
          );
      p1 = (await db.productDao.watchProductById('p1').first)!;
    });

    final session = TokenResponseModel(
      accessToken: 'tok',
      refreshToken: 'ref',
      tokenType: 'bearer',
      expiresIn: 1800,
      user: UserModel(
        id: 'u1',
        username: 'cashier',
        fullName: 'Ali',
        role: UserRole.cashier,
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
        financeApiProvider.overrideWithValue(_FakeFinanceApi(const [])),
        syncApiProvider.overrideWithValue(_MockSyncApi()),
        connectivityWatcherProvider.overrideWithValue(
          _FakeOfflineConnectivity(),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(posControllerProvider.notifier).addUnitProduct(p1);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => showCheckoutSheet(ctx),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    // Switch to Aralash (mixed) and enter 20000 in Karta -> Naqd becomes 30000
    await tester.tap(find.text('Aralash'));
    await tester.pump();

    await tester.enterText(
      find.widgetWithText(TextField, "Karta (so'm)"),
      '20000',
    );
    await tester.pump();

    final naqdField = tester.widget<TextField>(
      find.widgetWithText(TextField, "Naqd (so'm)"),
    );
    expect(naqdField.controller?.text, '30 000');

    // Switch to Nasiya and verify recent customer chip "Akmal aka" fills the note
    await tester.tap(find.text('Nasiya'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    expect(find.text('Akmal aka'), findsOneWidget);
    await tester.tap(find.text('Akmal aka'));
    await tester.pump();

    final noteField = tester.widget<TextField>(
      find.widgetWithText(TextField, AppStringsUz.customerNoteLabel),
    );
    expect(noteField.controller?.text, 'Akmal aka');
  });

  testWidgets('PosScreen shows 2-column quick-pick grid when cart is empty', (tester) async {
    final now = DateTime.now().toUtc();
    await tester.runAsync(() async {
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'qp-1',
          name: 'Patir Non',
          unitType: 'pcs',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('5000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.ten,
          isQuickPick: const Value(true),
          updatedAt: now,
        ),
        LocalProductsCompanion.insert(
          id: 'qp-2',
          name: 'Shakar',
          unitType: 'kg',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('15000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.ten,
          isQuickPick: const Value(true),
          updatedAt: now,
        ),
      ]);
    });

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        appDatabaseProvider.overrideWithValue(db),
        syncApiProvider.overrideWithValue(_MockSyncApi()),
        connectivityWatcherProvider.overrideWithValue(
          _FakeOfflineConnectivity(),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: PosScreen()),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    expect(find.text('Tezkor tugmalar'), findsOneWidget);
    expect(find.text('Patir Non'), findsOneWidget);
    expect(find.text('Shakar'), findsOneWidget);
    expect(find.byType(GridView), findsOneWidget);
  });

  testWidgets('PosScreen 360dp non-empty cart renders cleanly without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now().toUtc();
    late ProductWithEffectiveStock p1;
    await tester.runAsync(() async {
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'p-big',
          name: 'Qimmatbaho mahsulot nomi juda uzun bo\'lsa ham sig\'ishi kerak',
          unitType: 'pcs',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('1250000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.zero,
          updatedAt: now,
        ),
      ]);
      p1 = (await db.productDao.watchProductById('p-big').first)!;
    });

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        appDatabaseProvider.overrideWithValue(db),
        syncApiProvider.overrideWithValue(_MockSyncApi()),
        connectivityWatcherProvider.overrideWithValue(
          _FakeOfflineConnectivity(),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(posControllerProvider.notifier).addUnitProduct(p1);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: PosScreen()),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();

    expect(find.text('Savat • 1 xil'), findsOneWidget);
    expect(find.byTooltip('Savatni kechiktirish'), findsOneWidget);
    expect(find.byTooltip('Savatni tozalash'), findsOneWidget);
    expect(find.text("1 250 000 so'm"), findsAtLeastNWidgets(1));
    expect(find.text('Manfiy'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets('CheckoutSheet 360dp 4-col payment selector and changing customer search clears stale debtCustomerId', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now().toUtc();
    late ProductWithEffectiveStock p1;
    await tester.runAsync(() async {
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'p1',
          name: 'Choy',
          unitType: 'pcs',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('50000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.ten,
          updatedAt: now,
        ),
      ]);
      p1 = (await db.productDao.watchProductById('p1').first)!;
    });

    final session = TokenResponseModel(
      accessToken: 'tok',
      refreshToken: 'ref',
      tokenType: 'bearer',
      expiresIn: 1800,
      user: UserModel(
        id: 'u1',
        username: 'cashier',
        fullName: 'Ali',
        role: UserRole.cashier,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      ),
    );

    final fakeFinance = _FakeFinanceApi([
      DebtCustomerDto(
        id: 'cust-1',
        fullName: 'Sardor aka',
        currentBalance: Decimal.parse('15000.00'),
        createdAt: now,
        updatedAt: now,
      ),
    ]);

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        tokenStorageProvider.overrideWithValue(_FakeTokenStorage(session)),
        appDatabaseProvider.overrideWithValue(db),
        financeApiProvider.overrideWithValue(fakeFinance),
        syncApiProvider.overrideWithValue(_MockSyncApi()),
        connectivityWatcherProvider.overrideWithValue(
          _FakeOfflineConnectivity(),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(posControllerProvider.notifier).addUnitProduct(p1);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => showCheckoutSheet(ctx),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();

    expect(find.text('Naqd'), findsOneWidget);
    expect(find.text('Karta'), findsOneWidget);
    expect(find.text('Nasiya'), findsOneWidget);
    expect(find.text('Aralash'), findsOneWidget);

    await tester.tap(find.text('Nasiya'));
    await tester.pump();

    // Select debt customer chip -> note becomes optional remark.
    // Changing Mijoz qidirish clears stale debtCustomerId and restores customerNoteLabel.
    await tester.tap(find.textContaining('Sardor aka'));
    await tester.pump();
    expect(find.widgetWithText(TextField, 'Izoh (ixtiyoriy)'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Mijoz qidirish'),
      'Boshqa',
    );
    await tester.pump();
    await tester.enterText(
      find.widgetWithText(TextField, AppStringsUz.customerNoteLabel),
      'Boshqa mijoz',
    );
    await tester.pump();

    await tester.tap(find.text(AppStringsUz.finishSaleButton));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();

    final outbox = await tester.runAsync(() => db.syncDao.getPendingBatch());
    expect(outbox, hasLength(1));
    final payload = jsonDecode(outbox!.first.payloadJson) as Map<String, dynamic>;
    expect(payload['payment_type'], 'debt');
    expect(payload['note'], 'Boshqa mijoz');
    expect(payload.containsKey('debt_customer_id'), isFalse);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets(
    'PosScreen keeps AndroidCameraScanner and MobileScanner mounted when toggling QR and Narx tekshirish',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.utc(2026, 1, 1);
      final session = TokenResponseModel(
        accessToken: 'tok',
        refreshToken: 'ref',
        tokenType: 'bearer',
        expiresIn: 1800,
        user: UserModel(
          id: 'cashier-1',
          username: 'cashier',
          fullName: 'Kassir',
          role: UserRole.cashier,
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
          syncApiProvider.overrideWithValue(_MockSyncApi()),
          connectivityWatcherProvider.overrideWithValue(
            _FakeOfflineConnectivity(),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(authControllerProvider);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: PosScreen()),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byTooltip(AppStringsUz.scannerOpen));
      await tester.pump();

      expect(find.byType(AndroidCameraScanner), findsOneWidget);
      expect(find.text('Faqat shtrix-kod'), findsOneWidget);

      final scannerState = tester.state(find.byType(AndroidCameraScanner));
      final mobileScannerState = tester.state(find.byType(MobileScanner));

      // Enable QR mode: controller and MobileScanner state must stay identical.
      await tester.tap(find.text('Faqat shtrix-kod'));
      await tester.pump();

      expect(find.text('QR ham yoqiq'), findsOneWidget);
      expect(
        identical(tester.state(find.byType(AndroidCameraScanner)), scannerState),
        isTrue,
      );
      expect(
        identical(tester.state(find.byType(MobileScanner)), mobileScannerState),
        isTrue,
      );

      // Switch to Narx tekshirish: scanner must NOT unmount or lose QR mode.
      await tester.tap(find.text('Narx tekshirish'));
      await tester.pump();

      expect(find.text('QR ham yoqiq'), findsOneWidget);
      expect(
        identical(tester.state(find.byType(AndroidCameraScanner)), scannerState),
        isTrue,
      );
      expect(
        identical(tester.state(find.byType(MobileScanner)), mobileScannerState),
        isTrue,
      );

      // Switch back to Sotuv: scanner still stays mounted with QR enabled.
      await tester.tap(find.text('Sotuv'));
      await tester.pump();

      expect(find.text('QR ham yoqiq'), findsOneWidget);
      expect(
        identical(tester.state(find.byType(AndroidCameraScanner)), scannerState),
        isTrue,
      );
      expect(
        identical(tester.state(find.byType(MobileScanner)), mobileScannerState),
        isTrue,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    },
  );
}
