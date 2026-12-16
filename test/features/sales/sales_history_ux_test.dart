import 'package:decimal/decimal.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/constants/app_strings_uz.dart';
import 'package:smart_inventory_app/core/theme/app_theme.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/sales_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/sales/presentation/sale_detail_screen.dart';
import 'package:smart_inventory_app/features/sales/presentation/sales_controller.dart';
import 'package:smart_inventory_app/features/sales/presentation/sales_history_screen.dart';
import 'package:smart_inventory_app/features/sales/presentation/write_off_screen.dart';

class _FakeOwnerAuth extends AuthController {
  @override
  AuthState build() => _session(UserRole.owner);

  AuthState _session(UserRole role) {
    final now = DateTime.utc(2026, 1, 1);
    return AuthState(
      status: AuthStatus.authenticated,
      user: UserModel(
        id: 'owner-1',
        username: 'owner',
        fullName: 'Egasi',
        role: role,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }
}

class _FakeCashierAuth extends _FakeOwnerAuth {
  @override
  AuthState build() => _session(UserRole.cashier);
}

class _FakeSalesApi implements SalesApi {
  _FakeSalesApi(this.rows);

  final List<RemoteSaleDto> rows;
  String? lastPaymentType;
  DateTime? lastDateFrom;
  DateTime? lastDateTo;

  @override
  Future<List<RemoteSaleDto>> listSales({
    DateTime? dateFrom,
    DateTime? dateTo,
    String? paymentType,
    String? search,
    int limit = 50,
    int offset = 0,
  }) async {
    lastDateFrom = dateFrom;
    lastDateTo = dateTo;
    lastPaymentType = paymentType;
    if (paymentType == null) return rows;
    return rows.where((r) => r.paymentType == paymentType).toList();
  }

  @override
  Future<RemoteSaleDto> getSale(String saleId) async {
    return rows.firstWhere((r) => r.id == saleId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

RemoteSaleDto _sale({
  required String id,
  required String payment,
  required String amount,
  required String cost,
  bool partialReturn = false,
}) {
  final now = DateTime.now().toUtc();
  return RemoteSaleDto(
    id: id,
    cashierId: 'c1',
    cashierName: 'Ali Valiyev',
    deviceId: 'dev-1',
    totalAmount: Decimal.parse(amount),
    totalCost: Decimal.parse(cost),
    paymentType: payment,
    note: id == 'aaaa112222' ? 'Akmal aka uchun' : null,
    isReturned: false,
    soldAt: now,
    syncedAt: now,
    items: [
      RemoteSaleItemDto(
        id: '$id-1',
        productId: 'p1',
        productName: 'Non',
        unitType: 'pcs',
        quantity: Decimal.one,
        returnedQuantity: partialReturn ? Decimal.one : Decimal.zero,
        unitPrice: Decimal.parse(amount),
        unitCostSnapshot: Decimal.parse(cost),
        lineTotal: Decimal.parse(amount),
      ),
    ],
  );
}

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'device_id': 'sales-ux-test',
    });
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Widget harness(ProviderContainer container) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: SalesHistoryScreen()),
      ),
    );
  }

  testWidgets(
    'sales history keeps one header, grouped receipts and owner profit',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final api = _FakeSalesApi([
        _sale(
          id: 'aaaa112222',
          payment: 'cash',
          amount: '125000',
          cost: '80000',
        ),
        _sale(
          id: 'bbbb334444',
          payment: 'card',
          amount: '250000',
          cost: '150000',
          partialReturn: true,
        ),
      ]);

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          salesApiProvider.overrideWithValue(api),
          authControllerProvider.overrideWith(_FakeOwnerAuth.new),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(harness(container));
      await tester.pumpAndSettle();

      // The page title lives only in the shell AppBar now; no duplicated "Cheklar".
      expect(find.text('Cheklar'), findsNothing);
      expect(find.textContaining('Bugun • 2 ta chek'), findsOneWidget);
      expect(find.textContaining('Foyda: +'), findsOneWidget);
      expect(find.textContaining('#AAAA11'), findsOneWidget);
      expect(find.textContaining('#BBBB33'), findsOneWidget);
      expect(find.text('Qisman'), findsOneWidget);
      expect(find.text('Izoh: Akmal aka uchun'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'payment filter is one tap from the toolbar and cashiers see no profit',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final api = _FakeSalesApi([
        _sale(
          id: 'aaaa112222',
          payment: 'cash',
          amount: '125000',
          cost: '80000',
        ),
        _sale(
          id: 'bbbb334444',
          payment: 'card',
          amount: '250000',
          cost: '150000',
        ),
      ]);

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          salesApiProvider.overrideWithValue(api),
          authControllerProvider.overrideWith(_FakeCashierAuth.new),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(harness(container));
      await tester.pumpAndSettle();

      expect(find.textContaining('Foyda'), findsNothing);

      await tester.tap(find.byTooltip('To\'lov turi bo\'yicha filtr'));
      await tester.pumpAndSettle();
      expect(find.text('To\'lov turi'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Karta'));
      await tester.pumpAndSettle();

      expect(api.lastPaymentType, 'card');
      expect(find.textContaining('#AAAA11'), findsNothing);
      expect(find.textContaining('#BBBB33'), findsOneWidget);
      // The active filter stays visible as a removable chip.
      expect(find.widgetWithText(InputChip, 'Karta'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SaleDetailScreen shows profit for owner, hides for cashier, and ReturnSheet 1-tap Maks computes refund',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final sale = _sale(
        id: 'cccc556677',
        payment: 'cash',
        amount: '125000',
        cost: '80000',
      );
      final api = _FakeSalesApi([sale]);

      // Cashier must never see Chek foydasi or Tannarx
      final cashierContainer = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          salesApiProvider.overrideWithValue(api),
          authControllerProvider.overrideWith(_FakeCashierAuth.new),
        ],
      );
      addTearDown(cashierContainer.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: cashierContainer,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: SaleDetailScreen(saleId: 'cccc556677')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Chek #CCCC55'), findsOneWidget);
      expect(find.textContaining('Chek foydasi'), findsNothing);
      expect(find.textContaining('Tannarx'), findsNothing);

      // Owner sees profit & cost and can open ReturnSheet with 1-tap Maks
      final ownerContainer = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          salesApiProvider.overrideWithValue(api),
          authControllerProvider.overrideWith(_FakeOwnerAuth.new),
        ],
      );
      addTearDown(ownerContainer.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: ownerContainer,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: SaleDetailScreen(saleId: 'cccc556677')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Chek foydasi: +45 000'), findsOneWidget);
      expect(
        find.textContaining('Tannarx: 80 000'),
        findsAtLeastNWidgets(1),
      );

      await tester.tap(find.text(AppStringsUz.returnAction));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Maks'));
      await tester.pump();
      expect(find.text('Qaytariladigan summa'), findsOneWidget);
      expect(find.text("125 000 so'm"), findsAtLeastNWidgets(1));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'WriteOffScreen shows empty prompt and Uzbek unit label when product selected',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime.now().toUtc();
      await tester.runAsync(() async {
        await db.productDao.upsertProducts([
          LocalProductsCompanion.insert(
            id: 'wo-1',
            name: 'Sut 1L',
            unitType: 'pcs',
            packageQty: Decimal.one,
            sellingPrice: Decimal.parse('12000.00'),
            minStock: Decimal.one,
            serverStock: Decimal.ten,
            updatedAt: now,
          ),
        ]);
      });

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          authControllerProvider.overrideWith(_FakeOwnerAuth.new),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: WriteOffScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tovarni tanlang'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, AppStringsUz.searchProductHint),
        'Sut',
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      await tester.tap(find.text('Sut 1L'));
      await tester.pump();

      expect(find.text('Miqdor (dona)'), findsOneWidget);
      expect(find.text('Miqdor (pcs)'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'returning from SaleDetailScreen preserves selected past period and custom range',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final api = _FakeSalesApi([
        _sale(
          id: 'aaaa112222',
          payment: 'cash',
          amount: '125000',
          cost: '80000',
        ),
      ]);

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          salesApiProvider.overrideWithValue(api),
          authControllerProvider.overrideWith(_FakeOwnerAuth.new),
        ],
      );
      addTearDown(container.dispose);

      final router = GoRouter(
        initialLocation: '/sales',
        routes: [
          GoRoute(
            path: '/sales',
            builder: (context, state) => Scaffold(
              body: SalesHistoryScreen(
                initialPayment: state.uri.queryParameters['payment'],
                initialPeriod: state.uri.queryParameters['period'],
              ),
            ),
          ),
          GoRoute(
            path: '/sales/:saleId',
            builder: (context, state) => Scaffold(
              body: SaleDetailScreen(
                saleId: state.pathParameters['saleId']!,
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Kecha (yesterday)
      await tester.tap(find.widgetWithText(ChoiceChip, 'Kecha'));
      await tester.pumpAndSettle();

      final now = DateTime.now();
      final yesterday = DateTime(now.year, now.month, now.day)
          .subtract(const Duration(days: 1));
      expect(api.lastDateFrom, yesterday);
      expect(api.lastDateTo, yesterday);
      expect(find.textContaining('Kecha • 1 ta chek'), findsOneWidget);

      // Open receipt detail -> disposes SalesHistoryScreen
      await tester.tap(find.textContaining('#AAAA11'));
      await tester.pumpAndSettle();
      expect(find.text('Chek #AAAA11'), findsOneWidget);

      // Tap back -> returns to SalesHistoryScreen and keeps Kecha
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();

      expect(api.lastDateFrom, yesterday);
      expect(api.lastDateTo, yesterday);
      expect(find.textContaining('Kecha • 1 ta chek'), findsOneWidget);

      // Also verify custom date range survives detail round-trip
      final customStart = DateTime(now.year, now.month, now.day)
          .subtract(const Duration(days: 5));
      final customEnd = DateTime(now.year, now.month, now.day)
          .subtract(const Duration(days: 3));
      container.read(salesHistoryFilterProvider.notifier).setPeriod(
            SalesPeriod.custom,
            customFrom: customStart,
            customTo: customEnd,
          );
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('#AAAA11'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();

      expect(api.lastDateFrom, customStart);
      expect(api.lastDateTo, customEnd);
      expect(container.read(salesHistoryFilterProvider).period, SalesPeriod.custom);
      expect(tester.takeException(), isNull);
    },
  );
}
