import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/app.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/constants/app_strings_uz.dart';
import 'package:smart_inventory_app/core/security/token_storage.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/auth_api.dart';
import 'package:smart_inventory_app/data/remote/reports_api.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/app_router.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/sync/connectivity_watcher.dart';

class MockAuthApi extends Mock implements AuthApi {}

class FakeOfflineConnectivity implements ConnectivityWatcher {
  @override
  Future<bool> isOnline() async => false;

  @override
  Stream<bool> get onOnlineChanged => const Stream<bool>.empty();
}

class MockSyncApi extends Mock implements SyncApi {}

class MockReportsApi extends Mock implements ReportsApi {}

class FakeTokenStorage implements TokenStorage {
  FakeTokenStorage({this.throwOnRead = false});

  TokenResponseModel? _session;
  final bool throwOnRead;

  @override
  Future<void> clearAll() async {
    _session = null;
  }

  @override
  Future<String?> getAccessToken() async {
    if (throwOnRead) throw Exception('Keystore AEADBadTagException');
    return _session?.accessToken;
  }

  @override
  Future<UserModel?> getCachedUser() async {
    if (throwOnRead) throw Exception('Keystore AEADBadTagException');
    return _session?.user;
  }

  @override
  Future<String?> getRefreshToken() async => _session?.refreshToken;

  @override
  Future<void> saveSession(TokenResponseModel session) async {
    _session = session;
  }
}

UserModel _makeUser(UserRole role) {
  final now = DateTime.utc(2026, 12, 11);
  return UserModel(
    id: role == UserRole.owner ? 'owner-1' : 'cashier-1',
    username: role.value,
    fullName: role == UserRole.owner ? 'Store Owner' : 'Ali Cashier',
    role: role,
    isActive: true,
    createdAt: now,
    updatedAt: now,
  );
}

TokenResponseModel _makeTokenResponse(UserRole role) {
  return TokenResponseModel(
    accessToken: 'access-${role.value}',
    refreshToken: 'refresh-${role.value}',
    tokenType: 'bearer',
    expiresIn: 1800,
    user: _makeUser(role),
  );
}

void main() {
  late FakeTokenStorage tokenStorage;
  late AppDatabase db;
  late bool dbClosed;
  late MockAuthApi mockAuthApi;
  late MockReportsApi mockReportsApi;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
    tokenStorage = FakeTokenStorage();
    db = AppDatabase(NativeDatabase.memory());
    dbClosed = false;
    mockAuthApi = MockAuthApi();
    mockReportsApi = MockReportsApi();
    when(
      () => mockReportsApi.getSummary(
        dateFrom: any(named: 'dateFrom'),
        dateTo: any(named: 'dateTo'),
      ),
    ).thenAnswer(
      (_) async => SummaryReportResponseDto(
        dateFrom: DateTime.utc(2026, 12, 11),
        dateTo: DateTime.utc(2026, 12, 11),
        totalRevenue: Decimal.parse('500000.00'),
        totalCost: Decimal.parse('400000.00'),
        grossProfit: Decimal.parse('100000.00'),
        salesCount: 8,
        paymentBreakdown: {'cash': Decimal.parse('500000.00')},
        top10Products: const [],
        negativeStockProducts: const [],
      ),
    );
  });

  tearDown(() async {
    if (!dbClosed) {
      await db.close();
      dbClosed = true;
    }
  });

  ProviderContainer createContainer() {
    return ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        tokenStorageProvider.overrideWithValue(tokenStorage),
        appDatabaseProvider.overrideWithValue(db),
        authApiProvider.overrideWithValue(mockAuthApi),
      ],
    );
  }

  group('AuthController & Logout Guard', () {
    test('blocks cashier logout when unsynced events exist, even with force=true', () async {
      when(
        () => mockAuthApi.login(username: 'cashier', password: 'secret'),
      ).thenAnswer((_) async => _makeTokenResponse(UserRole.cashier));

      final container = createContainer();
      addTearDown(container.dispose);

      await Future<void>.delayed(Duration.zero);
      final ok = await container
          .read(authControllerProvider.notifier)
          .login(username: 'cashier', password: 'secret');
      expect(ok, isTrue);

      final now = DateTime.now().toUtc();
      await db.syncDao.enqueueEventWithDeltas(
        event: SyncOutboxCompanion.insert(
          eventId: 'evt-cashier-1',
          eventType: 'sale',
          payloadJson: '{}',
          occurredAt: now,
          createdAt: now,
        ),
        deltas: const [],
      );

      final blocked = await container
          .read(authControllerProvider.notifier)
          .logout(force: true);
      expect(blocked, isA<LogoutBlockedUnsynced>());
      expect((blocked as LogoutBlockedUnsynced).unsyncedCount, 1);
      expect(await tokenStorage.getAccessToken(), 'access-cashier');
    });

    test('owner can force logout with unsynced events and wipes storage + Drift', () async {
      when(
        () => mockAuthApi.login(username: 'owner', password: 'secret'),
      ).thenAnswer((_) async => _makeTokenResponse(UserRole.owner));

      final container = createContainer();
      addTearDown(container.dispose);

      await Future<void>.delayed(Duration.zero);
      await container
          .read(authControllerProvider.notifier)
          .login(username: 'owner', password: 'secret');

      final now = DateTime.now().toUtc();
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'p1',
          name: 'Choy',
          unitType: 'pcs',
          packageQty: Decimal.one,
          costPrice: Value(Decimal.parse('5000.00')),
          sellingPrice: Decimal.parse('7000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.ten,
          updatedAt: now,
        ),
      ]);
      await db.syncDao.enqueueEventWithDeltas(
        event: SyncOutboxCompanion.insert(
          eventId: 'evt-owner-1',
          eventType: 'sale',
          payloadJson: '{}',
          occurredAt: now,
          createdAt: now,
        ),
        deltas: const [],
      );

      final blocked = await container
          .read(authControllerProvider.notifier)
          .logout();
      expect(blocked, isA<LogoutBlockedUnsynced>());

      final forced = await container
          .read(authControllerProvider.notifier)
          .logout(force: true);
      expect(forced, isA<LogoutSuccess>());
      expect(await tokenStorage.getAccessToken(), isNull);
      expect(await db.syncDao.getUnsyncedCount(), 0);
      expect(await db.productDao.watchActiveProducts().first, isEmpty);
    });

    test('onSessionExpired clears tokens only and preserves sync_outbox', () async {
      await tokenStorage.saveSession(_makeTokenResponse(UserRole.cashier));
      final now = DateTime.now().toUtc();
      await db.syncDao.enqueueEventWithDeltas(
        event: SyncOutboxCompanion.insert(
          eventId: 'evt-keep',
          eventType: 'sale',
          payloadJson: '{}',
          occurredAt: now,
          createdAt: now,
        ),
        deltas: const [],
      );

      final container = createContainer();
      addTearDown(container.dispose);
      await Future<void>.delayed(Duration.zero);

      await container.read(authControllerProvider.notifier).onSessionExpired();

      final authState = container.read(authControllerProvider);
      expect(authState.status, AuthStatus.unauthenticated);
      expect(authState.sessionExpired, isTrue);
      expect(await tokenStorage.getAccessToken(), isNull);
      expect(await db.syncDao.getUnsyncedCount(), 1);
    });

    test('recovers cleanly to unauthenticated when TokenStorage throws on Keystore corruption', () async {
      final corruptStorage = FakeTokenStorage(throwOnRead: true);
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStorageProvider.overrideWithValue(corruptStorage),
          appDatabaseProvider.overrideWithValue(db),
          authApiProvider.overrideWithValue(mockAuthApi),
        ],
      );
      addTearDown(container.dispose);

      container.read(authControllerProvider);
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(authControllerProvider).status,
        AuthStatus.unauthenticated,
      );
    });

    test('cross-user login after session expiry wipes owner cost_price when outbox is empty', () async {
      when(
        () => mockAuthApi.login(username: 'owner', password: 'secret'),
      ).thenAnswer((_) async => _makeTokenResponse(UserRole.owner));
      when(
        () => mockAuthApi.login(username: 'cashier', password: 'secret'),
      ).thenAnswer((_) async => _makeTokenResponse(UserRole.cashier));

      final container = createContainer();
      addTearDown(container.dispose);
      await Future<void>.delayed(Duration.zero);

      await container
          .read(authControllerProvider.notifier)
          .login(username: 'owner', password: 'secret');

      final now = DateTime.now().toUtc();
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'p-secret',
          name: 'Choy',
          unitType: 'pcs',
          packageQty: Decimal.one,
          costPrice: Value(Decimal.parse('5000.00')),
          sellingPrice: Decimal.parse('7000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.ten,
          updatedAt: now,
        ),
      ]);

      await container.read(authControllerProvider.notifier).onSessionExpired();

      final switched = await container
          .read(authControllerProvider.notifier)
          .login(username: 'cashier', password: 'secret');
      expect(switched, isTrue);
      expect(await db.productDao.watchActiveProducts().first, isEmpty);
    });

    test('blocks cross-user login after session expiry if unsynced outbox events exist', () async {
      when(
        () => mockAuthApi.login(username: 'owner', password: 'secret'),
      ).thenAnswer((_) async => _makeTokenResponse(UserRole.owner));
      when(
        () => mockAuthApi.login(username: 'cashier', password: 'secret'),
      ).thenAnswer((_) async => _makeTokenResponse(UserRole.cashier));

      final container = createContainer();
      addTearDown(container.dispose);
      await Future<void>.delayed(Duration.zero);

      await container
          .read(authControllerProvider.notifier)
          .login(username: 'owner', password: 'secret');

      final now = DateTime.now().toUtc();
      await db.syncDao.enqueueEventWithDeltas(
        event: SyncOutboxCompanion.insert(
          eventId: 'evt-owner-unsynced',
          eventType: 'sale',
          payloadJson: '{}',
          occurredAt: now,
          createdAt: now,
        ),
        deltas: const [],
      );

      await container.read(authControllerProvider.notifier).onSessionExpired();

      final switched = await container
          .read(authControllerProvider.notifier)
          .login(username: 'cashier', password: 'secret');
      expect(switched, isFalse);
      expect(
        container.read(authControllerProvider).status,
        AuthStatus.unauthenticated,
      );
      expect(await db.syncDao.getUnsyncedCount(), 1);
      expect(await tokenStorage.getAccessToken(), isNull);
    });
  });

  group('RBAC Navigation & Shell Visibility', () {
    testWidgets('cashier sees 3 tabs and is redirected away from /owner/* routes', (tester) async {
      await tokenStorage.saveSession(_makeTokenResponse(UserRole.cashier));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            tokenStorageProvider.overrideWithValue(tokenStorage),
            appDatabaseProvider.overrideWithValue(db),
            authApiProvider.overrideWithValue(mockAuthApi),
            reportsApiProvider.overrideWithValue(mockReportsApi),
            syncApiProvider.overrideWithValue(MockSyncApi()),
            connectivityWatcherProvider.overrideWithValue(
              FakeOfflineConnectivity(),
            ),
          ],
          child: const SmartInventoryApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('shell_nav_tab_')), findsNWidgets(4));
      expect(find.text(AppStringsUz.tabPos), findsWidgets);
      expect(find.text(AppStringsUz.tabInventory), findsOneWidget);
      expect(find.text(AppStringsUz.tabHistory), findsOneWidget);
      expect(find.text(AppStringsUz.tabDebts), findsOneWidget);
      expect(find.text(AppStringsUz.tabDashboard), findsNothing);
      expect(find.text(AppStringsUz.tabShoppingList), findsNothing);
      expect(find.text(AppStringsUz.grossProfitLabel), findsNothing);
      expect(find.text(AppStringsUz.totalCostLabel), findsNothing);

      final element = tester.element(find.byType(SmartInventoryApp));
      final container = ProviderScope.containerOf(element);
      container.read(appRouterProvider).go('/stock');
      await tester.pumpAndSettle();
      expect(find.text(AppStringsUz.grossProfitLabel), findsNothing);
      expect(find.text(AppStringsUz.totalCostLabel), findsNothing);

      container.read(appRouterProvider).go('/owner/dashboard');
      await tester.pumpAndSettle();

      expect(find.text(AppStringsUz.tabPos), findsWidgets);
      expect(find.text(AppStringsUz.tabDashboard), findsNothing);

      container.read(appRouterProvider).go('/owner/users');
      await tester.pumpAndSettle();
      expect(find.text(AppStringsUz.tabPos), findsWidgets);
      expect(find.text(AppStringsUz.staffManagementTitle), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
      await tester.runAsync(() async {
        await db.close();
        dbClosed = true;
      });
    });

    testWidgets('owner sees all 5 tabs', (tester) async {
      await tokenStorage.saveSession(_makeTokenResponse(UserRole.owner));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            tokenStorageProvider.overrideWithValue(tokenStorage),
            appDatabaseProvider.overrideWithValue(db),
            authApiProvider.overrideWithValue(mockAuthApi),
            reportsApiProvider.overrideWithValue(mockReportsApi),
            syncApiProvider.overrideWithValue(MockSyncApi()),
            connectivityWatcherProvider.overrideWithValue(
              FakeOfflineConnectivity(),
            ),
          ],
          child: const SmartInventoryApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('shell_nav_tab_')), findsNWidgets(5));
      expect(find.text(AppStringsUz.tabDashboard), findsWidgets);
      expect(find.text(AppStringsUz.tabShoppingList), findsOneWidget);
      expect(find.text(AppStringsUz.tabPos), findsOneWidget);
      expect(find.text(AppStringsUz.tabInventory), findsOneWidget);
      expect(find.text(AppStringsUz.tabSettings), findsOneWidget);
      expect(find.text(AppStringsUz.totalRevenueLabel), findsOneWidget);
      expect(find.text(AppStringsUz.totalCostLabel), findsOneWidget);
      expect(find.text(AppStringsUz.grossProfitLabel), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
      await tester.runAsync(() async {
        await db.close();
        dbClosed = true;
      });
    });
  });
}
