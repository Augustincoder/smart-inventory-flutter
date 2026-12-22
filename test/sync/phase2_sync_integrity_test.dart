import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show Value;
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
import 'package:smart_inventory_app/features/sales/presentation/sales_controller.dart';
import 'package:smart_inventory_app/sync/connectivity_watcher.dart';
import 'package:smart_inventory_app/sync/sync_batch_validator.dart';
import 'package:smart_inventory_app/sync/sync_engine.dart';
import 'package:smart_inventory_app/sync/sync_retry_policy.dart';
import 'package:smart_inventory_app/sync/sync_state.dart';

class _MockSyncApi extends Mock implements SyncApi {}

class _FakeConnectivity implements ConnectivityWatcher {
  _FakeConnectivity({this.online = true});

  bool online;

  @override
  Future<bool> isOnline() async => online;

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

TokenResponseModel _ownerSession() {
  final now = DateTime.utc(2026, 12, 22);
  return TokenResponseModel(
    accessToken: 'tok-owner',
    refreshToken: 'ref-owner',
    tokenType: 'bearer',
    expiresIn: 1800,
    user: UserModel(
      id: 'owner-1',
      username: 'owner',
      fullName: 'Egasi',
      role: UserRole.owner,
      isActive: true,
      createdAt: now,
      updatedAt: now,
    ),
  );
}

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;
  late _MockSyncApi mockSyncApi;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'device_id': 'phase2-device',
    });
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase(NativeDatabase.memory());
    mockSyncApi = _MockSyncApi();
  });

  tearDown(() async {
    await db.close();
  });

  Future<ProviderContainer> makeContainer({bool online = true}) async {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        tokenStorageProvider.overrideWithValue(
          _FakeTokenStorage(_ownerSession()),
        ),
        appDatabaseProvider.overrideWithValue(db),
        syncApiProvider.overrideWithValue(mockSyncApi),
        connectivityWatcherProvider.overrideWithValue(
          _FakeConnectivity(online: online),
        ),
      ],
    );
    container.read(authControllerProvider);
    await Future<void>.delayed(Duration.zero);
    return container;
  }

  Future<void> seedProduct(String id, String stock) async {
    await db.productDao.upsertProducts([
      LocalProductsCompanion.insert(
        id: id,
        name: 'Product $id',
        unitType: 'pcs',
        packageQty: Decimal.one,
        sellingPrice: Decimal.parse('10000.00'),
        minStock: Decimal.one,
        serverStock: Decimal.parse(stock),
        updatedAt: DateTime.utc(2026, 12, 22),
      ),
    ]);
  }

  group('SYNC-01: Failed -> Retry restores stock deltas', () {
    test('restores sale stock delta from immutable snapshot on retryFailedEvent', () async {
      await seedProduct('p1', '10.000');
      final now = DateTime.utc(2026, 12, 22, 10, 0);

      await db.salesDao.recordOfflineSale(
        sale: LocalSalesCompanion.insert(
          id: 'sale-1',
          totalAmount: Decimal.parse('30000.00'),
          paymentType: 'cash',
          soldAt: now,
        ),
        items: [
          LocalSaleItemsCompanion.insert(
            id: 'si-1',
            saleId: 'sale-1',
            productId: 'p1',
            productNameSnapshot: 'Product p1',
            unitTypeSnapshot: 'pcs',
            quantity: Decimal.parse('3.000'),
            unitPrice: Decimal.parse('10000.00'),
            lineTotal: Decimal.parse('30000.00'),
          ),
        ],
        outboxEvent: SyncOutboxCompanion.insert(
          eventId: 'sale-1',
          eventType: 'sale',
          payloadJson: jsonEncode(<String, dynamic>{
            'payment_type': 'cash',
            'items': [
              <String, dynamic>{
                'product_id': 'p1',
                'quantity': '3.000',
                'unit_price': '10000.00',
              },
            ],
          }),
          occurredAt: now,
          createdAt: now,
        ),
        deltas: [
          PendingStockDeltasCompanion.insert(
            eventId: 'sale-1',
            productId: 'p1',
            delta: Decimal.parse('-3.000'),
          ),
        ],
      );

      expect(
        (await db.productDao.watchProductById('p1').first)!.effectiveStock,
        Decimal.parse('7.000'),
      );

      // Server rejects -> active delta removed -> effective stock returns to 10
      await db.syncDao.markEventFailed(
        'sale-1',
        errorCode: 'VALIDATION_ERROR',
        errorMessage: 'Xato',
      );
      expect(
        (await db.productDao.watchProductById('p1').first)!.effectiveStock,
        Decimal.parse('10.000'),
      );

      // Retry -> immutable deltasJson restores -3 delta -> effective stock = 7
      await db.syncDao.retryFailedEvent('sale-1');
      expect(
        (await db.productDao.watchProductById('p1').first)!.effectiveStock,
        Decimal.parse('7.000'),
      );
    });
  });

  group('SYNC-02: Transactional return validation & rollback on fail/delete', () {
    test('rolls back returnedQuantity on failure, reapplies on retry, and rolls back on pending delete', () async {
      await seedProduct('p1', '10.000');
      final now = DateTime.utc(2026, 12, 22, 10, 0);

      await db.salesDao.recordOfflineSale(
        sale: LocalSalesCompanion.insert(
          id: 'sale-ret',
          totalAmount: Decimal.parse('50000.00'),
          paymentType: 'cash',
          soldAt: now,
        ),
        items: [
          LocalSaleItemsCompanion.insert(
            id: 'si-ret',
            saleId: 'sale-ret',
            productId: 'p1',
            productNameSnapshot: 'Product p1',
            unitTypeSnapshot: 'pcs',
            quantity: Decimal.parse('5.000'),
            unitPrice: Decimal.parse('10000.00'),
            lineTotal: Decimal.parse('50000.00'),
          ),
        ],
        outboxEvent: SyncOutboxCompanion.insert(
          eventId: 'sale-ret',
          eventType: 'sale',
          payloadJson: '{}',
          occurredAt: now,
          createdAt: now,
        ),
        deltas: const [],
      );

      final container = await makeContainer(online: false);
      addTearDown(container.dispose);
      final salesCtrl = container.read(salesControllerProvider);

      final retId = await salesCtrl.submitReturn(
        saleId: 'sale-ret',
        lines: [
          ReturnLineInput(
            saleItemId: 'si-ret',
            productId: 'p1',
            quantity: Decimal.parse('2.000'),
          ),
        ],
      );

      expect(
        (await db.salesDao.getSaleItems('sale-ret')).single.returnedQuantity,
        Decimal.parse('2.000'),
      );

      // Server rejects return -> returnedQuantity rolled back to 0.000
      await db.syncDao.markEventFailed(
        retId,
        errorCode: 'CONFLICT',
        errorMessage: 'Rad etildi',
      );
      expect(
        (await db.salesDao.getSaleItems('sale-ret')).single.returnedQuantity,
        Decimal.parse('0.000'),
      );

      // Retry re-applies returnedQuantity = 2.000
      await db.syncDao.retryFailedEvent(retId);
      expect(
        (await db.salesDao.getSaleItems('sale-ret')).single.returnedQuantity,
        Decimal.parse('2.000'),
      );

      // Deleting a pending return rolls back returnedQuantity to 0.000
      await db.syncDao.deleteOutboxEvent(retId);
      expect(
        (await db.salesDao.getSaleItems('sale-ret')).single.returnedQuantity,
        Decimal.parse('0.000'),
      );
    });
  });

  group('SYNC-03: awaiting_pull keeps stock accurate when pull fails after push ACK', () {
    test('retains awaiting_pull delta until pull succeeds', () async {
      await seedProduct('p1', '20.000');
      final now = DateTime.utc(2026, 12, 22, 10, 0);

      await db.syncDao.enqueueEventWithDeltas(
        event: SyncOutboxCompanion.insert(
          eventId: 'sale-ack',
          eventType: 'sale',
          payloadJson: jsonEncode(<String, dynamic>{
            'payment_type': 'cash',
            'items': [
              <String, dynamic>{
                'product_id': 'p1',
                'quantity': '5.000',
                'unit_price': '10000.00',
              },
            ],
          }),
          occurredAt: now,
          createdAt: now,
        ),
        deltas: [
          PendingStockDeltasCompanion.insert(
            eventId: 'sale-ack',
            productId: 'p1',
            delta: Decimal.parse('-5.000'),
          ),
        ],
      );

      when(
        () => mockSyncApi.push(
          deviceId: any(named: 'deviceId'),
          events: any(named: 'events'),
        ),
      ).thenAnswer(
        (_) async => SyncPushResponseDto(
          serverTime: now,
          results: const [
            SyncEventResultDto(
              eventId: 'sale-ack',
              status: 'applied',
              warnings: [],
            ),
          ],
          // Server omitted updated_products!
          updatedProducts: const [],
        ),
      );

      when(() => mockSyncApi.pull(since: any(named: 'since'))).thenThrow(
        const ApiException(code: 'NETWORK_ERROR', message: 'Pull failed'),
      );

      final container = await makeContainer();
      addTearDown(container.dispose);

      final res1 = await container.read(syncEngineProvider.notifier).syncNow();
      expect(res1.outcome, SyncOutcome.partial);
      expect(await db.syncDao.getUnsyncedCount(), 0);

      // Stock MUST remain 15.000 (not jump back to stale 20.000!)
      expect(
        (await db.productDao.watchProductById('p1').first)!.effectiveStock,
        Decimal.parse('15.000'),
      );

      // Now pull succeeds with updated serverStock = 15.000 -> awaiting_pull cleared
      when(() => mockSyncApi.pull(since: any(named: 'since'))).thenAnswer(
        (_) async => SyncPullResponseDto(
          serverTime: now.add(const Duration(seconds: 5)),
          categories: const [],
          products: [
            SyncProductDto(
              id: 'p1',
              name: 'Product p1',
              unitType: 'pcs',
              packageQty: Decimal.one,
              sellingPrice: Decimal.parse('10000.00'),
              minStock: Decimal.one,
              currentStock: Decimal.parse('15.000'),
              isQuickPick: false,
              version: 2,
              updatedAt: now.add(const Duration(seconds: 5)),
            ),
          ],
        ),
      );

      final res2 = await container.read(syncEngineProvider.notifier).syncNow();
      expect(res2.outcome, SyncOutcome.completed);
      expect(await db.select(db.pendingStockDeltas).get(), isEmpty);
      expect(
        (await db.productDao.watchProductById('p1').first)!.effectiveStock,
        Decimal.parse('15.000'),
      );
    });
  });

  group('SYNC-04: syncNow / waitUntilIdle / requestSync / waitForEvent semantics', () {
    test('concurrent await syncNow waits for in-flight cycle and requestSync triggers follow-up', () async {
      final serverTime = DateTime.utc(2026, 12, 22, 10, 0);
      final firstPull = Completer<SyncPullResponseDto>();
      var pullCount = 0;

      when(() => mockSyncApi.pull(since: any(named: 'since'))).thenAnswer((_) {
        pullCount++;
        if (pullCount == 1) return firstPull.future;
        return Future.value(
          SyncPullResponseDto(
            serverTime: serverTime,
            categories: const [],
            products: const [],
          ),
        );
      });

      final container = await makeContainer();
      addTearDown(container.dispose);
      final engine = container.read(syncEngineProvider.notifier);

      final f1 = engine.syncNow();
      await Future<void>.delayed(Duration.zero);

      var waiterFinished = false;
      final waiter = engine.syncNow().then((r) {
        waiterFinished = true;
        return r;
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(waiterFinished, isFalse);

      // requestSync queues a follow-up cycle
      final followUp = engine.requestSync();

      firstPull.complete(
        SyncPullResponseDto(
          serverTime: serverTime,
          categories: const [],
          products: const [],
        ),
      );

      final results = await Future.wait([f1, waiter, followUp]);
      expect(results.every((r) => r.outcome == SyncOutcome.completed), isTrue);
      expect(pullCount, 2);

      final eventRes = await engine.waitForEvent('already-synced-id');
      expect(eventRes.status, EventSyncStatus.synced);
    });
  });

  group('SYNC-05: Retry policy & backoff schedule', () {
    test('computes schedule delays, honors Retry-After, and skips backed-off events', () async {
      expect(SyncRetryPolicy.schedule, [
        Duration.zero,
        const Duration(seconds: 5),
        const Duration(seconds: 15),
        const Duration(seconds: 30),
        const Duration(minutes: 1),
        const Duration(minutes: 5),
      ]);

      final delay = SyncRetryPolicy.computeDelay(
        nextRetryCount: 1,
        random: Random(42),
      );
      expect(delay.inMilliseconds, inInclusiveRange(4250, 5750));

      final retryAfterDelay = SyncRetryPolicy.computeDelay(
        nextRetryCount: 2,
        retryAfter: const Duration(seconds: 45),
      );
      expect(retryAfterDelay, const Duration(seconds: 45));

      final now = DateTime.utc(2026, 12, 22, 10, 0);
      await db.syncDao.enqueueEventWithDeltas(
        event: SyncOutboxCompanion.insert(
          eventId: 'evt-backoff',
          eventType: 'sale',
          payloadJson: '{}',
          occurredAt: now,
          createdAt: now,
          nextRetryAt: Value(now.add(const Duration(minutes: 2))),
        ),
        deltas: const [],
      );

      expect(
        await db.syncDao.getPendingBatch(nowUtc: now, respectBackoff: true),
        isEmpty,
      );
      expect(
        await db.syncDao.getPendingBatch(nowUtc: now, respectBackoff: false),
        hasLength(1),
      );
    });
  });

  group('SYNC-06: Batch response validation', () {
    test('separates missing, unexpected, unknown-status, and duplicate-conflicting IDs', () {
      final res = SyncBatchValidator.validate(
        requestedEventIds: {'e1', 'e2', 'e3', 'e4'},
        results: const [
          SyncEventResultDto(eventId: 'e1', status: 'applied', warnings: []),
          SyncEventResultDto(eventId: 'e2', status: 'applied', warnings: []),
          SyncEventResultDto(eventId: 'e2', status: 'error', warnings: []),
          SyncEventResultDto(eventId: 'e3', status: 'weird', warnings: []),
          SyncEventResultDto(eventId: 'extra', status: 'applied', warnings: []),
        ],
      );

      expect(res.validResults.map((r) => r.eventId), ['e1']);
      expect(res.unexpectedEventIds, {'extra'});
      expect(res.duplicateResultIds, {'e2'});
      expect(res.unknownStatusIds, {'e3'});
      expect(res.missingEventIds, {'e2', 'e3', 'e4'});
      expect(res.hasIntegrityIssues, isTrue);
    });
  });

  group('SYNC-07: Full snapshot integrity & large catalog pruning', () {
    test('rejects missing or null products list without deleting local catalog', () {
      expect(
        () => SyncPullResponseDto.fromJson({
          'server_time': '2026-12-22T10:00:00Z',
          'categories': const [],
        }),
        throwsFormatException,
      );
      expect(
        () => SyncPullResponseDto.fromJson({
          'server_time': '2026-12-22T10:00:00Z',
          'categories': const [],
          'products': null,
        }),
        throwsFormatException,
      );
    });

    test('prunes full snapshot of 1100 products using TEMP TABLE without parameter limit error', () async {
      await seedProduct('old-removed', '5.000');
      final serverTime = DateTime.utc(2026, 12, 22, 11, 0);
      final products = List<LocalProductsCompanion>.generate(
        1100,
        (i) => LocalProductsCompanion.insert(
          id: 'p-$i',
          name: 'Tovar $i',
          unitType: 'pcs',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('5000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.ten,
          updatedAt: serverTime,
        ),
      );

      await db.syncDao.applyPullSnapshot(
        categories: const [],
        products: products,
        serverTime: serverTime,
        syncedAt: serverTime,
        isFullSnapshot: true,
      );

      final rows = await db.select(db.localProducts).get();
      expect(rows, hasLength(1100));
      expect(rows.any((r) => r.id == 'old-removed'), isFalse);
    });
  });
}
