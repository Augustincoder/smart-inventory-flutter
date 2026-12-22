import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/network/api_exception.dart';
import 'package:smart_inventory_app/core/network/financial_error_helper.dart';
import 'package:smart_inventory_app/core/theme/app_theme.dart';
import 'package:smart_inventory_app/core/utils/phone_utils.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/finance_api.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/finance/presentation/cash_and_expenses_screen.dart';
import 'package:smart_inventory_app/features/finance/presentation/debt_ledger_screen.dart';
import 'package:smart_inventory_app/features/sales/presentation/write_off_screen.dart';
import 'package:smart_inventory_app/sync/connectivity_watcher.dart';

class _MockDio extends Mock implements Dio {}

class _MockFinanceApi extends Mock implements FinanceApi {}

class _MockSyncApi extends Mock implements SyncApi {}

class _FakeOfflineConnectivity implements ConnectivityWatcher {
  @override
  Future<bool> isOnline() async => false;

  @override
  Stream<bool> get onOnlineChanged => const Stream<bool>.empty();
}

class _FakeOwnerAuth extends AuthController {
  @override
  AuthState build() {
    final now = DateTime.utc(2026, 1, 1);
    return AuthState(
      status: AuthStatus.authenticated,
      user: UserModel(
        id: 'u-owner',
        username: 'owner',
        fullName: 'Egasi',
        role: UserRole.owner,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }
}

void main() {
  setUpAll(() {
    registerFallbackValue(Decimal.zero);
    registerFallbackValue(Options());
  });

  group('PhoneUtils (DEBT-03)', () {
    test('normalizes, validates, and formats Uzbek numbers', () {
      expect(PhoneUtils.normalizeUzPhone('90 123-45-67'), '+998901234567');
      expect(PhoneUtils.normalizeUzPhone('998901234567'), '+998901234567');
      expect(PhoneUtils.normalizeUzPhone('+998 (90) 123 45 67'), '+998901234567');
      expect(PhoneUtils.normalizeUzPhone('   '), isNull);

      expect(PhoneUtils.validateUzPhone(''), isNull);
      expect(PhoneUtils.validateUzPhone('90 123 45 67'), isNull);
      expect(PhoneUtils.validateUzPhone('12345'), isNotNull);

      expect(PhoneUtils.formatDisplay('+998901234567'), '+998 90 123 45 67');
    });
  });

  group('FIN-05 idempotency headers & uncertain network errors', () {
    test('isUncertainNetworkOutcome and formatFinancialError warn user on timeout', () {
      const timeoutErr = ApiException(code: 'TIMEOUT', message: 'timeout');
      const netErr = ApiException(code: 'NETWORK_ERROR', message: 'offline');
      const valErr = ApiException(code: 'BAD_REQUEST', message: 'Noto\'g\'ri');

      expect(isUncertainNetworkOutcome(timeoutErr), isTrue);
      expect(isUncertainNetworkOutcome(netErr), isTrue);
      expect(isUncertainNetworkOutcome(valErr), isFalse);
      expect(formatFinancialError(timeoutErr), uncertainOutcomeMessage);
      expect(formatFinancialError(valErr), "Noto'g'ri");
    });

    test('FinanceApi attaches Idempotency-Key header without modifying JSON body', () async {
      final dio = _MockDio();
      Options? capturedOptions;
      Map<String, dynamic>? capturedData;

      when(
        () => dio.post<Map<String, dynamic>>(
          any(),
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((inv) async {
        capturedData = inv.namedArguments[#data] as Map<String, dynamic>?;
        capturedOptions = inv.namedArguments[#options] as Options?;
        final path = inv.positionalArguments[0] as String;
        if (path.contains('expenses')) {
          return Response<Map<String, dynamic>>(
            requestOptions: RequestOptions(path: path),
            data: {
              'id': 'exp-1',
              'category': 'supplies',
              'amount': '10000.00',
              'payment_type': 'cash',
              'incurred_at': '2026-01-05T10:00:00Z',
            },
          );
        }
        return Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: path),
          data: {'status': 'ok'},
        );
      });

      final api = FinanceApi(dio);
      await api.createExpense(
        category: 'supplies',
        amount: Decimal.fromInt(10000),
        paymentType: 'cash',
        idempotencyKey: 'exp-key-1',
      );
      expect(capturedOptions?.headers?['Idempotency-Key'], 'exp-key-1');
      expect(capturedData?.containsKey('idempotency_key'), isFalse);

      await api.paySupplierReceipt(
        receiptId: 'rec-1',
        amount: Decimal.fromInt(50000),
        idempotencyKey: 'sup-key-1',
      );
      expect(capturedOptions?.headers?['Idempotency-Key'], 'sup-key-1');
      expect(capturedData?.containsKey('idempotency_key'), isFalse);
    });
  });

  group('CashAndExpensesScreen & DebtLedgerScreen (CASH-01, CASH-02, DEBT-04..10)', () {
    late AppDatabase db;
    late SharedPreferences prefs;
    var dbClosed = false;

    setUp(() async {
      dbClosed = false;
      SharedPreferences.setMockInitialValues(<String, Object>{
        'device_id': 'android-phase6-test',
      });
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      if (!dbClosed) await db.close();
    });

    Future<void> disposeTree(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() async {
        await db.close();
        dbClosed = true;
      });
    }

    testWidgets('CASH-01: disables close button when alreadyClosed is true', (
      tester,
    ) async {
      final mockFinance = _MockFinanceApi();
      when(
        () => mockFinance.getCashClosurePreview(
          targetDate: any(named: 'targetDate'),
        ),
      ).thenAnswer(
        (_) async => CashClosurePreviewDto(
          targetDate: DateTime(2026, 12, 22),
          suggestedOpeningCash: Decimal.fromInt(100000),
          cashSales: Decimal.fromInt(500000),
          debtCashCollected: Decimal.zero,
          cashExpenses: Decimal.zero,
          expectedCashWithoutOpening: Decimal.fromInt(500000),
          cardSales: Decimal.zero,
          debtSales: Decimal.zero,
          alreadyClosed: true,
        ),
      );
      when(() => mockFinance.listCashClosures()).thenAnswer((_) async => const []);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
            financeApiProvider.overrideWithValue(mockFinance),
            syncApiProvider.overrideWithValue(_MockSyncApi()),
            connectivityWatcherProvider.overrideWithValue(
              _FakeOfflineConnectivity(),
            ),
            authControllerProvider.overrideWith(_FakeOwnerAuth.new),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const CashAndExpensesScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Kassa yopilgan'), findsOneWidget);
      final btn = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Kassa yopilgan'),
      );
      expect(btn.onPressed, isNull);

      await disposeTree(tester);
    });

    testWidgets('CASH-02: Expenses tab sends dateFrom/dateTo and category filters', (
      tester,
    ) async {
      final mockFinance = _MockFinanceApi();
      when(
        () => mockFinance.listExpenses(
          dateFrom: any(named: 'dateFrom'),
          dateTo: any(named: 'dateTo'),
          category: any(named: 'category'),
        ),
      ).thenAnswer(
        (_) async => ExpensesListDto(
          items: const [],
          totalAmount: Decimal.zero,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
            financeApiProvider.overrideWithValue(mockFinance),
            syncApiProvider.overrideWithValue(_MockSyncApi()),
            connectivityWatcherProvider.overrideWithValue(
              _FakeOfflineConnectivity(),
            ),
            authControllerProvider.overrideWith(_FakeOwnerAuth.new),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const CashAndExpensesScreen(initialTab: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Ijara'));
      await tester.pumpAndSettle();

      verify(
        () => mockFinance.listExpenses(
          dateFrom: any(named: 'dateFrom', that: isNotNull),
          dateTo: any(named: 'dateTo', that: isNotNull),
          category: 'rent',
        ),
      ).called(1);

      await disposeTree(tester);
    });

    testWidgets(
      'DEBT-05, DEBT-07, DEBT-10: DebtLedgerScreen shows offline pending debt banner, formats phone, and previews remaining balance',
      (tester) async {
        final now = DateTime.now().toUtc();
        await db.salesDao.recordOfflineSale(
          sale: LocalSalesCompanion.insert(
            id: 'sale-debt-1',
            totalAmount: Decimal.parse('30000.00'),
            paymentType: 'debt',
            soldAt: now,
          ),
          items: const [],
          outboxEvent: SyncOutboxCompanion.insert(
            eventId: 'sale-debt-1',
            eventType: 'sale',
            payloadJson: jsonEncode({
              'payment_type': 'debt',
              'debt_customer_id': 'c1',
            }),
            occurredAt: now,
            createdAt: now,
          ),
          deltas: const [],
        );

        final mockFinance = _MockFinanceApi();
        when(
          () => mockFinance.listDebtCustomers(
            search: any(named: 'search'),
            onlyWithBalance: any(named: 'onlyWithBalance'),
          ),
        ).thenAnswer(
          (_) async => DebtCustomersListDto(
            customers: [
              DebtCustomerDto(
                id: 'c1',
                fullName: 'Alisher aka',
                phone: '+998901234567',
                currentBalance: Decimal.fromInt(100000),
                createdAt: now,
                updatedAt: now,
              ),
            ],
            totalReceivable: Decimal.fromInt(100000),
            debtorsCount: 1,
          ),
        );
        when(() => mockFinance.getDebtCustomerDetail('c1')).thenAnswer(
          (_) async => DebtCustomerDetailDto(
            customer: DebtCustomerDto(
              id: 'c1',
              fullName: 'Alisher aka',
              phone: '+998901234567',
              currentBalance: Decimal.fromInt(100000),
              createdAt: now,
              updatedAt: now,
            ),
            entries: const [],
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              appDatabaseProvider.overrideWithValue(db),
              financeApiProvider.overrideWithValue(mockFinance),
              authControllerProvider.overrideWith(_FakeOwnerAuth.new),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(body: DebtLedgerScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('+998 90 123 45 67'), findsOneWidget);
        expect(find.textContaining('oflayn nasiya sotuvi'), findsOneWidget);
        expect(find.textContaining('Oflayn +30 000'), findsOneWidget);

        await tester.tap(find.text('Alisher aka'));
        await tester.pumpAndSettle();
        await tester.tap(find.text("To'lov qabul qilish"));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Yarmi'));
        await tester.pump();
        expect(
          find.textContaining("To'lovdan keyingi qoldiq: 50 000 so'm"),
          findsOneWidget,
        );

        await tester.tap(find.text('Bekor qilish'));
        await tester.pumpAndSettle();
        await disposeTree(tester);
      },
    );

    testWidgets('CAT-02: WriteOffScreen pre-fills product, qty, and reason', (
      tester,
    ) async {
      final now = DateTime.now().toUtc();
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'p-exp',
          name: 'Sut 1L',
          unitType: 'pcs',
          packageQty: Decimal.one,
          sellingPrice: Decimal.parse('12000.00'),
          minStock: Decimal.one,
          serverStock: Decimal.fromInt(10),
          updatedAt: now,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
            syncApiProvider.overrideWithValue(_MockSyncApi()),
            connectivityWatcherProvider.overrideWithValue(
              _FakeOfflineConnectivity(),
            ),
            authControllerProvider.overrideWith(_FakeOwnerAuth.new),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: WriteOffScreen(
                initialProductId: 'p-exp',
                initialQty: '4.000',
                initialReason: "Muddati o'tgan tovar (2026-12-20)",
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sut 1L'), findsOneWidget);
      expect(find.text('4'), findsWidgets);
      expect(find.text("Muddati o'tgan tovar (2026-12-20)"), findsOneWidget);

      await disposeTree(tester);
    });
  });
}
