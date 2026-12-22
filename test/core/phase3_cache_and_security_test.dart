import 'dart:convert';
import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/network/data_snapshot.dart';
import 'package:smart_inventory_app/core/network/offline_cache.dart';
import 'package:smart_inventory_app/core/security/diagnostic_redactor.dart';
import 'package:smart_inventory_app/core/security/token_storage.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/auth_api.dart';
import 'package:smart_inventory_app/data/remote/reports_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/auth/presentation/server_url_dialog.dart';
import 'package:smart_inventory_app/features/inventory/domain/receipt_models.dart';
import 'package:smart_inventory_app/features/inventory/presentation/receipt_line_sheet.dart';
import 'package:smart_inventory_app/features/shopping_list/presentation/shopping_list_controller.dart';

class _MockAuthApi extends Mock implements AuthApi {}

class _MockReportsApi extends Mock implements ReportsApi {}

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

class _DynamicAdapter implements HttpClientAdapter {
  bool offline = false;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'POST') {
      return ResponseBody.fromString(
        '{"ok":true}',
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (offline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }
    return ResponseBody.fromString(
      jsonEncode({
        'date_from': '2026-12-01',
        'date_to': '2026-12-30',
        'total_revenue': '1000.00',
        'total_cost': '500.00',
        'gross_profit': '500.00',
        'sales_count': 1,
        'payment_breakdown': {'cash': '1000.00'},
        'top_10_products': const [],
        'negative_stock_products': const [],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }
}

UserModel _user(String id, UserRole role, {bool isActive = true}) {
  final now = DateTime.utc(2026, 12, 22);
  return UserModel(
    id: id,
    username: id,
    fullName: id,
    role: role,
    isActive: isActive,
    createdAt: now,
    updatedAt: now,
  );
}

TokenResponseModel _session(UserModel user) => TokenResponseModel(
  accessToken: 'tok-${user.id}',
  refreshToken: 'ref-${user.id}',
  tokenType: 'bearer',
  expiresIn: 1800,
  user: user,
);

String _jwtFor(String sub) {
  final payload = base64Url
      .encode(utf8.encode('{"sub":"$sub"}'))
      .replaceAll('=', '');
  return 'h.$payload.s';
}

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'device_id': 'phase3-test',
    });
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('CACHE-01..CACHE-04: Drift http_cache & targeted stale invalidation', () {
    test('CACHE-03: enforces single-entry max size and LRU budget in Drift', () async {
      final now = DateTime.utc(2026, 12, 22, 10, 0);
      // Entry larger than singleLimit is ignored.
      await db.httpCacheDao.putEntry(
        cacheKey: 'too-big',
        scopeId: 'u1@https://a',
        endpoint: '/api/v1/reports/summary',
        payload: 'x' * 100,
        savedAt: now,
        maxSingleBytes: 50,
        totalBudgetOverride: 200,
      );
      expect(await db.httpCacheDao.getEntry('too-big', nowUtc: now), isNull);

      // Add three 40-byte entries under a 90-byte budget -> oldest evicted.
      await db.httpCacheDao.putEntry(
        cacheKey: 'k1',
        scopeId: 's',
        endpoint: '/api/v1/a',
        payload: 'a' * 40,
        savedAt: now,
        totalBudgetOverride: 90,
      );
      await db.httpCacheDao.putEntry(
        cacheKey: 'k2',
        scopeId: 's',
        endpoint: '/api/v1/b',
        payload: 'b' * 40,
        savedAt: now.add(const Duration(seconds: 1)),
        totalBudgetOverride: 90,
      );
      // Access k1 so k2 becomes the LRU victim.
      await db.httpCacheDao.getEntry(
        'k1',
        nowUtc: now.add(const Duration(seconds: 2)),
      );
      await db.httpCacheDao.putEntry(
        cacheKey: 'k3',
        scopeId: 's',
        endpoint: '/api/v1/c',
        payload: 'c' * 40,
        savedAt: now.add(const Duration(seconds: 3)),
        totalBudgetOverride: 90,
      );

      expect(await db.httpCacheDao.getEntry('k1', nowUtc: now), isNotNull);
      expect(await db.httpCacheDao.getEntry('k2', nowUtc: now), isNull);
      expect(await db.httpCacheDao.getEntry('k3', nowUtc: now), isNotNull);
    });

    test('CACHE-02 & CACHE-04: mutation marks only affected endpoints stale and exposes metadata', () async {
      final adapter = _DynamicAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
      dio.httpClientAdapter = adapter;
      dio.interceptors.add(OfflineCacheInterceptor.withDatabase(db));

      final headers = {'Authorization': 'Bearer ${_jwtFor('owner-1')}'};
      await dio.get<Map<String, dynamic>>(
        '/api/v1/reports/summary',
        queryParameters: {'date_from': '2026-12-01', 'date_to': '2026-12-30'},
        options: Options(headers: headers),
      );
      await dio.get<Map<String, dynamic>>(
        '/api/v1/debts/customers',
        options: Options(headers: headers),
      );

      // Finance mutation marks finance + summary stale, NOT debts!
      await dio.post<Map<String, dynamic>>(
        '/api/v1/finance/expenses',
        data: {'amount': '1000.00'},
        options: Options(headers: headers),
      );

      adapter.offline = true;
      final cachedSummary = await dio.get<Map<String, dynamic>>(
        '/api/v1/reports/summary',
        queryParameters: {'date_from': '2026-12-01', 'date_to': '2026-12-30'},
        options: Options(headers: headers),
      );
      expect(cachedSummary.extra['offlineCache'], isTrue);
      expect(cachedSummary.extra['offlineCacheIsStale'], isTrue);

      final cachedDebts = await dio.get<Map<String, dynamic>>(
        '/api/v1/debts/customers',
        options: Options(headers: headers),
      );
      expect(cachedDebts.extra['offlineCache'], isTrue);
      expect(cachedDebts.extra['offlineCacheIsStale'], isFalse);

      final snap = DataSnapshot.fromDioResponse(cachedSummary, cachedSummary.data);
      expect(snap.source, DataSource.cache);
      expect(snap.isStale, isTrue);
    });
  });

  group('AUTH-01..AUTH-03: Session isolation, safe lock & offline grace', () {
    test('AUTH-01: ShoppingListController resets state when user logs out', () async {
      final mockAuth = _MockAuthApi();
      final mockReports = _MockReportsApi();
      final owner = _user('owner-1', UserRole.owner);
      when(() => mockReports.getShoppingList(
            coverageDays: any(named: 'coverageDays'),
            lookbackDays: any(named: 'lookbackDays'),
            maxBudget: any(named: 'maxBudget'),
          )).thenAnswer(
        (_) async => ShoppingListResponseDto(
          coverageDays: 7,
          lookbackDays: 14,
          items: const [],
          totalEstimatedBudget: Decimal.zero,
        ),
      );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          tokenStorageProvider.overrideWithValue(_FakeTokenStorage(_session(owner))),
          authApiProvider.overrideWithValue(mockAuth),
          reportsApiProvider.overrideWithValue(mockReports),
        ],
      );
      addTearDown(container.dispose);
      container.read(authControllerProvider);
      await Future<void>.delayed(Duration.zero);

      await container.read(shoppingListControllerProvider.notifier).load();
      container.read(shoppingListControllerProvider.notifier).markItemPicked(
            ReceiptLineDraft(
              productId: 'p1',
              productName: 'Sut',
              unitType: 'pcs',
              packageQty: Decimal.one,
              inputMode: ReceiptInputMode.unit,
              inputQty: Decimal.one,
              inputCost: Decimal.fromInt(10000),
            ),
          );
      expect(container.read(shoppingListControllerProvider).pickedCount, 1);

      await container.read(authControllerProvider.notifier).logout();
      expect(container.read(shoppingListControllerProvider).response, isNull);
      expect(container.read(shoppingListControllerProvider).pickedItems, isEmpty);
    });

    test('AUTH-02 & AUTH-03: lockSession preserves outbox and restore detects expired grace & inactive user', () async {
      final now = DateTime.now().toUtc();
      await db.syncDao.enqueueEventWithDeltas(
        event: SyncOutboxCompanion.insert(
          eventId: 'evt-safe-lock',
          eventType: 'sale',
          payloadJson: '{}',
          occurredAt: now,
          createdAt: now,
        ),
        deltas: const [],
      );
      await db.syncDao.setMeta(
        'last_online_auth_at',
        now.subtract(const Duration(days: 10)).toIso8601String(),
      );

      final tokenStorage = _FakeTokenStorage(
        _session(_user('owner-1', UserRole.owner)),
      );
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          tokenStorageProvider.overrideWithValue(tokenStorage),
        ],
      );
      addTearDown(container.dispose);
      container.read(authControllerProvider);
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(authControllerProvider).trustState,
        SessionTrustState.offlineGraceExpired,
      );

      await container.read(authControllerProvider.notifier).lockSession();
      expect(
        container.read(authControllerProvider).trustState,
        SessionTrustState.sessionLocked,
      );
      expect(await tokenStorage.getAccessToken(), isNull);
      expect(await db.syncDao.getUnsyncedCount(), 1);

      // Inactive cached user -> sessionRevoked
      final inactiveStorage = _FakeTokenStorage(
        _session(_user('old-user', UserRole.cashier, isActive: false)),
      );
      final container2 = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          tokenStorageProvider.overrideWithValue(inactiveStorage),
        ],
      );
      addTearDown(container2.dispose);
      container2.read(authControllerProvider);
      await Future<void>.delayed(Duration.zero);
      expect(
        container2.read(authControllerProvider).status,
        AuthStatus.unauthenticated,
      );
      expect(
        container2.read(authControllerProvider).trustState,
        SessionTrustState.sessionRevoked,
      );
    });
  });

  group('SEC-01, SEC-03, SEC-04, SEC-05', () {
    testWidgets('SEC-01: ServerUrlDialog check does not save and blocks switch when unsynced exist', (tester) async {
      final mockAuth = _MockAuthApi();
      when(() => mockAuth.checkHealthAtUrl(any())).thenAnswer((_) async => true);

      final now = DateTime.now().toUtc();
      await db.syncDao.enqueueEventWithDeltas(
        event: SyncOutboxCompanion.insert(
          eventId: 'evt-block-switch',
          eventType: 'sale',
          payloadJson: '{}',
          occurredAt: now,
          createdAt: now,
        ),
        deltas: const [],
      );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          authApiProvider.overrideWithValue(mockAuth),
        ],
      );
      addTearDown(container.dispose);
      final originalUrl = container.read(apiBaseUrlProvider);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: ServerUrlDialog())),
        ),
      );
      await tester.enterText(
        find.byType(TextFormField),
        'https://other.example.com',
      );
      await tester.tap(find.text('Ulanishni tekshirish'));
      await tester.pumpAndSettle();

      // Must NOT persist candidate URL when checking connectivity.
      expect(container.read(apiBaseUrlProvider), originalUrl);
      verify(() => mockAuth.checkHealthAtUrl('https://other.example.com'))
          .called(1);

      // Saving must be blocked while unsynced outbox items exist.
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(container.read(apiBaseUrlProvider), originalUrl);
      expect(find.textContaining('sinxronlanmagan amal bor'), findsOneWidget);
    });

    test('SEC-03 & SEC-04: DiagnosticRedactor masks secrets, phone, and optional cost fields', () {
      final raw = jsonEncode({
        'username': 'ali',
        'password': 'secret-password',
        'access_token': 'jwt-123',
        'phone': '+998901234567',
        'nested': {'cost_price': '12000.00', 'selling_price': '15000.00'},
      });

      final redacted = DiagnosticRedactor.redactJsonString(
        raw,
        redactCostFields: true,
      );
      expect(redacted, isNot(contains('secret-password')));
      expect(redacted, isNot(contains('jwt-123')));
      expect(redacted, isNot(contains('+998901234567')));
      expect(redacted, isNot(contains('12000.00')));
      expect(redacted, contains('15000.00'));
      expect(redacted, contains('***'));
    });

    testWidgets('SEC-05: ReceiptLineSheet fails closed (hides selling price toggle) without owner role', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showReceiptLineSheet(
                  context,
                  productId: 'p1',
                  productName: 'Choy',
                  unitType: 'pcs',
                  packageQty: Decimal.one,
                  defaultUnitCost: Decimal.fromInt(10000),
                  sellingPrice: Decimal.fromInt(12000),
                  initialQty: Decimal.fromInt(2),
                  initialCost: Decimal.fromInt(12000),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Sotuv narxini ham yangilash'), findsNothing);
    });
  });
}
