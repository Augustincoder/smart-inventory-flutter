import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/network/api_exception.dart';
import 'package:smart_inventory_app/core/security/token_storage.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/inventory_api.dart';
import 'package:smart_inventory_app/data/remote/reports_api.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/inventory/domain/receipt_models.dart';
import 'package:smart_inventory_app/features/inventory/presentation/inventory_controller.dart';
import 'package:smart_inventory_app/features/shopping_list/presentation/shopping_list_controller.dart';
import 'package:smart_inventory_app/sync/connectivity_watcher.dart';

class MockReportsApi extends Mock implements ReportsApi {}

class MockInventoryApi extends Mock implements InventoryApi {}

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
  setUpAll(() {
    registerFallbackValue(Decimal.zero);
  });

  late AppDatabase db;
  late SharedPreferences prefs;
  late MockReportsApi mockReportsApi;
  late MockInventoryApi mockInventoryApi;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'device_id': 'android-owner-test',
    });
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase(NativeDatabase.memory());
    mockReportsApi = MockReportsApi();
    mockInventoryApi = MockInventoryApi();
  });

  tearDown(() async {
    await db.close();
  });

  Future<ProviderContainer> createContainer({
    UserRole role = UserRole.owner,
  }) async {
    final now = DateTime.now().toUtc();
    await db.productDao.upsertProducts([
      LocalProductsCompanion.insert(
        id: 'prod-cola',
        name: 'Coca-Cola 1.5L',
        unitType: 'pcs',
        packageQty: Decimal.parse('6.000'),
        sellingPrice: Decimal.parse('14000.00'),
        minStock: Decimal.parse('12.000'),
        serverStock: Decimal.parse('2.000'),
        updatedAt: now,
      ),
      LocalProductsCompanion.insert(
        id: 'prod-apple',
        name: 'Olma',
        unitType: 'kg',
        packageQty: Decimal.parse('1.000'),
        sellingPrice: Decimal.parse('14500.00'),
        minStock: Decimal.parse('5.000'),
        serverStock: Decimal.parse('1.500'),
        updatedAt: now,
      ),
    ]);

    final session = TokenResponseModel(
      accessToken: 'tok-${role.value}',
      refreshToken: 'ref-${role.value}',
      tokenType: 'bearer',
      expiresIn: 1800,
      user: UserModel(
        id: 'u-${role.value}',
        username: role.value,
        fullName: role == UserRole.owner ? 'Owner' : 'Cashier',
        role: role,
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
        reportsApiProvider.overrideWithValue(mockReportsApi),
        inventoryApiProvider.overrideWithValue(mockInventoryApi),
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

  group('ShoppingList & InventoryController', () {
    test('caches Bozorlik offline and converts picked package/unit items into receipt with exact deltas', () async {
      final sampleResponse = ShoppingListResponseDto(
        coverageDays: 7,
        lookbackDays: 14,
        items: [
          ShoppingListItemDto(
            productId: 'prod-cola',
            name: 'Coca-Cola 1.5L',
            unitType: 'pcs',
            packageName: 'blok',
            packageQty: Decimal.parse('6.000'),
            currentStock: Decimal.parse('2.000'),
            minStock: Decimal.parse('12.000'),
            avgDailySales: Decimal.parse('3.000'),
            daysOfStock: Decimal.parse('0.67'),
            targetStock: Decimal.parse('24.000'),
            recommendedQty: Decimal.parse('22.000'),
            recommendedPackages: 4,
            costPrice: Decimal.parse('11500.00'),
            estimatedCost: Decimal.parse('253000.00'),
          ),
          ShoppingListItemDto(
            productId: 'prod-apple',
            name: 'Olma',
            unitType: 'kg',
            packageQty: Decimal.parse('1.000'),
            currentStock: Decimal.parse('1.500'),
            minStock: Decimal.parse('5.000'),
            avgDailySales: Decimal.parse('2.000'),
            daysOfStock: Decimal.parse('0.75'),
            targetStock: Decimal.parse('14.000'),
            recommendedQty: Decimal.parse('12.500'),
            costPrice: Decimal.parse('10000.00'),
            estimatedCost: Decimal.parse('125000.00'),
          ),
        ],
        totalEstimatedBudget: Decimal.parse('378000.00'),
      );

      when(
        () => mockReportsApi.getShoppingList(
          coverageDays: any(named: 'coverageDays'),
          lookbackDays: any(named: 'lookbackDays'),
        ),
      ).thenAnswer((_) async => sampleResponse);

      final container = await createContainer(role: UserRole.owner);
      addTearDown(container.dispose);

      final bozorlik = container.read(shoppingListControllerProvider.notifier);
      await bozorlik.load();

      expect(container.read(shoppingListControllerProvider).fromCache, isFalse);
      expect(
        await db.syncDao.getMeta('cached_shopping_list_json'),
        isNotNull,
      );

      // Simulate offline bazaar reload -> falls back to cache!
      when(
        () => mockReportsApi.getShoppingList(
          coverageDays: any(named: 'coverageDays'),
          lookbackDays: any(named: 'lookbackDays'),
        ),
      ).thenThrow(
        const ApiException(code: 'NETWORK_ERROR', message: 'Offline'),
      );
      await bozorlik.load();
      final cachedState = container.read(shoppingListControllerProvider);
      expect(cachedState.fromCache, isTrue);
      expect(cachedState.response?.items, hasLength(2));

      // Pick 1 blok (6 pcs) of Cola at 69,000 + 5 kg of Olma at 10,000/kg
      bozorlik.markItemPicked(
        ReceiptLineDraft(
          productId: 'prod-cola',
          productName: 'Coca-Cola 1.5L',
          unitType: 'pcs',
          packageName: 'blok',
          packageQty: Decimal.parse('6.000'),
          inputMode: ReceiptInputMode.package,
          inputQty: Decimal.one,
          inputCost: Decimal.parse('69000.00'),
        ),
      );
      bozorlik.markItemPicked(
        ReceiptLineDraft(
          productId: 'prod-apple',
          productName: 'Olma',
          unitType: 'kg',
          packageQty: Decimal.one,
          inputMode: ReceiptInputMode.unit,
          inputQty: Decimal.parse('5.000'),
          inputCost: Decimal.parse('10000.00'),
        ),
      );

      expect(container.read(shoppingListControllerProvider).pickedCount, 2);
      expect(
        container.read(shoppingListControllerProvider).pickedTotalCost,
        Decimal.parse('119000.00'),
      );

      final submitResult = await bozorlik.convertPickedToReceipt(
        supplierNote: "Qo'yliq",
      );

      expect(container.read(shoppingListControllerProvider).pickedCount, 0);

      final outbox = await db.syncDao.getPendingBatch();
      expect(outbox, hasLength(1));
      expect(outbox.first.eventId, submitResult.eventId);
      expect(outbox.first.eventType, 'receipt');

      final payload =
          jsonDecode(outbox.first.payloadJson) as Map<String, dynamic>;
      expect(payload['supplier_note'], "Qo'yliq");
      final itemsJson = payload['items'] as List<dynamic>;
      expect(itemsJson, hasLength(2));
      expect((itemsJson[0] as Map<String, dynamic>)['input_mode'], 'package');
      expect((itemsJson[0] as Map<String, dynamic>)['input_qty'], '1.000');
      expect((itemsJson[0] as Map<String, dynamic>)['input_cost'], '69000.00');

      // Verify package conversion delta (+6.000) & unit delta (+5.000)
      final cola = (await db.productDao.watchProductById('prod-cola').first)!;
      expect(cola.product.serverStock, Decimal.parse('2.000'));
      expect(cola.effectiveStock, Decimal.parse('8.000'));

      final apple = (await db.productDao.watchProductById('prod-apple').first)!;
      expect(apple.product.serverStock, Decimal.parse('1.500'));
      expect(apple.effectiveStock, Decimal.parse('6.500'));
    });

    test('blocks cashier from receipt and stocktaking operations', () async {
      final container = await createContainer(role: UserRole.cashier);
      addTearDown(container.dispose);

      final ctrl = container.read(inventoryControllerProvider);

      await expectLater(
        ctrl.submitOfflineReceipt(
          lines: [
            ReceiptLineDraft(
              productId: 'prod-cola',
              productName: 'Coca-Cola 1.5L',
              unitType: 'pcs',
              packageQty: Decimal.parse('6.000'),
              inputMode: ReceiptInputMode.unit,
              inputQty: Decimal.one,
              inputCost: Decimal.parse('11500.00'),
            ),
          ],
        ),
        throwsA(isA<InventoryOperationException>()),
      );

      await expectLater(
        ctrl.submitStocktakingAdjustment(
          productId: 'prod-cola',
          actualQty: Decimal.parse('10'),
          note: 'Reviziya',
        ),
        throwsA(isA<InventoryOperationException>()),
      );

      expect(await db.syncDao.getUnsyncedCount(), 0);
    });

    test('submits online stocktaking adjustment and rejects empty note', () async {
      when(
        () => mockInventoryApi.createAdjustment(
          idempotencyKey: any(named: 'idempotencyKey'),
          productId: any(named: 'productId'),
          actualQty: any(named: 'actualQty'),
          note: any(named: 'note'),
          deviceId: any(named: 'deviceId'),
          occurredAt: any(named: 'occurredAt'),
        ),
      ).thenAnswer(
        (_) async => AdjustmentResponseDto(
          status: 'applied',
          currentStock: Decimal.parse('24.000'),
        ),
      );

      final container = await createContainer(role: UserRole.owner);
      addTearDown(container.dispose);

      final ctrl = container.read(inventoryControllerProvider);

      await expectLater(
        ctrl.submitStocktakingAdjustment(
          productId: 'prod-cola',
          actualQty: Decimal.parse('24'),
          note: '   ',
        ),
        throwsA(isA<InventoryOperationException>()),
      );

      final resp = await ctrl.submitStocktakingAdjustment(
        productId: 'prod-cola',
        actualQty: Decimal.parse('24'),
        note: 'Reviziya',
      );

      expect(resp.status, 'applied');
      expect(resp.currentStock, Decimal.parse('24.000'));
      verify(
        () => mockInventoryApi.createAdjustment(
          idempotencyKey: any(named: 'idempotencyKey'),
          productId: 'prod-cola',
          actualQty: Decimal.parse('24.000'),
          note: 'Reviziya',
          deviceId: 'android-owner-test',
          occurredAt: any(named: 'occurredAt'),
        ),
      ).called(1);
    });
  });
}
