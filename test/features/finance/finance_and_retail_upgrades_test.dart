import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/finance_api.dart';
import 'package:smart_inventory_app/data/remote/reports_api.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/app_router.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/finance/presentation/debt_ledger_screen.dart';
import 'package:smart_inventory_app/features/inventory/domain/receipt_models.dart';
import 'package:smart_inventory_app/features/inventory/presentation/receipt_line_sheet.dart';
import 'package:smart_inventory_app/sync/connectivity_watcher.dart';

class _FakeOfflineConnectivity implements ConnectivityWatcher {
  @override
  Future<bool> isOnline() async => false;

  @override
  Stream<bool> get onOnlineChanged => const Stream<bool>.empty();
}

class _FakeSyncApi implements SyncApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFinanceApi extends FinanceApi {
  _FakeFinanceApi() : super(Dio());

  @override
  Future<DebtCustomersListDto> listDebtCustomers({
    String? search,
    bool onlyWithBalance = false,
  }) async {
    return DebtCustomersListDto(
      customers: [
        DebtCustomerDto(
          id: 'cust-1',
          fullName: 'Alisher aka',
          phone: '+998901234567',
          note: 'Mahalla',
          currentBalance: Decimal.fromInt(45000),
          createdAt: DateTime.utc(2026, 1, 10),
          updatedAt: DateTime.utc(2026, 1, 10),
        ),
      ],
      totalReceivable: Decimal.fromInt(45000),
      debtorsCount: 1,
    );
  }
}

class _FakeAuthController extends AuthController {
  _FakeAuthController(this._role);

  final UserRole _role;

  @override
  AuthState build() {
    final now = DateTime.utc(2026, 1, 1);
    return AuthState(
      status: AuthStatus.authenticated,
      user: UserModel(
        id: 'u-1',
        username: _role == UserRole.owner ? 'owner' : 'cashier',
        fullName: _role == UserRole.owner ? 'Owner' : 'Cashier',
        role: _role,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }
}

void main() {
  group('FinanceApi & ReportsApi DTO parsing', () {
    test('parses DebtCustomersListDto and DebtCustomerDetailDto', () {
      final listDto = DebtCustomersListDto.fromJson({
        'customers': [
          {
            'id': 'c1',
            'full_name': 'Dilshod',
            'phone': '+998901112233',
            'note': 'Qo\'shni',
            'current_balance': '125000.00',
            'created_at': '2026-01-01T10:00:00Z',
            'updated_at': '2026-01-02T12:00:00Z',
          },
        ],
        'total_receivable': '125000.00',
        'debtors_count': 1,
      });

      expect(listDto.customers.length, 1);
      expect(listDto.customers.first.fullName, 'Dilshod');
      expect(listDto.totalReceivable, Decimal.parse('125000'));
      expect(listDto.debtorsCount, 1);

      final detailDto = DebtCustomerDetailDto.fromJson({
        'customer': {
          'id': 'c1',
          'full_name': 'Dilshod',
          'current_balance': '100000.00',
          'created_at': '2026-01-01T10:00:00Z',
          'updated_at': '2026-01-02T12:00:00Z',
        },
        'entries': [
          {
            'id': 'e1',
            'customer_id': 'c1',
            'entry_type': 'payment',
            'amount_delta': '-25000.00',
            'balance_after': '100000.00',
            'payment_method': 'cash',
            'occurred_at': '2026-01-02T12:00:00Z',
          },
        ],
      });

      expect(detailDto.entries.length, 1);
      expect(detailDto.entries.first.entryType, 'payment');
      expect(detailDto.entries.first.amountDelta, Decimal.parse('-25000'));
    });

    test('parses ExpensesListDto, CashClosurePreviewDto, CashClosureDto', () {
      final expenses = ExpensesListDto.fromJson({
        'items': [
          {
            'id': 'ex1',
            'category': 'rent',
            'amount': '1500000.00',
            'payment_type': 'cash',
            'note': 'Yanvar ijara',
            'incurred_at': '2026-01-05T09:00:00Z',
          },
        ],
        'total_amount': '1500000.00',
      });
      expect(expenses.items.single.category, 'rent');
      expect(expenses.totalAmount, Decimal.parse('1500000'));

      final preview = CashClosurePreviewDto.fromJson({
        'target_date': '2026-01-05',
        'suggested_opening_cash': '200000.00',
        'cash_sales': '800000.00',
        'debt_cash_collected': '50000.00',
        'cash_expenses': '100000.00',
        'expected_cash_without_opening': '750000.00',
        'card_sales': '300000.00',
        'debt_sales': '40000.00',
        'already_closed': false,
      });
      expect(preview.expectedCashWithoutOpening, Decimal.parse('750000'));
      expect(preview.alreadyClosed, isFalse);

      final closure = CashClosureDto.fromJson({
        'id': 'cl1',
        'closure_date': '2026-01-05',
        'opening_cash': '200000.00',
        'cash_sales': '800000.00',
        'debt_cash_collected': '50000.00',
        'cash_expenses': '100000.00',
        'expected_cash': '950000.00',
        'actual_cash': '945000.00',
        'difference': '-5000.00',
        'card_sales': '300000.00',
        'debt_sales': '40000.00',
        'closed_at': '2026-01-05T21:00:00Z',
      });
      expect(closure.difference, Decimal.parse('-5000'));
    });

    test('parses SupplierDebtsDto and ExpiringBatchDto', () {
      final debts = SupplierDebtsDto.fromJson({
        'items': [
          {
            'receipt_id': 'r1',
            'supplier_note': 'Coca-Cola diler',
            'total_cost': '500000.00',
            'paid_amount': '200000.00',
            'remaining_debt': '300000.00',
            'payment_status': 'partial',
            'received_at': '2026-01-04T11:00:00Z',
          },
        ],
        'total_supplier_debt': '300000.00',
      });
      expect(debts.items.single.remainingDebt, Decimal.parse('300000'));
      expect(debts.totalSupplierDebt, Decimal.parse('300000'));

      final batch = ExpiringBatchDto.fromJson({
        'receipt_item_id': 'ri1',
        'product_id': 'p1',
        'product_name': 'Sut 1L',
        'unit_type': 'pcs',
        'current_stock': '12.000',
        'batch_qty': '24.000',
        'expiry_date': '2026-01-12',
        'days_left': 3,
      });
      expect(batch.daysLeft, 3);
      expect(batch.productName, 'Sut 1L');
    });

    test('parses SummaryReportResponseDto and ShoppingListItemDto new fields', () {
      final summary = SummaryReportResponseDto.fromJson({
        'date_from': '2026-01-01',
        'date_to': '2026-01-07',
        'total_revenue': '2000000.00',
        'total_cost': '1400000.00',
        'gross_profit': '600000.00',
        'sales_count': 25,
        'payment_breakdown': {'cash': '1500000.00', 'card': '500000.00'},
        'top_10_products': <dynamic>[],
        'negative_stock_products': <dynamic>[],
        'total_expenses': '150000.00',
        'true_net_profit': '450000.00',
        'total_receivable_debt': '120000.00',
        'total_supplier_debt': '300000.00',
        'expiring_soon_count': 4,
      });

      expect(summary.totalExpenses, Decimal.parse('150000'));
      expect(summary.trueNetProfit, Decimal.parse('450000'));
      expect(summary.totalReceivableDebt, Decimal.parse('120000'));
      expect(summary.totalSupplierDebt, Decimal.parse('300000'));
      expect(summary.expiringSoonCount, 4);

      final item = ShoppingListItemDto.fromJson({
        'product_id': 'p1',
        'name': 'Shakar',
        'unit_type': 'kg',
        'current_stock': '2.000',
        'min_stock': '5.000',
        'avg_daily_sales': '3.000',
        'recommended_qty': '19.000',
        'cost_price': '12000.00',
        'estimated_cost': '228000.00',
        'within_budget': false,
      });
      expect(item.withinBudget, isFalse);
    });
  });

  group('ReceiptLineDraft & ReceiptLineSheet', () {
    test('toSyncPayloadJson includes expiry_date and new_selling_price', () {
      final draft = ReceiptLineDraft(
        productId: 'p1',
        productName: 'Yog\'',
        unitType: 'pcs',
        packageQty: Decimal.one,
        inputMode: ReceiptInputMode.unit,
        inputQty: Decimal.fromInt(5),
        inputCost: Decimal.fromInt(18000),
        expiryDate: DateTime(2026, 8, 15),
        newSellingPrice: Decimal.fromInt(22000),
      );

      final json = draft.toSyncPayloadJson();
      expect(json['expiry_date'], '2026-08-15');
      expect(json['new_selling_price'], '22000.00');
    });

    testWidgets(
      'ReceiptLineSheet shows cost-increase warning and returns newSellingPrice',
      (tester) async {
        ReceiptLineDraft? result;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(
                () => _FakeAuthController(UserRole.owner),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () async {
                      result = await showReceiptLineSheet(
                        context,
                        productId: 'p1',
                        productName: 'Choy',
                        unitType: 'pcs',
                        packageQty: Decimal.one,
                        defaultUnitCost: Decimal.fromInt(10000),
                        sellingPrice: Decimal.fromInt(12000),
                        initialQty: Decimal.fromInt(2),
                        initialCost: Decimal.fromInt(12000),
                      );
                    },
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Tannarx oshdi (+20%)'), findsOneWidget);

        final switchFinder = find.text('Sotuv narxini ham yangilash');
        await tester.ensureVisible(switchFinder);
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        expect(find.text('Yangi sotuv narxi (so\'m)'), findsOneWidget);

        final submitFinder = find.text('Olindi');
        await tester.ensureVisible(submitFinder);
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(result, isNotNull);
        expect(result!.newSellingPrice, Decimal.fromInt(14000));
      },
    );
  });

  group('DebtLedgerScreen & RBAC', () {
    testWidgets('DebtLedgerScreen renders receivable total and customers', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            financeApiProvider.overrideWithValue(_FakeFinanceApi()),
          ],
          child: const MaterialApp(home: Scaffold(body: DebtLedgerScreen())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("Jami nasiya qoldig'i"), findsOneWidget);
      expect(find.text('Alisher aka'), findsOneWidget);
      expect(find.text("45 000 so'm"), findsWidgets);
    });

    testWidgets(
      'AppRouter RBAC redirects cashier away from owner finance routes',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final db = AppDatabase(NativeDatabase.memory());
        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
            syncApiProvider.overrideWithValue(_FakeSyncApi()),
            connectivityWatcherProvider.overrideWithValue(
              _FakeOfflineConnectivity(),
            ),
            authControllerProvider.overrideWith(
              () => _FakeAuthController(UserRole.cashier),
            ),
          ],
        );
        addTearDown(() async {
          container.dispose();
          await db.close();
        });

        final router = container.read(appRouterProvider);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        router.go('/owner/finance');
        await tester.pumpAndSettle();
        expect(router.routerDelegate.currentConfiguration.uri.path, '/pos');

        router.go('/owner/inventory/alerts');
        await tester.pumpAndSettle();
        expect(router.routerDelegate.currentConfiguration.uri.path, '/pos');

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });
}
