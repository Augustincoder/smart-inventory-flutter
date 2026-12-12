import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/constants/app_strings_uz.dart';
import 'package:smart_inventory_app/core/security/token_storage.dart';
import 'package:smart_inventory_app/core/theme/app_theme.dart';
import 'package:smart_inventory_app/core/utils/decimal_utils.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/local/daos/product_dao.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/pos/presentation/checkout_sheet.dart';
import 'package:smart_inventory_app/features/pos/presentation/pos_controller.dart';
import 'package:smart_inventory_app/features/pos/presentation/pos_screen.dart';
import 'package:smart_inventory_app/sync/connectivity_watcher.dart';

class _MockSyncApi extends Mock implements SyncApi {}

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
    expect(naqdField.controller?.text, '30000');

    // Switch to Nasiya and verify recent customer chip "Akmal aka" fills the note
    await tester.tap(find.text('Nasiya'));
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
}
