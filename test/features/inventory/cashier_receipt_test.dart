import 'package:decimal/decimal.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/app_router.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/inventory/domain/receipt_models.dart';
import 'package:smart_inventory_app/features/inventory/presentation/inventory_controller.dart';
import 'package:smart_inventory_app/features/products/presentation/stock_lookup_screen.dart';
import 'package:smart_inventory_app/sync/connectivity_watcher.dart';

class _FakeCashierAuth extends AuthController {
  @override
  AuthState build() {
    final now = DateTime.utc(2026, 1, 1);
    return AuthState(
      status: AuthStatus.authenticated,
      user: UserModel(
        id: 'cashier-1',
        username: 'kassa1',
        fullName: 'Sotuvchi',
        role: UserRole.cashier,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }
}

class _FakeOfflineConnectivity implements ConnectivityWatcher {
  @override
  Future<bool> isOnline() async => false;

  @override
  Stream<bool> get onOnlineChanged => const Stream<bool>.empty();
}

class _FakeSyncApi implements SyncApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;
  var dbClosed = false;

  setUp(() async {
    dbClosed = false;
    SharedPreferences.setMockInitialValues(<String, Object>{
      'device_id': 'cashier-test-dev',
    });
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    if (!dbClosed) {
      await db.close();
    }
  });

  testWidgets('Cashier can open /inventory/receipt while /owner/* redirects', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        appDatabaseProvider.overrideWithValue(db),
        syncApiProvider.overrideWithValue(_FakeSyncApi()),
        connectivityWatcherProvider.overrideWithValue(_FakeOfflineConnectivity()),
        authControllerProvider.overrideWith(_FakeCashierAuth.new),
      ],
    );
    addTearDown(container.dispose);

    final router = container.read(appRouterProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    router.go('/inventory/receipt');
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/inventory/receipt',
    );

    router.go('/owner/inventory/stocktaking');
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, '/pos');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(() async {
      await db.close();
      dbClosed = true;
    });
  });

  test(
    'InventoryController allows submitOfflineReceipt for cashier but blocks stocktaking',
    () async {
      final now = DateTime.now().toUtc();
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'p-1',
          name: 'Choy',
          unitType: 'pcs',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('12000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.fromInt(5),
          updatedAt: now,
        ),
      ]);

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          syncApiProvider.overrideWithValue(_FakeSyncApi()),
          connectivityWatcherProvider.overrideWithValue(
            _FakeOfflineConnectivity(),
          ),
          authControllerProvider.overrideWith(_FakeCashierAuth.new),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(inventoryControllerProvider);
      final res = await ctrl.submitOfflineReceipt(
        lines: [
          ReceiptLineDraft(
            productId: 'p-1',
            productName: 'Choy',
            unitType: 'pcs',
            packageQty: Decimal.one,
            inputMode: ReceiptInputMode.unit,
            inputQty: Decimal.fromInt(3),
            inputCost: Decimal.fromInt(9000),
          ),
        ],
        supplierNote: 'Bozor',
      );
      expect(res.status, ReceiptSubmitStatus.queuedOffline);
      expect(await db.syncDao.getUnsyncedCount(), 1);

      await expectLater(
        ctrl.submitStocktakingAdjustment(
          productId: 'p-1',
          actualQty: Decimal.fromInt(8),
          note: 'Reviziya',
        ),
        throwsA(isA<InventoryOperationException>()),
      );
    },
  );

  testWidgets('StockLookupScreen displays Kirim button', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          syncApiProvider.overrideWithValue(_FakeSyncApi()),
          connectivityWatcherProvider.overrideWithValue(
            _FakeOfflineConnectivity(),
          ),
          authControllerProvider.overrideWith(_FakeCashierAuth.new),
        ],
        child: const MaterialApp(home: Scaffold(body: StockLookupScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kirim'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(() async {
      await db.close();
      dbClosed = true;
    });
  });
}
