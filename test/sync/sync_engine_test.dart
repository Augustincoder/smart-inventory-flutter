import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' as drift show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/network/api_exception.dart';
import 'package:smart_inventory_app/core/security/token_storage.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/sync/connectivity_watcher.dart';
import 'package:smart_inventory_app/sync/sync_engine.dart';
import 'package:smart_inventory_app/sync/sync_state.dart';

class MockSyncApi extends Mock implements SyncApi {}

class FakeConnectivityWatcher implements ConnectivityWatcher {
  FakeConnectivityWatcher({this.online = true});

  bool online;
  final _controller = StreamController<bool>.broadcast();

  void emitOnline(bool value) {
    online = value;
    _controller.add(value);
  }

  @override
  Future<bool> isOnline() async => online;

  @override
  Stream<bool> get onOnlineChanged => _controller.stream;

  Future<void> dispose() => _controller.close();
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

TokenResponseModel _sessionFor(UserRole role) {
  final now = DateTime.utc(2026, 12, 11);
  return TokenResponseModel(
    accessToken: 'token-${role.value}',
    refreshToken: 'refresh-${role.value}',
    tokenType: 'bearer',
    expiresIn: 1800,
    user: UserModel(
      id: 'user-${role.value}',
      username: role.value,
      fullName: role == UserRole.owner ? 'Owner' : 'Cashier',
      role: role,
      isActive: true,
      createdAt: now,
      updatedAt: now,
    ),
  );
}

void main() {
  late AppDatabase db;
  late MockSyncApi mockSyncApi;
  late FakeConnectivityWatcher connectivity;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'device_id': 'android-test-device',
    });
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase(NativeDatabase.memory());
    mockSyncApi = MockSyncApi();
    connectivity = FakeConnectivityWatcher(online: true);
  });

  tearDown(() async {
    await connectivity.dispose();
    await db.close();
  });

  Future<ProviderContainer> createAuthenticatedContainer({
    UserRole role = UserRole.owner,
  }) async {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        tokenStorageProvider.overrideWithValue(
          FakeTokenStorage(_sessionFor(role)),
        ),
        appDatabaseProvider.overrideWithValue(db),
        syncApiProvider.overrideWithValue(mockSyncApi),
        connectivityWatcherProvider.overrideWithValue(connectivity),
      ],
    );
    // Allow AuthController._restoreSession() to complete.
    container.read(authControllerProvider);
    await Future<void>.delayed(Duration.zero);
    return container;
  }

  Future<void> seedSaleEvent(
    String eventId, {
    required String productId,
  }) async {
    final now = DateTime.now().toUtc();
    await db
        .into(db.localSales)
        .insert(
          LocalSalesCompanion.insert(
            id: eventId,
            totalAmount: Decimal.parse('14000.00'),
            paymentType: 'cash',
            soldAt: now,
          ),
        );
    await db.syncDao.enqueueEventWithDeltas(
      event: SyncOutboxCompanion.insert(
        eventId: eventId,
        eventType: 'sale',
        payloadJson: jsonEncode(<String, dynamic>{
          'payment_type': 'cash',
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'product_id': productId,
              'quantity': '1.000',
              'unit_price': '14000.00',
            },
          ],
        }),
        occurredAt: now,
        createdAt: now,
      ),
      deltas: [
        PendingStockDeltasCompanion.insert(
          eventId: eventId,
          productId: productId,
          delta: Decimal.parse('-1.000'),
        ),
      ],
    );
  }

  group('SyncEngine', () {
    test('executes Push-before-Pull and upserts pulled catalog', () async {
      await seedSaleEvent('evt-1', productId: 'prod-1');
      final serverTime = DateTime.utc(2026, 12, 11, 18, 0);

      when(
        () => mockSyncApi.push(
          deviceId: any(named: 'deviceId'),
          events: any(named: 'events'),
        ),
      ).thenAnswer(
        (_) async => SyncPushResponseDto(
          serverTime: serverTime,
          results: const [
            SyncEventResultDto(
              eventId: 'evt-1',
              status: 'applied',
              warnings: [],
            ),
          ],
        ),
      );

      when(() => mockSyncApi.pull(since: any(named: 'since'))).thenAnswer(
        (_) async => SyncPullResponseDto(
          serverTime: serverTime,
          categories: [
            SyncCategoryDto(
              id: 'cat-1',
              name: 'Ichimliklar',
              sortOrder: 1,
              updatedAt: serverTime,
            ),
          ],
          products: [
            SyncProductDto(
              id: 'prod-1',
              categoryId: 'cat-1',
              name: 'Coca-Cola 1.5L',
              unitType: 'pcs',
              packageQty: Decimal.parse('6.000'),
              sellingPrice: Decimal.parse('14000.00'),
              costPrice: Decimal.parse('11500.00'),
              minStock: Decimal.parse('12.000'),
              currentStock: Decimal.parse('23.000'),
              isQuickPick: false,
              version: 2,
              updatedAt: serverTime,
            ),
          ],
        ),
      );

      final container = await createAuthenticatedContainer();
      addTearDown(container.dispose);

      await container.read(syncEngineProvider.notifier).syncNow();

      verifyInOrder([
        () => mockSyncApi.push(
          deviceId: 'android-test-device',
          events: any(named: 'events'),
        ),
        () => mockSyncApi.pull(since: null),
      ]);

      expect(await db.syncDao.getUnsyncedCount(), 0);
      expect(
        await db.syncDao.getMeta('last_pull_at'),
        serverTime.toUtc().toIso8601String(),
      );
      final products = await db.productDao.watchActiveProducts().first;
      expect(products, hasLength(1));
      expect(products.first.effectiveStock, Decimal.parse('23.000'));
    });

    test('handles applied, duplicate, and error results atomically', () async {
      await seedSaleEvent('evt-applied', productId: 'prod-1');
      await seedSaleEvent('evt-dup', productId: 'prod-1');
      await seedSaleEvent('evt-err', productId: 'prod-1');
      final serverTime = DateTime.utc(2026, 12, 11, 18, 5);

      when(
        () => mockSyncApi.push(
          deviceId: any(named: 'deviceId'),
          events: any(named: 'events'),
        ),
      ).thenAnswer(
        (_) async => SyncPushResponseDto(
          serverTime: serverTime,
          results: const [
            SyncEventResultDto(
              eventId: 'evt-applied',
              status: 'applied',
              warnings: [],
            ),
            SyncEventResultDto(
              eventId: 'evt-dup',
              status: 'duplicate',
              warnings: [],
            ),
            SyncEventResultDto(
              eventId: 'evt-err',
              status: 'error',
              warnings: [],
              errorCode: 'FORBIDDEN',
              errorMessage: 'Ruxsat yoq',
            ),
          ],
        ),
      );

      when(() => mockSyncApi.pull(since: any(named: 'since'))).thenAnswer(
        (_) async => SyncPullResponseDto(
          serverTime: serverTime,
          categories: const [],
          products: const [],
        ),
      );

      final container = await createAuthenticatedContainer();
      addTearDown(container.dispose);

      await container.read(syncEngineProvider.notifier).syncNow();

      final outbox = await db.syncDao.watchOutboxEvents().first;
      expect(outbox, hasLength(1));
      expect(outbox.first.eventId, 'evt-err');
      expect(outbox.first.status, 'failed');
      expect(outbox.first.lastErrorCode, 'FORBIDDEN');

      // Pending deltas for failed event must be removed.
      final deltas = await db.select(db.pendingStockDeltas).get();
      expect(deltas, isEmpty);

      final sales = await db.select(db.localSales).get();
      final byId = {for (final s in sales) s.id: s};
      expect(byId['evt-applied']?.syncStatus, 'synced');
      expect(byId['evt-dup']?.syncStatus, 'synced');
      expect(byId['evt-err']?.syncStatus, 'failed');
    });

    test('single-flight mutex prevents concurrent syncNow overlap', () async {
      final serverTime = DateTime.utc(2026, 12, 11, 18, 10);
      final pullCompleter = Completer<SyncPullResponseDto>();

      when(
        () => mockSyncApi.pull(since: any(named: 'since')),
      ).thenAnswer((_) => pullCompleter.future);

      final container = await createAuthenticatedContainer();
      addTearDown(container.dispose);

      final engine = container.read(syncEngineProvider.notifier);
      final f1 = engine.syncNow();
      final f2 = engine.syncNow();

      await Future<void>.delayed(Duration.zero);
      pullCompleter.complete(
        SyncPullResponseDto(
          serverTime: serverTime,
          categories: const [],
          products: const [],
        ),
      );
      await Future.wait([f1, f2]);

      verify(() => mockSyncApi.pull(since: any(named: 'since'))).called(1);
    });

    test(
      'preserves outbox and pending_deltas on network failure and skips pull',
      () async {
        await seedSaleEvent('evt-net', productId: 'prod-1');

        when(
          () => mockSyncApi.push(
            deviceId: any(named: 'deviceId'),
            events: any(named: 'events'),
          ),
        ).thenThrow(
          const ApiException(
            code: 'NETWORK_ERROR',
            message: 'Internet aloqasi yoq',
          ),
        );

        final container = await createAuthenticatedContainer();
        addTearDown(container.dispose);

        await container.read(syncEngineProvider.notifier).syncNow();

        verifyNever(() => mockSyncApi.pull(since: any(named: 'since')));

        final outbox = await db.syncDao.getPendingBatch();
        expect(outbox, hasLength(1));
        expect(outbox.first.status, 'pending');
        expect(outbox.first.retryCount, 1);

        final deltas = await db.select(db.pendingStockDeltas).get();
        expect(deltas, hasLength(1));
        expect(container.read(syncEngineProvider).phase, SyncPhase.error);
        expect(container.read(syncEngineProvider).isOnline, isTrue);
        expect(container.read(syncEngineProvider).isConnectionUnstable, isTrue);
      },
    );

    test(
      'retryFailedEvent resets status and deleteFailedEvent is owner-only',
      () async {
        await seedSaleEvent('evt-fail', productId: 'prod-1');
        await db.syncDao.markEventFailed(
          'evt-fail',
          errorCode: 'VALIDATION_ERROR',
          errorMessage: 'Xato',
        );

        // Cashier cannot delete failed event
        final cashierContainer = await createAuthenticatedContainer(
          role: UserRole.cashier,
        );
        await cashierContainer
            .read(syncEngineProvider.notifier)
            .deleteFailedEvent('evt-fail');
        expect(await db.syncDao.getUnsyncedCount(), 1);
        cashierContainer.dispose();

        // Owner can retry and delete failed event
        when(
          () => mockSyncApi.push(
            deviceId: any(named: 'deviceId'),
            events: any(named: 'events'),
          ),
        ).thenThrow(
          const ApiException(code: 'NETWORK_ERROR', message: 'Offline'),
        );

        final ownerContainer = await createAuthenticatedContainer(
          role: UserRole.owner,
        );
        addTearDown(ownerContainer.dispose);

        await ownerContainer
            .read(syncEngineProvider.notifier)
            .retryFailedEvent('evt-fail');
        final pending = await db.syncDao.getPendingBatch();
        expect(pending, hasLength(1));
        expect(pending.first.lastErrorCode, isNull);

        await ownerContainer
            .read(syncEngineProvider.notifier)
            .deleteFailedEvent('evt-fail');
        expect(await db.syncDao.getUnsyncedCount(), 0);
      },
    );

    test(
      'isolates corrupt payloadJson as failed without blocking valid pending events',
      () async {
        final now = DateTime.now().toUtc();
        await db.syncDao.enqueueEventWithDeltas(
          event: SyncOutboxCompanion.insert(
            eventId: 'evt-corrupt',
            eventType: 'sale',
            payloadJson: '{not-valid-json',
            occurredAt: now,
            createdAt: now,
          ),
          deltas: const [],
        );
        await seedSaleEvent('evt-valid', productId: 'prod-1');

        final serverTime = DateTime.utc(2026, 12, 11, 19, 0);
        when(
          () => mockSyncApi.push(
            deviceId: any(named: 'deviceId'),
            events: any(named: 'events'),
          ),
        ).thenAnswer(
          (_) async => SyncPushResponseDto(
            serverTime: serverTime,
            results: const [
              SyncEventResultDto(
                eventId: 'evt-valid',
                status: 'applied',
                warnings: [],
              ),
            ],
          ),
        );
        when(() => mockSyncApi.pull(since: any(named: 'since'))).thenAnswer(
          (_) async => SyncPullResponseDto(
            serverTime: serverTime,
            categories: const [],
            products: const [],
          ),
        );

        final container = await createAuthenticatedContainer();
        addTearDown(container.dispose);

        await container.read(syncEngineProvider.notifier).syncNow();

        final outbox = await db.syncDao.watchOutboxEvents().first;
        expect(outbox, hasLength(1));
        expect(outbox.first.eventId, 'evt-corrupt');
        expect(outbox.first.status, 'failed');
        expect(outbox.first.lastErrorCode, 'LOCAL_PAYLOAD_ERROR');
      },
    );

    test(
      'full sync removes locally cached deleted products and findByCode handles barcode/shortCode collisions',
      () async {
        final serverTime = DateTime.utc(2026, 12, 11, 20, 0);
        await db.productDao.upsertProducts([
          LocalProductsCompanion.insert(
            id: 'prod-deleted',
            name: 'OldDeleted',
            unitType: 'pcs',
            packageQty: Decimal.one,
            sellingPrice: Decimal.parse('5000.00'),
            minStock: Decimal.one,
            serverStock: Decimal.ten,
            updatedAt: serverTime,
          ),
          LocalProductsCompanion.insert(
            id: 'prod-a',
            name: 'Product A',
            barcode: const drift.Value('1234'),
            unitType: 'pcs',
            packageQty: Decimal.one,
            sellingPrice: Decimal.parse('5000.00'),
            minStock: Decimal.one,
            serverStock: Decimal.ten,
            updatedAt: serverTime,
          ),
          LocalProductsCompanion.insert(
            id: 'prod-b',
            name: 'Product B',
            shortCode: const drift.Value('1234'),
            unitType: 'pcs',
            packageQty: Decimal.one,
            sellingPrice: Decimal.parse('6000.00'),
            minStock: Decimal.one,
            serverStock: Decimal.ten,
            updatedAt: serverTime,
          ),
        ]);

        // Must not throw StateError when barcode of A == shortCode of B.
        final found = await db.productDao.findByCode('1234');
        expect(found?.product.id, 'prod-a');

        when(() => mockSyncApi.pull(since: any(named: 'since'))).thenAnswer(
          (_) async => SyncPullResponseDto(
            serverTime: serverTime,
            categories: const [],
            products: [
              SyncProductDto(
                id: 'prod-a',
                name: 'Product A',
                barcode: '1234',
                unitType: 'pcs',
                packageQty: Decimal.one,
                sellingPrice: Decimal.parse('5000.00'),
                minStock: Decimal.one,
                currentStock: Decimal.ten,
                isQuickPick: false,
                version: 1,
                updatedAt: serverTime,
              ),
            ],
          ),
        );

        final container = await createAuthenticatedContainer();
        addTearDown(container.dispose);

        await container.read(syncEngineProvider.notifier).forceFullSync();

        final active = await db.productDao.watchActiveProducts().first;
        expect(active.map((p) => p.product.id), ['prod-a']);
      },
    );

    test(
      'aborts in-flight pull write when user logs out before pull completes',
      () async {
        final serverTime = DateTime.utc(2026, 12, 11, 21, 0);
        final pullCompleter = Completer<SyncPullResponseDto>();
        when(
          () => mockSyncApi.pull(since: any(named: 'since')),
        ).thenAnswer((_) => pullCompleter.future);

        final container = await createAuthenticatedContainer();
        addTearDown(container.dispose);

        final syncFuture =
            container.read(syncEngineProvider.notifier).syncNow();
        await Future<void>.delayed(Duration.zero);

        await container.read(authControllerProvider.notifier).logout();

        pullCompleter.complete(
          SyncPullResponseDto(
            serverTime: serverTime,
            categories: const [],
            products: [
              SyncProductDto(
                id: 'owner-secret-prod',
                name: 'Secret',
                unitType: 'pcs',
                packageQty: Decimal.one,
                sellingPrice: Decimal.parse('10000.00'),
                costPrice: Decimal.parse('7000.00'),
                minStock: Decimal.one,
                currentStock: Decimal.ten,
                isQuickPick: false,
                version: 1,
                updatedAt: serverTime,
              ),
            ],
          ),
        );
        await syncFuture;

        final products = await db.productDao.watchActiveProducts().first;
        expect(products, isEmpty);
      },
    );
  });
}
