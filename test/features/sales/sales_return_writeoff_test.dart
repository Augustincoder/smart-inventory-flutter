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
import 'package:smart_inventory_app/features/sales/presentation/sales_controller.dart';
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
      'device_id': 'android-sales-test',
    });
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Future<ProviderContainer> createContainer() async {
    final now = DateTime.now().toUtc();
    await db.productDao.upsertProducts([
      LocalProductsCompanion.insert(
        id: 'prod-1',
        name: 'Coca-Cola 1.5L',
        unitType: 'pcs',
        packageQty: Decimal.parse('6.000'),
        sellingPrice: Decimal.parse('14000.00'),
        minStock: Decimal.parse('5.000'),
        serverStock: Decimal.parse('10.000'),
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
    container.read(authControllerProvider);
    await Future<void>.delayed(Duration.zero);
    return container;
  }

  group('SalesController Returns & Write-Offs', () {
    test('enforces return quantity bounds and applies positive stock deltas', () async {
      final container = await createContainer();
      addTearDown(container.dispose);

      final prod = (await db.productDao.watchProductById('prod-1').first)!;
      final pos = container.read(posControllerProvider.notifier);
      pos.addUnitProduct(prod, quantity: Decimal.parse('3'));
      final checkout = await pos.completeSale(paymentType: PaymentType.cash);

      // Stock after sale of 3: 10 - 3 = 7
      expect(
        (await db.productDao.watchProductById('prod-1').first)!.effectiveStock,
        Decimal.parse('7.000'),
      );

      final items = await db.salesDao.getSaleItems(checkout.saleId);
      final salesCtrl = container.read(salesControllerProvider);

      // Partial return of 1.000 -> stock becomes 8.000
      final retId1 = await salesCtrl.submitReturn(
        saleId: checkout.saleId,
        lines: [
          ReturnLineInput(
            saleItemId: items.first.id,
            productId: 'prod-1',
            quantity: Decimal.one,
          ),
        ],
        note: 'Mijoz qaytardi',
      );

      final afterPartial = await db.salesDao.getSaleItems(checkout.saleId);
      expect(afterPartial.first.returnedQuantity, Decimal.parse('1.000'));
      expect(
        (await db.productDao.watchProductById('prod-1').first)!.effectiveStock,
        Decimal.parse('8.000'),
      );

      // Verify return outbox payload
      final outbox = await db.syncDao.getPendingBatch();
      final retEvent = outbox.firstWhere((e) => e.eventId == retId1);
      expect(retEvent.eventType, 'return');
      final retPayload =
          jsonDecode(retEvent.payloadJson) as Map<String, dynamic>;
      expect(retPayload['sale_id'], checkout.saleId);
      expect(retPayload['note'], 'Mijoz qaytardi');
      final retItems = retPayload['items'] as List<dynamic>;
      expect((retItems.first as Map<String, dynamic>)['product_id'], 'prod-1');
      expect((retItems.first as Map<String, dynamic>)['quantity'], '1.000');

      // Attempt to return 2.500 (1.000 + 2.500 = 3.500 > 3.000) -> blocked!
      await expectLater(
        salesCtrl.submitReturn(
          saleId: checkout.saleId,
          lines: [
            ReturnLineInput(
              saleItemId: items.first.id,
              productId: 'prod-1',
              quantity: Decimal.parse('2.5'),
            ),
          ],
        ),
        throwsA(isA<SalesOperationException>()),
      );

      // Return remaining 2.000 -> succeeds, effectiveStock == 10.000
      await salesCtrl.submitReturn(
        saleId: checkout.saleId,
        lines: [
          ReturnLineInput(
            saleItemId: items.first.id,
            productId: 'prod-1',
            quantity: Decimal.parse('2'),
          ),
        ],
      );
      expect(
        (await db.productDao.watchProductById('prod-1').first)!.effectiveStock,
        Decimal.parse('10.000'),
      );
    });

    test('blocks empty write-off reason and applies negative stock delta on valid write-off', () async {
      final container = await createContainer();
      addTearDown(container.dispose);

      final salesCtrl = container.read(salesControllerProvider);

      // Empty reason -> blocked
      await expectLater(
        salesCtrl.submitWriteOff(
          productId: 'prod-1',
          quantity: Decimal.one,
          note: '   ',
        ),
        throwsA(isA<SalesOperationException>()),
      );

      // Zero quantity -> blocked
      await expectLater(
        salesCtrl.submitWriteOff(
          productId: 'prod-1',
          quantity: Decimal.zero,
          note: 'Singan',
        ),
        throwsA(isA<SalesOperationException>()),
      );
      expect(await db.syncDao.getUnsyncedCount(), 0);

      // Valid write-off of 2 (whole integer required for pcs items)
      final woId = await salesCtrl.submitWriteOff(
        productId: 'prod-1',
        quantity: Decimal.parse('2'),
        note: 'Singan',
      );

      final outbox = await db.syncDao.getPendingBatch();
      expect(outbox, hasLength(1));
      expect(outbox.first.eventId, woId);
      expect(outbox.first.eventType, 'write_off');

      final payload =
          jsonDecode(outbox.first.payloadJson) as Map<String, dynamic>;
      expect(payload['product_id'], 'prod-1');
      expect(payload['quantity'], '2.000');
      expect(payload['note'], 'Singan');

      final product = (await db.productDao.watchProductById('prod-1').first)!;
      expect(product.product.serverStock, Decimal.parse('10.000'));
      expect(product.effectiveStock, Decimal.parse('8.000'));
    });
  });
}
