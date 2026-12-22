import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/network/dio_client.dart';
import 'package:smart_inventory_app/core/security/token_storage.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/inventory_api.dart';
import 'package:smart_inventory_app/data/remote/reports_api.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/inventory/domain/invoice_review_models.dart';
import 'package:smart_inventory_app/features/inventory/domain/receipt_cost_calculator.dart';
import 'package:smart_inventory_app/features/inventory/domain/receipt_models.dart';
import 'package:smart_inventory_app/features/inventory/presentation/inventory_controller.dart';
import 'package:smart_inventory_app/features/shopping_list/domain/shopping_list_copy_builder.dart';
import 'package:smart_inventory_app/features/shopping_list/presentation/shopping_list_controller.dart';
import 'package:smart_inventory_app/sync/connectivity_watcher.dart';

class _MockSyncApi extends Mock implements SyncApi {}

class _MockReportsApi extends Mock implements ReportsApi {}

class _MockInventoryApi extends Mock implements InventoryApi {}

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

TokenResponseModel _sessionFor(UserRole role) {
  final now = DateTime.now().toUtc();
  return TokenResponseModel(
    accessToken: 'tok-${role.value}',
    refreshToken: 'ref-${role.value}',
    tokenType: 'bearer',
    expiresIn: 1800,
    user: UserModel(
      id: 'u-${role.value}',
      username: role.value,
      fullName: role == UserRole.owner ? 'Egasi' : 'Sotuvchi',
      role: role,
      isActive: true,
      createdAt: now,
      updatedAt: now,
    ),
  );
}

void main() {
  group('ReceiptCostCalculator (INV-01, INV-04, INV-05)', () {
    test('INV-01: unit -> package switch converts using real package size', () {
      final packQty = ReceiptCostCalculator.resolvePackQty(
        rawText: '',
        catalogPackageQty: Decimal.fromInt(6),
      );
      expect(packQty, Decimal.fromInt(6));

      final unitBreakdown = ReceiptCostCalculator.compute(
        mode: ReceiptInputMode.unit,
        basis: ReceiptCostBasis.perUnit,
        inputQty: Decimal.fromInt(2),
        packQty: packQty,
        rawCost: Decimal.parse('10000.00'),
      )!;

      final switched = ReceiptCostCalculator.costForModeSwitch(
        nextMode: ReceiptInputMode.package,
        nextBasis: ReceiptCostBasis.perPackage,
        previous: unitBreakdown,
        packQty: packQty,
      );
      expect(switched, Decimal.parse('60000.00'));
    });

    test('INV-04: totalLine preserves originalLineTotal without rounding drift', () {
      final breakdown = ReceiptCostCalculator.compute(
        mode: ReceiptInputMode.unit,
        basis: ReceiptCostBasis.totalLine,
        inputQty: Decimal.fromInt(3),
        packQty: Decimal.one,
        rawCost: Decimal.parse('10000.00'),
      )!;

      expect(breakdown.perUnit, Decimal.parse('3333.33'));
      expect(breakdown.originalLineTotal, Decimal.parse('10000.00'));

      final draft = ReceiptLineDraft(
        productId: 'p1',
        productName: 'Non',
        unitType: 'pcs',
        packageQty: Decimal.one,
        inputMode: ReceiptInputMode.unit,
        inputQty: Decimal.fromInt(3),
        inputCost: breakdown.perUnit,
        originalLineTotal: breakdown.originalLineTotal,
      );
      expect(draft.lineCost, Decimal.parse('10000.00'));

      final roundTripped = ReceiptLineDraft.fromDraftJson(draft.toDraftJson());
      expect(roundTripped.originalLineTotal, Decimal.parse('10000.00'));
      expect(roundTripped.lineCost, Decimal.parse('10000.00'));
    });

    test('INV-05: returns null safely when rounded baseQty becomes zero', () {
      final result = ReceiptCostCalculator.compute(
        mode: ReceiptInputMode.package,
        basis: ReceiptCostBasis.totalLine,
        inputQty: Decimal.parse('0.001'),
        packQty: Decimal.parse('0.1'),
        rawCost: Decimal.parse('5000.00'),
      );
      expect(result, isNull);
    });
  });

  group('InventoryController (INV-03, INV-06, INV-07, INV-09)', () {
    late AppDatabase db;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'device_id': 'android-phase5-test',
      });
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    Future<ProviderContainer> makeContainer(UserRole role) async {
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStorageProvider.overrideWithValue(
            _FakeTokenStorage(_sessionFor(role)),
          ),
          appDatabaseProvider.overrideWithValue(db),
          syncApiProvider.overrideWithValue(_MockSyncApi()),
          reportsApiProvider.overrideWithValue(_MockReportsApi()),
          inventoryApiProvider.overrideWithValue(_MockInventoryApi()),
          connectivityWatcherProvider.overrideWithValue(
            _FakeOfflineConnectivity(),
          ),
        ],
      );
      container.read(authControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return container;
    }

    test('INV-03: retries with same pending eventId do not duplicate outbox rows', () async {
      final container = await makeContainer(UserRole.owner);
      addTearDown(container.dispose);

      final draft = ReceiptLineDraft(
        productId: 'p1',
        productName: 'Suv',
        unitType: 'pcs',
        packageQty: Decimal.one,
        inputMode: ReceiptInputMode.unit,
        inputQty: Decimal.fromInt(5),
        inputCost: Decimal.parse('4000.00'),
      );

      final ctrl = container.read(inventoryControllerProvider);
      final r1 = await ctrl.submitOfflineReceipt(
        lines: [draft],
        eventId: 'evt-stable-1',
      );
      final r2 = await ctrl.submitOfflineReceipt(
        lines: [draft],
        eventId: 'evt-stable-1',
      );

      expect(r1.eventId, 'evt-stable-1');
      expect(r2.eventId, 'evt-stable-1');
      expect(await db.syncDao.getUnsyncedCount(), 1);
    });

    test('INV-06: partial payment rejects paid == 0 and paid == total', () async {
      final container = await makeContainer(UserRole.owner);
      addTearDown(container.dispose);

      final draft = ReceiptLineDraft(
        productId: 'p1',
        productName: 'Choy',
        unitType: 'pcs',
        packageQty: Decimal.one,
        inputMode: ReceiptInputMode.unit,
        inputQty: Decimal.fromInt(2),
        inputCost: Decimal.parse('10000.00'),
      );
      final ctrl = container.read(inventoryControllerProvider);

      await expectLater(
        ctrl.submitOfflineReceipt(
          lines: [draft],
          paymentStatus: 'partial',
          paidAmount: Decimal.zero,
        ),
        throwsA(isA<InventoryOperationException>()),
      );
      await expectLater(
        ctrl.submitOfflineReceipt(
          lines: [draft],
          paymentStatus: 'partial',
          paidAmount: Decimal.parse('20000.00'),
        ),
        throwsA(isA<InventoryOperationException>()),
      );
    });

    test('INV-07: cashier receipt saves as unpaid with owner review tag', () async {
      final container = await makeContainer(UserRole.cashier);
      addTearDown(container.dispose);

      final draft = ReceiptLineDraft(
        productId: 'p1',
        productName: 'Un',
        unitType: 'pcs',
        packageQty: Decimal.one,
        inputMode: ReceiptInputMode.unit,
        inputQty: Decimal.fromInt(1),
        inputCost: Decimal.parse('50000.00'),
      );

      final res = await container
          .read(inventoryControllerProvider)
          .submitOfflineReceipt(
            lines: [draft],
            supplierNote: 'Bozor',
            paymentStatus: 'paid',
          );
      final row = await db.syncDao.getOutboxEvent(res.eventId);
      final payload = jsonDecode(row!.payloadJson) as Map<String, dynamic>;
      expect(payload['payment_status'], 'unpaid');
      expect(
        payload['supplier_note'],
        contains(InventoryController.cashierReviewTag),
      );
    });

    test('INV-09: stocktaking throws conflict error when version changed concurrently', () async {
      final now = DateTime.now().toUtc();
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'p-adj',
          name: 'Shakar',
          unitType: 'kg',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('15000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.parse('18.000'),
          version: const Value(5),
          updatedAt: now,
        ),
      ]);

      final container = await makeContainer(UserRole.owner);
      addTearDown(container.dispose);

      await expectLater(
        container.read(inventoryControllerProvider).submitStocktakingAdjustment(
              productId: 'p-adj',
              actualQty: Decimal.parse('20.000'),
              note: 'Reviziya',
              expectedVersion: 4,
              baselineStock: Decimal.parse('20.000'),
            ),
        throwsA(isA<InventoryOperationException>()),
      );
    });
  });

  group('AI OCR & Retry Factory (AI-01, AI-02, AI-04)', () {
    test('AI-01 & AI-02: low-confidence and invalid OCR lines default to included=false', () {
      final dto = ParsedInvoiceLineDto.fromJson(<String, dynamic>{
        'raw_name': 'Kofe',
        'matched_product_id': 'p1',
        'matched_product_name': 'Kofe 100g',
        'input_mode': 'unit',
        'input_qty': 'bad-qty',
        'input_cost': '-5',
        'line_total': '0',
        'confidence': 'high',
      });
      expect(dto.hasInvalidQuantity, isTrue);
      expect(dto.hasInvalidCost, isTrue);

      final invalidLine = InvoiceReviewLine.fromDto(dto, lineKey: 'l1');
      expect(invalidLine.hasValidationError, isTrue);
      expect(invalidLine.included, isFalse);

      final lowConfDto = ParsedInvoiceLineDto.fromJson(<String, dynamic>{
        'raw_name': 'Choy',
        'matched_product_id': 'p2',
        'matched_product_name': 'Choy',
        'input_mode': 'unit',
        'input_qty': '2',
        'input_cost': '5000',
        'line_total': '10000',
        'confidence': 'medium',
      });
      final lowConfLine = InvoiceReviewLine.fromDto(lowConfDto, lineKey: 'l2');
      expect(lowConfLine.included, isFalse);
    });

    test('AI-04: AuthQueuedInterceptor rebuilds data via retryDataFactoryExtra on 401', () async {
      final storage = _FakeTokenStorage(_sessionFor(UserRole.owner));
      var factoryCalls = 0;
      dynamic capturedRetryData;

      final retryDio = Dio()
        ..httpClientAdapter = _CallbackAdapter((options) async {
          capturedRetryData = options.data;
          return ResponseBody.fromString(
            '{"ok":true}',
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });
      final refreshDio = Dio()
        ..httpClientAdapter = _CallbackAdapter((options) async {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'access_token': 'fresh-tok',
              'refresh_token': 'fresh-ref',
              'token_type': 'bearer',
              'expires_in': 1800,
              'user': {
                'id': 'u-owner',
                'username': 'owner',
                'full_name': 'Egasi',
                'role': 'owner',
                'is_active': true,
                'created_at': DateTime.now().toUtc().toIso8601String(),
                'updated_at': DateTime.now().toUtc().toIso8601String(),
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });

      final dio = Dio()
        ..interceptors.add(
          AuthQueuedInterceptor(
            tokenStorage: storage,
            retryDio: retryDio,
            refreshDio: refreshDio,
            onSessionExpired: () {},
          ),
        )
        ..httpClientAdapter = _CallbackAdapter((options) async {
          return ResponseBody.fromString(
            '{"error":{"code":"UNAUTHORIZED","message":"expired"}}',
            401,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });

      final resp = await dio.post<Map<String, dynamic>>(
        'https://example.test/upload',
        data: 'initial',
        options: Options(
          extra: <String, dynamic>{
            AuthQueuedInterceptor.retryDataFactoryExtra: () async {
              factoryCalls++;
              return 'rebuilt-form-data-$factoryCalls';
            },
          },
        ),
      );
      expect(resp.statusCode, 200);
      expect(factoryCalls, 1);
      expect(capturedRetryData, 'rebuilt-form-data-1');
    });
  });

  group('ShoppingList persistence & copy builder (SHOP-01, SHOP-03)', () {
    test('SHOP-01: pickedItems persist in FormDrafts and restore across rebuild', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'device_id': 'android-shop-test',
      });
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final session = _sessionFor(UserRole.owner);
      final c1 = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStorageProvider.overrideWithValue(_FakeTokenStorage(session)),
          appDatabaseProvider.overrideWithValue(db),
          reportsApiProvider.overrideWithValue(_MockReportsApi()),
          inventoryApiProvider.overrideWithValue(_MockInventoryApi()),
          syncApiProvider.overrideWithValue(_MockSyncApi()),
          connectivityWatcherProvider.overrideWithValue(
            _FakeOfflineConnectivity(),
          ),
        ],
      );
      c1.read(authControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      c1.read(shoppingListControllerProvider.notifier).markItemPicked(
            ReceiptLineDraft(
              productId: 'p-shop-1',
              productName: 'Yog\'',
              unitType: 'l',
              packageQty: Decimal.one,
              inputMode: ReceiptInputMode.unit,
              inputQty: Decimal.fromInt(3),
              inputCost: Decimal.parse('18000.00'),
            ),
          );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      c1.dispose();

      final c2 = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStorageProvider.overrideWithValue(_FakeTokenStorage(session)),
          appDatabaseProvider.overrideWithValue(db),
          reportsApiProvider.overrideWithValue(_MockReportsApi()),
          inventoryApiProvider.overrideWithValue(_MockInventoryApi()),
          syncApiProvider.overrideWithValue(_MockSyncApi()),
          connectivityWatcherProvider.overrideWithValue(
            _FakeOfflineConnectivity(),
          ),
        ],
      );
      addTearDown(c2.dispose);
      c2.read(authControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      c2.read(shoppingListControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final restored = c2.read(shoppingListControllerProvider);
      expect(restored.pickedCount, 1);
      expect(restored.pickedItems['p-shop-1']?.lineCost, Decimal.parse('54000.00'));
    });

    test('SHOP-03: ShoppingListCopyBuilder computes exact subset totals', () {
      final resp = ShoppingListResponseDto(
        coverageDays: 7,
        lookbackDays: 14,
        totalEstimatedBudget: Decimal.parse('150000.00'),
        totalPackageBudget: Decimal.parse('150000.00'),
        items: [
          ShoppingListItemDto(
            productId: 'a',
            name: 'Olma',
            unitType: 'kg',
            packageQty: Decimal.one,
            currentStock: Decimal.zero,
            minStock: Decimal.one,
            avgDailySales: Decimal.one,
            targetStock: Decimal.fromInt(5),
            recommendedQty: Decimal.fromInt(5),
            costPrice: Decimal.parse('10000.00'),
            estimatedCost: Decimal.parse('50000.00'),
            urgency: 'critical',
          ),
          ShoppingListItemDto(
            productId: 'b',
            name: 'Nok',
            unitType: 'kg',
            packageQty: Decimal.one,
            currentStock: Decimal.zero,
            minStock: Decimal.one,
            avgDailySales: Decimal.one,
            targetStock: Decimal.fromInt(5),
            recommendedQty: Decimal.fromInt(5),
            costPrice: Decimal.parse('20000.00'),
            estimatedCost: Decimal.parse('100000.00'),
            urgency: 'normal',
          ),
        ],
      );
      final picked = <String, ReceiptLineDraft>{
        'a': ReceiptLineDraft(
          productId: 'a',
          productName: 'Olma',
          unitType: 'kg',
          packageQty: Decimal.one,
          inputMode: ReceiptInputMode.unit,
          inputQty: Decimal.fromInt(4),
          inputCost: Decimal.parse('9000.00'),
        ),
      };

      final remainingText = ShoppingListCopyBuilder.buildText(
        response: resp,
        pickedItems: picked,
        scope: ShoppingCopyScope.remaining,
      );
      expect(remainingText, contains('Nok'));
      expect(remainingText, isNot(contains('Olma')));
      expect(remainingText, contains("100 000 so'm"));

      final pickedText = ShoppingListCopyBuilder.buildText(
        response: resp,
        pickedItems: picked,
        scope: ShoppingCopyScope.picked,
      );
      expect(pickedText, contains('Olma'));
      expect(pickedText, isNot(contains('Nok')));
      expect(pickedText, contains("36 000 so'm"));

      final allText = ShoppingListCopyBuilder.buildText(
        response: resp,
        pickedItems: picked,
        scope: ShoppingCopyScope.all,
      );
      expect(allText, contains('Olma'));
      expect(allText, contains('Nok'));
      expect(allText, contains("150 000 so'm"));
    });
  });
}

class _CallbackAdapter implements HttpClientAdapter {
  _CallbackAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) => _handler(options);
}
