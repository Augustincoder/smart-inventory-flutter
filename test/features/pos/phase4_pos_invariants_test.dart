import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/security/token_storage.dart';
import 'package:smart_inventory_app/core/utils/decimal_input_formatter.dart';
import 'package:smart_inventory_app/core/utils/quantity_policy.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/local/daos/product_dao.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/pos/domain/checkout_validator.dart';
import 'package:smart_inventory_app/features/pos/domain/pos_models.dart';
import 'package:smart_inventory_app/features/pos/presentation/pos_controller.dart';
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

TokenResponseModel _buildSession({
  String userId = 'u-owner',
  UserRole role = UserRole.owner,
}) {
  final now = DateTime.now().toUtc();
  return TokenResponseModel(
    accessToken: 'tok-$userId',
    refreshToken: 'ref-$userId',
    tokenType: 'bearer',
    expiresIn: 1800,
    user: UserModel(
      id: userId,
      username: userId,
      fullName: 'Test User',
      role: role,
      isActive: true,
      createdAt: now,
      updatedAt: now,
    ),
  );
}

Future<ProviderContainer> _createContainer({
  required AppDatabase db,
  required SharedPreferences prefs,
  required TokenResponseModel session,
}) async {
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
  container.read(authControllerProvider);
  await Future<void>.delayed(const Duration(milliseconds: 20));
  return container;
}

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'device_id': 'android-phase4-test',
    });
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('Phase 4 — QuantityPolicy & DecimalTextInputFormatter (POS-08)', () {
    test('formatter with decimalRange=0 rejects dot and comma', () {
      final fmt = DecimalTextInputFormatter(decimalRange: 0);
      const oldVal = TextEditingValue(text: '1');
      expect(
        fmt
            .formatEditUpdate(oldVal, const TextEditingValue(text: '1.'))
            .text,
        '1',
      );
      expect(
        fmt
            .formatEditUpdate(oldVal, const TextEditingValue(text: '1,'))
            .text,
        '1',
      );
      expect(
        fmt
            .formatEditUpdate(oldVal, const TextEditingValue(text: '12'))
            .text,
        '12',
      );
    });

    test('pcs rejects fractional qty while kg/l allow up to 3 decimals', () {
      expect(QuantityPolicy.allowsFraction('pcs'), isFalse);
      expect(QuantityPolicy.allowsFraction('kg'), isTrue);
      expect(QuantityPolicy.allowsFraction('l'), isTrue);

      expect(QuantityPolicy.validate('pcs', Decimal.parse('1.5')), isNotNull);
      expect(QuantityPolicy.validate('pcs', Decimal.fromInt(2)), isNull);
      expect(QuantityPolicy.validate('kg', Decimal.parse('0.448')), isNull);
      expect(QuantityPolicy.validate('l', Decimal.parse('1.250')), isNull);
    });
  });

  group('Phase 4 — DiscountPolicy & CheckoutValidator (POS-09, FIN-02)', () {
    test('blocks discount >= subtotal (zero-total sale)', () {
      expect(
        DiscountPolicy.validate(
          subtotal: Decimal.parse('50000.00'),
          discount: Decimal.parse('50000.00'),
          role: UserRole.owner,
        ),
        isNotNull,
      );
      expect(
        DiscountPolicy.validate(
          subtotal: Decimal.parse('50000.00'),
          discount: Decimal.parse('60000.00'),
          role: UserRole.owner,
        ),
        isNotNull,
      );
      expect(
        DiscountPolicy.validate(
          subtotal: Decimal.parse('50000.00'),
          discount: Decimal.parse('5000.00'),
          role: UserRole.cashier,
        ),
        isNull,
      );
      expect(
        DiscountPolicy.validate(
          subtotal: Decimal.parse('50000.00'),
          discount: Decimal.parse('6000.00'),
          role: UserRole.cashier,
        ),
        isNotNull,
      );
    });

    test('mixed payment requires exact sum matching final total', () {
      expect(
        () => CheckoutValidator.validateAndResolvePayments(
          paymentType: PaymentType.mixed,
          subtotal: Decimal.parse('100000.00'),
          discount: Decimal.parse('10000.00'),
          role: UserRole.owner,
          mixedPayments: [
            SalePayment(
              method: PaymentType.card,
              amount: Decimal.parse('40000.00'),
            ),
            SalePayment(
              method: PaymentType.cash,
              amount: Decimal.parse('40000.00'),
            ),
          ],
        ),
        throwsA(isA<CheckoutValidationException>()),
      );

      final resolved = CheckoutValidator.validateAndResolvePayments(
        paymentType: PaymentType.mixed,
        subtotal: Decimal.parse('100000.00'),
        discount: Decimal.parse('10000.00'),
        role: UserRole.owner,
        mixedPayments: [
          SalePayment(
            method: PaymentType.card,
            amount: Decimal.parse('50000.00'),
          ),
          SalePayment(
            method: PaymentType.cash,
            amount: Decimal.parse('40000.00'),
          ),
        ],
      );
      expect(resolved, hasLength(2));
      expect(resolved[0].method, PaymentType.card);
      expect(resolved[1].method, PaymentType.cash);
    });
  });

  group('Phase 4 — PosController Persistence & Invariants (POS-01, POS-02, POS-06, POS-07, FIN-02)', () {
    test('cart persistence survives container rebuild and preserves cartId/revision across hold/resume', () async {
      final now = DateTime.now().toUtc();
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'p1',
          name: 'Choy',
          unitType: 'pcs',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('12000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.parse('10.000'),
          updatedAt: now,
        ),
      ]);

      final session = _buildSession();
      final container1 = await _createContainer(
        db: db,
        prefs: prefs,
        session: session,
      );
      final entry = (await db.productDao.findByCode('')) ??
          ProductWithEffectiveStock(
            product: await (db.select(db.localProducts)
                  ..where((t) => t.id.equals('p1')))
                .getSingle(),
            effectiveStock: Decimal.parse('10.000'),
          );

      final pos1 = container1.read(posControllerProvider.notifier);
      pos1.addUnitProduct(entry, quantity: Decimal.fromInt(2));
      final originalCartId = container1.read(posControllerProvider).cartId;
      final originalRevision =
          container1.read(posControllerProvider).cartRevision;

      expect(pos1.holdCurrentCart(label: 'Mijoz 1'), isTrue);
      expect(container1.read(posControllerProvider).heldCarts.single.id,
          originalCartId);
      expect(container1.read(posControllerProvider).heldCarts.single.revision,
          originalRevision);

      pos1.resumeHeldCart(originalCartId);
      expect(container1.read(posControllerProvider).cartId, originalCartId);
      expect(
        container1.read(posControllerProvider).cartRevision,
        originalRevision,
      );

      // Give fire-and-forget cart persistence a moment to commit.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      container1.dispose();

      // Simulate process death & restart with a fresh ProviderContainer.
      final container2 = await _createContainer(
        db: db,
        prefs: prefs,
        session: session,
      );
      addTearDown(container2.dispose);
      container2.read(posControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final restored = container2.read(posControllerProvider);
      expect(restored.cartId, originalCartId);
      expect(restored.cartRevision, originalRevision);
      expect(restored.items, hasLength(1));
      expect(restored.items.first.quantity, Decimal.fromInt(2));
    });

    test('uniqueProductCount distinguishes multiple weighted lines of same product', () async {
      final now = DateTime.now().toUtc();
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'p-kg',
          name: 'Olma',
          unitType: 'kg',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('10000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.parse('20.000'),
          updatedAt: now,
        ),
      ]);
      final p = await (db.select(db.localProducts)
            ..where((t) => t.id.equals('p-kg')))
          .getSingle();
      final entry = ProductWithEffectiveStock(
        product: p,
        effectiveStock: Decimal.parse('20.000'),
      );

      final container = await _createContainer(
        db: db,
        prefs: prefs,
        session: _buildSession(),
      );
      addTearDown(container.dispose);

      final pos = container.read(posControllerProvider.notifier);
      pos.addWeightedProduct(
        entry,
        quantity: Decimal.parse('1.000'),
        lineTotal: Decimal.parse('10000.00'),
        enteredByPrice: false,
      );
      pos.addWeightedProduct(
        entry,
        quantity: Decimal.parse('0.500'),
        lineTotal: Decimal.parse('5000.00'),
        enteredByPrice: true,
      );

      final state = container.read(posControllerProvider);
      expect(state.totalLineCount, 2);
      expect(state.uniqueProductCount, 1);
    });

    test('revalidateCartAgainstCatalog detects price changes and applies fresh catalog prices', () async {
      final now = DateTime.now().toUtc();
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'p-reval',
          name: 'Yog\'',
          unitType: 'pcs',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('20000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.parse('5.000'),
          updatedAt: now,
        ),
      ]);
      final p = await (db.select(db.localProducts)
            ..where((t) => t.id.equals('p-reval')))
          .getSingle();

      final container = await _createContainer(
        db: db,
        prefs: prefs,
        session: _buildSession(),
      );
      addTearDown(container.dispose);

      final pos = container.read(posControllerProvider.notifier);
      pos.addUnitProduct(
        ProductWithEffectiveStock(
          product: p,
          effectiveStock: Decimal.parse('5.000'),
        ),
        quantity: Decimal.fromInt(2),
      );

      // Simulate sync pulling a new selling price from the server.
      await (db.update(db.localProducts)
            ..where((t) => t.id.equals('p-reval')))
          .write(
            LocalProductsCompanion(
              sellingPrice: Value(Decimal.parse('22500.00')),
            ),
          );

      final report = await pos.revalidateCartAgainstCatalog();
      expect(report.hasChanges, isTrue);
      expect(report.priceChanges, hasLength(1));
      expect(report.priceChanges.first.oldUnitPrice, Decimal.parse('20000.00'));
      expect(report.priceChanges.first.newUnitPrice, Decimal.parse('22500.00'));

      await pos.applyFreshCatalogPrices();
      expect(
        container.read(posControllerProvider).totalAmount,
        Decimal.parse('45000.00'),
      );
    });

    test('completeSale writes local_sale_payments, clears cart & draft, and keeps outbox payload backward-compatible', () async {
      final now = DateTime.now().toUtc();
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'p-mix',
          name: 'Un 5kg',
          unitType: 'pcs',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('50000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.parse('10.000'),
          updatedAt: now,
        ),
      ]);
      final p = await (db.select(db.localProducts)
            ..where((t) => t.id.equals('p-mix')))
          .getSingle();

      final container = await _createContainer(
        db: db,
        prefs: prefs,
        session: _buildSession(),
      );
      addTearDown(container.dispose);

      final pos = container.read(posControllerProvider.notifier);
      pos.addUnitProduct(
        ProductWithEffectiveStock(
          product: p,
          effectiveStock: Decimal.parse('10.000'),
        ),
        quantity: Decimal.fromInt(2),
      );
      final cartId = container.read(posControllerProvider).cartId;
      final draftKey = 'checkout:u-owner:$cartId:2';
      await db.into(db.formDrafts).insert(
            FormDraftsCompanion.insert(
              draftKey: draftKey,
              payloadJson: '{}',
              updatedAt: now,
            ),
          );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final result = await pos.completeSale(
        paymentType: PaymentType.mixed,
        note: 'Karta: 60 000 so\'m, Naqd: 30 000 so\'m',
        discountAmount: Decimal.parse('10000.00'),
        mixedPayments: [
          SalePayment(
            method: PaymentType.card,
            amount: Decimal.parse('60000.00'),
          ),
          SalePayment(
            method: PaymentType.cash,
            amount: Decimal.parse('30000.00'),
          ),
        ],
        checkoutDraftKey: draftKey,
      );

      final payments = await db.salesDao.getSalePayments(result.saleId);
      expect(payments, hasLength(2));
      expect(payments.map((e) => e.method), ['card', 'cash']);
      expect(
        payments[0].amount + payments[1].amount,
        Decimal.parse('90000.00'),
      );

      // Draft and completed cart rows were deleted atomically.
      final draftRows = await (db.select(db.formDrafts)
            ..where((t) => t.draftKey.equals(draftKey)))
          .get();
      expect(draftRows, isEmpty);
      final cartRows = await (db.select(db.localCarts)
            ..where((t) => t.id.equals(cartId)))
          .get();
      expect(cartRows, isEmpty);

      // Outgoing sync_outbox payload remains strictly backward-compatible.
      final outbox = await (db.select(db.syncOutbox)
            ..where((t) => t.eventId.equals(result.saleId)))
          .getSingle();
      final decoded = jsonDecode(outbox.payloadJson) as Map<String, dynamic>;
      expect(decoded['payment_type'], 'mixed');
      expect(decoded['discount_amount'], '10000.00');
      expect(decoded.containsKey('payments'), isFalse);
    });
  });
}
