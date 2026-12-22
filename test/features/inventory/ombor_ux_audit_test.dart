import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/constants/app_strings_uz.dart';
import 'package:smart_inventory_app/core/theme/app_theme.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/finance_api.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/inventory/presentation/standalone_stock_receipt_screen.dart';
import 'package:smart_inventory_app/features/inventory/presentation/stocktaking_screen.dart';
import 'package:smart_inventory_app/features/inventory/presentation/supplier_debts_and_expiry_screen.dart';
import 'package:smart_inventory_app/features/products/presentation/product_catalog_screen.dart';
import 'package:smart_inventory_app/features/products/presentation/stock_lookup_screen.dart';
import 'package:smart_inventory_app/sync/connectivity_watcher.dart';

class _MockSyncApi extends Mock implements SyncApi {}

class _MockFinanceApi extends Mock implements FinanceApi {}

class _FakeOfflineConnectivity implements ConnectivityWatcher {
  @override
  Future<bool> isOnline() async => false;

  @override
  Stream<bool> get onOnlineChanged => const Stream<bool>.empty();
}

class _FakeOwnerAuth extends AuthController {
  @override
  AuthState build() => AuthState(
    status: AuthStatus.authenticated,
    user: _sessionFor(UserRole.owner).user,
  );
}

class _FakeCashierAuth extends AuthController {
  @override
  AuthState build() => AuthState(
    status: AuthStatus.authenticated,
    user: _sessionFor(UserRole.cashier).user,
  );
}

void _set360dpPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

TokenResponseModel _sessionFor(UserRole role) {
  final now = DateTime.utc(2026, 1, 1);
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
  late AppDatabase db;
  late SharedPreferences prefs;
  var dbClosed = false;

  setUp(() async {
    dbClosed = false;
    SharedPreferences.setMockInitialValues(<String, Object>{
      'device_id': 'android-ux-test',
    });
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase(NativeDatabase.memory());

    final now = DateTime.now().toUtc();
    await db.productDao.upsertProducts([
      LocalProductsCompanion.insert(
        id: 'p-cola',
        name: 'Coca-Cola 1.5L (gazlangan ichimlik)',
        unitType: 'pcs',
        packageName: const Value('blok'),
        packageQty: Decimal.fromInt(6),
        costPrice: Value(Decimal.parse('11500.00')),
        sellingPrice: Decimal.parse('14000.00'),
        minStock: Decimal.fromInt(12),
        serverStock: Decimal.fromInt(18),
        shortCode: const Value('101'),
        updatedAt: now,
      ),
      LocalProductsCompanion.insert(
        id: 'p-sugar',
        name: 'Shakar (Oq)',
        unitType: 'kg',
        packageName: const Value('qop'),
        packageQty: Decimal.fromInt(50),
        costPrice: Value(Decimal.parse('13000.00')),
        sellingPrice: Decimal.parse('12000.00'),
        minStock: Decimal.fromInt(10),
        serverStock: Decimal.fromInt(-2),
        updatedAt: now,
      ),
    ]);
  });

  tearDown(() async {
    if (!dbClosed) {
      await db.close();
    }
  });

  Future<void> disposeTreeAndCloseDb(
    WidgetTester tester, {
    ProviderContainer? container,
  }) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    container?.dispose();
    await tester.runAsync(() async {
      await db.close();
      dbClosed = true;
    });
  }

  testWidgets(
    'ProductCatalogScreen renders 4-tile dock, filters, sort toggle, and quick actions without 360dp overflow',
    (tester) async {
      _set360dpPhoneViewport(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            authControllerProvider.overrideWith(_FakeOwnerAuth.new),
            appDatabaseProvider.overrideWithValue(db),
            syncApiProvider.overrideWithValue(_MockSyncApi()),
            connectivityWatcherProvider.overrideWithValue(
              _FakeOfflineConnectivity(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: ProductCatalogScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 4-tile dock fits cleanly on 360dp
      expect(find.text(AppStringsUz.newProductButton), findsOneWidget);
      expect(find.text('Kirim'), findsOneWidget);
      expect(find.text('Reviziya'), findsOneWidget);
      expect(find.text('Muddat / Qarz'), findsOneWidget);

      // Sort pill cycles cleanly
      expect(find.text('Saralash: A–Z'), findsOneWidget);
      await tester.tap(find.text('Saralash: A–Z'));
      await tester.pump();
      expect(find.text('Saralash: Kam qoldiq'), findsOneWidget);

      // Quick actions sheet opens & shows price + stock without overflow
      await tester.tap(find.byTooltip('Tezkor amallar').first);
      await tester.pumpAndSettle();
      expect(find.text('Narxni tez yangilash'), findsOneWidget);

      await disposeTreeAndCloseDb(tester);
    },
  );

  testWidgets(
    'StockLookupScreen opens cashier quick sheet without leaking costPrice/Tannarx',
    (tester) async {
      _set360dpPhoneViewport(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            authControllerProvider.overrideWith(_FakeCashierAuth.new),
            appDatabaseProvider.overrideWithValue(db),
            syncApiProvider.overrideWithValue(_MockSyncApi()),
            connectivityWatcherProvider.overrideWithValue(
              _FakeOfflineConnectivity(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: StockLookupScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Kirim'), findsOneWidget);
      expect(find.textContaining('Tannarx'), findsNothing);

      // Tap card -> opens cashier quick sheet with Savatga qo'shish & Kirim qilish
      await tester.tap(find.text('Coca-Cola 1.5L (gazlangan ichimlik)'));
      await tester.pumpAndSettle();

      expect(find.text("Savatga qo'shish"), findsOneWidget);
      expect(find.text('Kirim qilish'), findsOneWidget);
      expect(find.textContaining('Tannarx'), findsNothing);

      await disposeTreeAndCloseDb(tester);
    },
  );

  testWidgets(
    'StandaloneStockReceiptScreen & ReceiptLineSheet show AI button in header, unit-aware kg presets, and srok chips at 360dp',
    (tester) async {
      _set360dpPhoneViewport(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            authControllerProvider.overrideWith(_FakeOwnerAuth.new),
            appDatabaseProvider.overrideWithValue(db),
            syncApiProvider.overrideWithValue(_MockSyncApi()),
            connectivityWatcherProvider.overrideWithValue(
              _FakeOfflineConnectivity(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: StandaloneStockReceiptScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Yuk xati (AI) in header + empty state
      expect(find.text(AppStringsUz.aiInvoiceScanButton), findsWidgets);
      expect(find.text("Manfiy qoldiqlar — tez qo'shish:"), findsOneWidget);

      // Open kg product via negative chip -> ReceiptLineSheet shows 50 kg preset & +1 oy chip
      await tester.tap(find.textContaining('Shakar (Oq)'));
      await tester.pumpAndSettle();

      expect(find.text('50 kg'), findsOneWidget);
      expect(find.text('+1 qop'), findsOneWidget);
      expect(find.text('+1 oy'), findsOneWidget);
      expect(find.text("Qo'shish"), findsOneWidget);

      // Pick +1 oy srok and add line -> srok pill appears in receipt line card
      final oneMonthChip = find.text('+1 oy');
      await tester.ensureVisible(oneMonthChip);
      await tester.tap(oneMonthChip);
      await tester.pump();

      final addBtn = find.widgetWithText(FilledButton, "Qo'shish");
      await tester.ensureVisible(addBtn);
      await tester.tap(addBtn);
      await tester.pumpAndSettle();

      expect(find.textContaining('Muddat: '), findsOneWidget);

      await disposeTreeAndCloseDb(tester);
    },
  );

  testWidgets(
    'StocktakingScreen uses Uzbek unit labels, clear selection, and live diff at 360dp',
    (tester) async {
      _set360dpPhoneViewport(tester);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            authControllerProvider.overrideWith(_FakeOwnerAuth.new),
            appDatabaseProvider.overrideWithValue(db),
            syncApiProvider.overrideWithValue(_MockSyncApi()),
            connectivityWatcherProvider.overrideWithValue(
              _FakeOfflineConnectivity(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: StocktakingScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Negative stock section lets owner pick Shakar (Oq)
      await tester.tap(find.text('Shakar (Oq)'));
      await tester.pumpAndSettle();

      expect(find.text('Haqiqiy qoldiq (kg)'), findsOneWidget);
      expect(find.text('+5'), findsOneWidget);

      await tester.tap(find.text('+5'));
      await tester.pump();
      expect(find.text('+7 kg'), findsOneWidget);

      // Clear selection returns to list
      await tester.tap(find.byTooltip(AppStringsUz.cancel));
      await tester.pumpAndSettle();
      expect(find.text('Haqiqiy qoldiq (kg)'), findsNothing);

      await disposeTreeAndCloseDb(tester);
    },
  );

  testWidgets(
    'SupplierDebtsAndExpiryScreen renders both tabs cleanly at 360dp and respects backRoute',
    (tester) async {
      _set360dpPhoneViewport(tester);

      final mockFinance = _MockFinanceApi();
      when(() => mockFinance.getExpiringBatches(days: any(named: 'days')))
          .thenAnswer(
        (_) async => [
          ExpiringBatchDto(
            receiptItemId: 'ri-1',
            productId: 'p-cola',
            productName: 'Sut 1L (Tabiiy)',
            unitType: 'pcs',
            batchQty: Decimal.fromInt(10),
            currentStock: Decimal.fromInt(8),
            expiryDate: DateTime.now().add(const Duration(days: 2)),
            daysLeft: 2,
          ),
        ],
      );
      when(() => mockFinance.getSupplierDebts()).thenAnswer(
        (_) async => SupplierDebtsDto(
          totalSupplierDebt: Decimal.fromInt(200000),
          items: [
            SupplierDebtReceiptDto(
              receiptId: 'r-1',
              supplierNote: "Qo'yliq Ulgurji",
              totalCost: Decimal.fromInt(500000),
              paidAmount: Decimal.fromInt(300000),
              remainingDebt: Decimal.fromInt(200000),
              paymentStatus: 'partial',
              receivedAt: DateTime.utc(2026, 12, 10),
            ),
          ],
        ),
      );

      final router = GoRouter(
        initialLocation: '/owner/inventory/alerts?from=inventory',
        routes: [
          GoRoute(
            path: '/owner/inventory',
            builder: (_, _) => const Scaffold(body: Text('OwnerInventoryPage')),
          ),
          GoRoute(
            path: '/owner/inventory/alerts',
            builder: (_, state) => Scaffold(
              body: SupplierDebtsAndExpiryScreen(
                backRoute: state.uri.queryParameters['from'] == 'inventory'
                    ? '/owner/inventory'
                    : '/owner/dashboard',
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [financeApiProvider.overrideWithValue(mockFinance)],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sut 1L (Tabiiy)'), findsOneWidget);
      expect(find.text('1 ta muddati yaqin'), findsOneWidget);

      await tester.tap(find.text('Yetkazib beruvchi qarzlari'));
      await tester.pumpAndSettle();

      expect(find.text('1 ta ochiq qarz'), findsOneWidget);
      expect(find.text("Qo'yliq Ulgurji"), findsOneWidget);

      // Open pay dialog and verify quick chips
      await tester.tap(find.text("To'lov"));
      await tester.pumpAndSettle();
      expect(find.text('50%'), findsOneWidget);
      expect(find.text("To'liq"), findsOneWidget);

      await tester.tap(find.text('Bekor qilish'));
      await tester.pumpAndSettle();

      // Back button navigates to /owner/inventory
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      expect(find.text('OwnerInventoryPage'), findsOneWidget);

      await disposeTreeAndCloseDb(tester);
    },
  );
}
