import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/constants/app_strings_uz.dart';
import 'package:smart_inventory_app/core/security/token_storage.dart';
import 'package:smart_inventory_app/core/theme/app_theme.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/local/daos/product_dao.dart';
import 'package:smart_inventory_app/data/remote/finance_api.dart';
import 'package:smart_inventory_app/data/remote/sales_api.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/pos/presentation/checkout_sheet.dart';
import 'package:smart_inventory_app/features/pos/presentation/dumb_scale_sheet.dart';
import 'package:smart_inventory_app/features/pos/presentation/pos_controller.dart';
import 'package:smart_inventory_app/features/pos/presentation/pos_screen.dart';
import 'package:smart_inventory_app/features/sales/presentation/sale_detail_screen.dart';
import 'package:smart_inventory_app/sync/connectivity_watcher.dart';

class _MockSyncApi extends Mock implements SyncApi {}

class _FakeFinanceApi implements FinanceApi {
  _FakeFinanceApi(this.customers);

  final List<DebtCustomerDto> customers;

  @override
  Future<DebtCustomersListDto> listDebtCustomers({
    String? search,
    bool onlyWithBalance = false,
  }) async {
    return DebtCustomersListDto(
      customers: customers,
      totalReceivable: Decimal.zero,
      debtorsCount: customers.length,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSalesApi implements SalesApi {
  _FakeSalesApi(this._sale);

  final RemoteSaleDto _sale;

  @override
  Future<RemoteSaleDto> getSale(String saleId) async => _sale;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

TokenResponseModel _buildSession({UserRole role = UserRole.owner}) {
  final now = DateTime.now().toUtc();
  return TokenResponseModel(
    accessToken: 'tok',
    refreshToken: 'ref',
    tokenType: 'bearer',
    expiresIn: 1800,
    user: UserModel(
      id: 'u-1',
      username: 'tester',
      fullName: 'Test User',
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

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'device_id': 'android-audit-test',
    });
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> unmountAndFlush(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  }

  testWidgets(
    'CheckoutSheet preserves debt_customer_id and combines note when typing remark',
    (tester) async {
      final now = DateTime.now().toUtc();
      late ProductWithEffectiveStock product;
      await tester.runAsync(() async {
        await db.productDao.upsertProducts([
          LocalProductsCompanion.insert(
            id: 'p-1',
            name: 'Choy',
            unitType: 'pcs',
            packageQty: Decimal.one,
            sellingPrice: Decimal.parse('30000.00'),
            minStock: Decimal.one,
            serverStock: Decimal.fromInt(20),
            updatedAt: now,
          ),
        ]);
        product = (await db.productDao.watchProductById('p-1').first)!;
      });

      final customer = DebtCustomerDto(
        id: 'cust-42',
        fullName: 'Akmal aka',
        phone: '+998901234567',
        currentBalance: Decimal.parse('15000.00'),
        createdAt: now,
        updatedAt: now,
      );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStorageProvider.overrideWithValue(_FakeTokenStorage(_buildSession())),
          appDatabaseProvider.overrideWithValue(db),
          financeApiProvider.overrideWithValue(_FakeFinanceApi([customer])),
          syncApiProvider.overrideWithValue(_MockSyncApi()),
          connectivityWatcherProvider.overrideWithValue(
            _FakeOfflineConnectivity(),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      container.read(authControllerProvider);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      container.read(posControllerProvider.notifier).addUnitProduct(product);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    onPressed: () => showCheckoutSheet(ctx),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Nasiya'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      await tester.tap(
        find.descendant(
          of: find.byType(ChoiceChip),
          matching: find.textContaining('Akmal aka'),
        ),
      );
      await tester.pump();

      final noteFinder = find.widgetWithText(TextField, 'Izoh (ixtiyoriy)');
      expect(noteFinder, findsOneWidget);
      await tester.enterText(noteFinder, "Ertaga to'laydi");
      await tester.pump();

      final finishBtn = find.text(AppStringsUz.finishSaleButton);
      await tester.ensureVisible(finishBtn);
      await tester.tap(finishBtn);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();

      final outboxRows = await tester.runAsync(() => db.select(db.syncOutbox).get());
      expect(outboxRows, hasLength(1));
      final payload = jsonDecode(outboxRows!.first.payloadJson) as Map<String, dynamic>;
      expect(payload['debt_customer_id'], 'cust-42');
      expect(payload['note'], "Akmal aka • Ertaga to'laydi");

      await unmountAndFlush(tester);
    },
  );

  testWidgets(
    'CheckoutSheet formats cash chip & mixed split and validates mixed overflow immediately',
    (tester) async {
      final now = DateTime.now().toUtc();
      late ProductWithEffectiveStock product;
      await tester.runAsync(() async {
        await db.productDao.upsertProducts([
          LocalProductsCompanion.insert(
            id: 'p-2',
            name: 'Kola 2L',
            unitType: 'pcs',
            packageQty: Decimal.one,
            sellingPrice: Decimal.parse('30000.00'),
            minStock: Decimal.one,
            serverStock: Decimal.fromInt(20),
            updatedAt: now,
          ),
        ]);
        product = (await db.productDao.watchProductById('p-2').first)!;
      });

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStorageProvider.overrideWithValue(_FakeTokenStorage(_buildSession())),
          appDatabaseProvider.overrideWithValue(db),
          financeApiProvider.overrideWithValue(_FakeFinanceApi(const [])),
          syncApiProvider.overrideWithValue(_MockSyncApi()),
          connectivityWatcherProvider.overrideWithValue(
            _FakeOfflineConnectivity(),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(posControllerProvider.notifier).addUnitProduct(product);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    onPressed: () => showCheckoutSheet(ctx),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Tap 50 000 so'm cash suggestion chip -> formatted with thousands space.
      await tester.tap(find.widgetWithText(ActionChip, "50 000 so'm"));
      await tester.pump();
      final cashField = tester.widget<TextField>(
        find.widgetWithText(TextField, AppStringsUz.cashReceivedLabel),
      );
      expect(cashField.controller?.text, '50 000');

      // Switch to Aralash -> typing 10 000 fills counterpart as '20 000'.
      await tester.tap(find.text('Aralash'));
      await tester.pump();
      await tester.enterText(
        find.widgetWithText(TextField, "Karta (so'm)"),
        '10000',
      );
      await tester.pump();
      final naqdField = tester.widget<TextField>(
        find.widgetWithText(TextField, "Naqd (so'm)"),
      );
      expect(naqdField.controller?.text, '20 000');

      // Entering >= total shows immediate validation error and zeros counterpart.
      await tester.enterText(
        find.widgetWithText(TextField, "Karta (so'm)"),
        '30000',
      );
      await tester.pump();
      expect(
        tester.widget<TextField>(find.widgetWithText(TextField, "Naqd (so'm)"))
            .controller
            ?.text,
        '0',
      );
      expect(
        find.text("Aralash to'lovda har ikki qism 0 dan katta bo'lishi kerak"),
        findsOneWidget,
      );

      await unmountAndFlush(tester);
    },
  );

  testWidgets(
    'DumbScaleSheet formats initialLineTotal and syncs value across mode switches',
    (tester) async {
      final now = DateTime.now().toUtc();
      final entry = ProductWithEffectiveStock(
        product: LocalProduct(
          id: 'p-kg',
          name: 'Raffaello',
          unitType: 'kg',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('70000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.fromInt(5),
          isQuickPick: false,
          version: 1,
          updatedAt: now,
        ),
        effectiveStock: Decimal.fromInt(5),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Column(
                children: [
                  ElevatedButton(
                    onPressed: () => showDumbScaleSheet(ctx, entry),
                    child: const Text('NewScale'),
                  ),
                  ElevatedButton(
                    onPressed: () => showDumbScaleSheet(
                      ctx,
                      entry,
                      initialLineTotal: Decimal.parse('10000.00'),
                      initialEnteredByPrice: true,
                    ),
                    child: const Text('EditScale'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // Edit mode pre-formats initialLineTotal with thousands space.
      await tester.tap(find.text('EditScale'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<TextField>(
          find.widgetWithText(TextField, AppStringsUz.dumbScaleModePrice),
        ).controller?.text,
        '10 000',
      );
      Navigator.of(tester.element(find.text(AppStringsUz.save))).pop();
      await tester.pumpAndSettle();

      // Enter 14 000 in Summa mode at 70 000/kg -> switch to Og'irlik pre-fills '0.2'.
      await tester.tap(find.text('NewScale'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(
        find.widgetWithText(TextField, AppStringsUz.dumbScaleModePrice),
        '14000',
      );
      await tester.pump();
      await tester.tap(find.text(AppStringsUz.dumbScaleModeWeight));
      await tester.pump();
      expect(
        tester.widget<TextField>(
          find.widgetWithText(TextField, AppStringsUz.dumbScaleModeWeight),
        ).controller?.text,
        '0.2',
      );

      await unmountAndFlush(tester);
    },
  );

  testWidgets(
    'PosScreen shows Barcha tovarlar fallback and cancels search debounce on tap',
    (tester) async {
      final now = DateTime.now().toUtc();
      await tester.runAsync(() async {
        await db.productDao.upsertProducts([
          LocalProductsCompanion.insert(
            id: 'qp-1',
            name: 'Patir Non',
            unitType: 'pcs',
            packageQty: Decimal.one,
            sellingPrice: Decimal.parse('5000.00'),
            minStock: Decimal.one,
            serverStock: Decimal.ten,
            isQuickPick: const Value(true),
            updatedAt: now,
          ),
          LocalProductsCompanion.insert(
            id: 'cat-1',
            name: 'Raffaello',
            unitType: 'kg',
            packageQty: Decimal.one,
            sellingPrice: Decimal.parse('70000.00'),
            minStock: Decimal.one,
            serverStock: Decimal.fromInt(5),
            isQuickPick: const Value(false),
            updatedAt: now,
          ),
          LocalProductsCompanion.insert(
            id: 'cat-2',
            name: 'Olma',
            unitType: 'pcs',
            packageQty: Decimal.one,
            sellingPrice: Decimal.parse('12000.00'),
            minStock: Decimal.one,
            serverStock: Decimal.fromInt(15),
            isQuickPick: const Value(false),
            updatedAt: now,
          ),
        ]);
      });

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStorageProvider.overrideWithValue(_FakeTokenStorage(_buildSession())),
          appDatabaseProvider.overrideWithValue(db),
          syncApiProvider.overrideWithValue(_MockSyncApi()),
          connectivityWatcherProvider.overrideWithValue(
            _FakeOfflineConnectivity(),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: PosScreen()),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      expect(find.text('Tezkor tugmalar'), findsOneWidget);
      expect(find.text('Barcha tovarlar'), findsOneWidget);
      expect(find.text('2 xil'), findsOneWidget);
      expect(find.text('Raffaello'), findsOneWidget);
      expect(find.text('Olma'), findsOneWidget);

      // Search for Olma, tap it, and wait past debounce to confirm query stays cleared.
      final searchField = find.byType(TextField).first;
      await tester.enterText(searchField, 'olma');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      // Queue another keystroke debounce right before tapping result.
      await tester.tap(find.text('Olma').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(container.read(posControllerProvider).searchQuery, isEmpty);
      expect(container.read(posControllerProvider).items, hasLength(1));
      expect(find.text('Savat • 1 xil'), findsOneWidget);

      await unmountAndFlush(tester);
    },
  );

  test(
    'PosController ignores non-active deltas on revalidation and clamps weighted qty >= 0.001 kg',
    () async {
      final now = DateTime.now().toUtc();
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'p-reval',
          name: 'Yong\'oq',
          unitType: 'kg',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('10000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.fromInt(10),
          updatedAt: now,
        ),
      ]);

      await db.into(db.pendingStockDeltas).insert(
            PendingStockDeltasCompanion.insert(
              eventId: 'ev-active',
              productId: 'p-reval',
              delta: Decimal.parse('-2.000'),
              state: const Value('active'),
            ),
          );
      await db.into(db.pendingStockDeltas).insert(
            PendingStockDeltasCompanion.insert(
              eventId: 'ev-ignored',
              productId: 'p-reval',
              delta: Decimal.parse('-7.000'),
              state: const Value('failed'),
            ),
          );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStorageProvider.overrideWithValue(_FakeTokenStorage(_buildSession())),
          appDatabaseProvider.overrideWithValue(db),
          syncApiProvider.overrideWithValue(_MockSyncApi()),
          connectivityWatcherProvider.overrideWithValue(
            _FakeOfflineConnectivity(),
          ),
        ],
      );
      addTearDown(container.dispose);

      final entry = (await db.productDao.watchProductById('p-reval').first)!;
      container.read(posControllerProvider.notifier).addWeightedProduct(
            entry,
            quantity: Decimal.parse('0.010'),
            lineTotal: Decimal.parse('100.00'),
            enteredByPrice: true,
          );

      // Jump sellingPrice massively so 100 / 500000 = 0.0002 -> rounds to 0.000 (< 0.001).
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'p-reval',
          name: 'Yong\'oq',
          unitType: 'kg',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('500000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.fromInt(10),
          updatedAt: now.add(const Duration(seconds: 5)),
        ),
      ]);

      final report = await container
          .read(posControllerProvider.notifier)
          .revalidateCartAgainstCatalog();
      expect(report.priceChanges, hasLength(1));
      // Only active delta (-2) applied -> effectiveStock = 10 - 2 = 8 (failed -7 ignored).
      expect(
        container.read(posControllerProvider).items.single.effectiveStock,
        Decimal.fromInt(8),
      );

      await container
          .read(posControllerProvider.notifier)
          .applyFreshCatalogPrices();
      final updatedItem = container.read(posControllerProvider).items.single;
      expect(updatedItem.effectiveStock, Decimal.fromInt(8));
      expect(updatedItem.quantity, Decimal.parse('0.001'));
      expect(updatedItem.lineTotal, Decimal.parse('500.00'));
      expect(updatedItem.enteredByPrice, isFalse);
    },
  );

  testWidgets(
    'ReturnSheet rejects fractional return quantity for pcs items via QuantityPolicy',
    (tester) async {
      final now = DateTime.now().toUtc();
      await tester.runAsync(() async {
        await db.into(db.localSales).insert(
              LocalSalesCompanion.insert(
                id: 'sale-ret-1',
                totalAmount: Decimal.parse('20000.00'),
                paymentType: 'cash',
                soldAt: now,
                syncStatus: const Value('synced'),
              ),
            );
        await db.into(db.localSaleItems).insert(
              LocalSaleItemsCompanion.insert(
                id: 'sitem-1',
                saleId: 'sale-ret-1',
                productId: 'p-pcs',
                productNameSnapshot: 'Kola',
                unitTypeSnapshot: 'pcs',
                quantity: Decimal.fromInt(2),
                unitPrice: Decimal.parse('10000.00'),
                lineTotal: Decimal.parse('20000.00'),
              ),
            );
      });

      final remoteSale = RemoteSaleDto(
        id: 'sale-ret-1',
        cashierId: 'u-1',
        deviceId: 'android-65c7e2a1-4c71-427e-b59d-6830189bd58d',
        totalAmount: Decimal.parse('20000.00'),
        paymentType: 'cash',
        isReturned: false,
        soldAt: now,
        syncedAt: now,
        items: [
          RemoteSaleItemDto(
            id: 'sitem-1',
            productId: 'p-pcs',
            productName: 'Kola',
            unitType: 'pcs',
            quantity: Decimal.fromInt(2),
            returnedQuantity: Decimal.zero,
            unitPrice: Decimal.parse('10000.00'),
            lineTotal: Decimal.parse('20000.00'),
          ),
        ],
      );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStorageProvider.overrideWithValue(_FakeTokenStorage(_buildSession())),
          appDatabaseProvider.overrideWithValue(db),
          salesApiProvider.overrideWithValue(_FakeSalesApi(remoteSale)),
          syncApiProvider.overrideWithValue(_MockSyncApi()),
          connectivityWatcherProvider.overrideWithValue(
            _FakeOfflineConnectivity(),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: SaleDetailScreen(saleId: 'sale-ret-1'),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      // Verify shortened device ID and cloud_done_outlined icon.
      expect(find.textContaining('android-65c7…bd58d'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_done_outlined), findsOneWidget);

      await tester.tap(find.text(AppStringsUz.returnAction));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Inject fractional value directly to verify submit-time QuantityPolicy validation.
      final qtyField = tester.widget<TextField>(find.byType(TextField).first);
      qtyField.controller!.text = '1.5';
      await tester.pump();

      await tester.tap(find.widgetWithText(FilledButton, AppStringsUz.returnAction));
      await tester.pump();

      expect(
        find.text('Dona mahsulot uchun faqat butun son kiriting'),
        findsOneWidget,
      );

      await unmountAndFlush(tester);
    },
  );
}
