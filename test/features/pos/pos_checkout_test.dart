import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/security/token_storage.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/pos/domain/pos_models.dart';
import 'package:smart_inventory_app/features/pos/presentation/pos_controller.dart';
import 'package:smart_inventory_app/sync/connectivity_watcher.dart';

class MockSyncApi extends Mock implements SyncApi {}

class FakeOfflineConnectivity implements ConnectivityWatcher {
  @override
  Future<bool> isOnline() async => false;

  @override
  Stream<bool> get onOnlineChanged => const Stream<bool>.empty();
}

class FakeTokenStorage implements TokenStorage {
  FakeTokenStorage(this._session);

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
      'device_id': 'android-pos-test',
    });
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('offline checkout commits sale, items, outbox, and deltas atomically and allows negative stock', () async {
    final now = DateTime.now().toUtc();
    await db.productDao.upsertProducts([
      LocalProductsCompanion.insert(
        id: 'prod-pcs',
        name: 'Coca-Cola 1.5L',
        unitType: 'pcs',
        packageQty: Decimal.parse('6.000'),
        sellingPrice: Decimal.parse('14000.00'),
        minStock: Decimal.parse('5.000'),
        serverStock: Decimal.parse('1.000'),
        updatedAt: now,
      ),
      LocalProductsCompanion.insert(
        id: 'prod-kg',
        name: 'Olma',
        unitType: 'kg',
        packageQty: Decimal.parse('1.000'),
        sellingPrice: Decimal.parse('14500.00'),
        minStock: Decimal.parse('2.000'),
        serverStock: Decimal.parse('5.000'),
        updatedAt: now,
      ),
    ]);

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
        tokenStorageProvider.overrideWithValue(FakeTokenStorage(session)),
        appDatabaseProvider.overrideWithValue(db),
        syncApiProvider.overrideWithValue(MockSyncApi()),
        connectivityWatcherProvider.overrideWithValue(
          FakeOfflineConnectivity(),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(authControllerProvider);
    await Future<void>.delayed(Duration.zero);

    final pcsEntry =
        (await db.productDao.watchProductById('prod-pcs').first)!;
    final kgEntry =
        (await db.productDao.watchProductById('prod-kg').first)!;

    final pos = container.read(posControllerProvider.notifier);
    // Sell 2 pcs when stock is 1 -> goes negative (-1), must NOT block!
    pos.addUnitProduct(pcsEntry, quantity: Decimal.parse('2'));
    // Sell kg by dumb-scale price 6500 so'm -> 0.448 kg
    pos.addWeightedProduct(
      kgEntry,
      quantity: Decimal.parse('0.448'),
      lineTotal: Decimal.parse('6500.00'),
      enteredByPrice: true,
    );

    final result = await pos.completeSale(
      paymentType: PaymentType.debt,
      note: 'Akmal aka',
    );

    expect(result.totalAmount, Decimal.parse('34500.00'));
    expect(result.negativeStockProductNames, ['Coca-Cola 1.5L']);
    expect(container.read(posControllerProvider).items, isEmpty);

    // Verify outbox payload matches SyncSalePayload contract
    final outbox = await db.syncDao.getPendingBatch();
    expect(outbox, hasLength(1));
    expect(outbox.first.eventType, 'sale');
    final payload = jsonDecode(outbox.first.payloadJson) as Map<String, dynamic>;
    expect(payload['payment_type'], 'debt');
    expect(payload['note'], 'Akmal aka');

    final itemsJson = payload['items'] as List<dynamic>;
    expect(itemsJson, hasLength(2));
    final firstItem = itemsJson[0] as Map<String, dynamic>;
    expect(firstItem['quantity'], '2.000');
    expect(firstItem.containsKey('line_total'), isFalse);

    final secondItem = itemsJson[1] as Map<String, dynamic>;
    expect(secondItem['line_total'], '6500.00');
    expect(secondItem.containsKey('quantity'), isFalse);

    // Verify local_sales & local_sale_items
    final sales = await db.salesDao.watchRecentSales().first;
    expect(sales, hasLength(1));
    expect(sales.first.syncStatus, 'pending');
    final saleItems = await db.salesDao.getSaleItems(result.saleId);
    expect(saleItems, hasLength(2));

    // Verify optimistic stock projection decrements effectiveStock while serverStock is untouched
    final updatedPcs =
        (await db.productDao.watchProductById('prod-pcs').first)!;
    expect(updatedPcs.product.serverStock, Decimal.parse('1.000'));
    expect(updatedPcs.effectiveStock, Decimal.parse('-1.000'));

    final updatedKg =
        (await db.productDao.watchProductById('prod-kg').first)!;
    expect(updatedKg.product.serverStock, Decimal.parse('5.000'));
    expect(updatedKg.effectiveStock, Decimal.parse('4.552'));
  });
}
