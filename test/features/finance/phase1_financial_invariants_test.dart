import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/constants/app_strings_uz.dart';
import 'package:smart_inventory_app/core/theme/app_theme.dart';
import 'package:smart_inventory_app/core/utils/business_clock.dart';
import 'package:smart_inventory_app/core/utils/decimal_utils.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/finance_api.dart';
import 'package:smart_inventory_app/data/remote/reports_api.dart';
import 'package:smart_inventory_app/data/remote/sales_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/reports/presentation/analytics_charts.dart';
import 'package:smart_inventory_app/features/reports/presentation/owner_dashboard_screen.dart';
import 'package:smart_inventory_app/features/sales/domain/refund_calculator.dart';
import 'package:smart_inventory_app/features/sales/presentation/sale_detail_screen.dart';
import 'package:smart_inventory_app/features/sales/presentation/sales_controller.dart';
import 'package:smart_inventory_app/features/sales/presentation/sales_history_screen.dart';

class _MockReportsApi extends Mock implements ReportsApi {}

class _FakeOwnerAuth extends AuthController {
  @override
  AuthState build() {
    final now = DateTime.utc(2026, 1, 1);
    return AuthState(
      status: AuthStatus.authenticated,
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
}

class _FakeSalesApi implements SalesApi {
  _FakeSalesApi(this.pages);

  final List<List<RemoteSaleDto>> pages;
  int callIndex = 0;

  @override
  Future<List<RemoteSaleDto>> listSales({
    DateTime? dateFrom,
    DateTime? dateTo,
    String? paymentType,
    String? search,
    int limit = 50,
    int offset = 0,
  }) async {
    if (callIndex < pages.length) {
      return pages[callIndex++];
    }
    return const <RemoteSaleDto>[];
  }

  @override
  Future<RemoteSaleDto> getSale(String saleId) async {
    for (final page in pages) {
      for (final sale in page) {
        if (sale.id == saleId) return sale;
      }
    }
    throw StateError('Sale not found: $saleId');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

RemoteSaleDto _remoteSale({
  required String id,
  required String amount,
  String? discount,
  String payment = 'cash',
  List<RemoteSaleItemDto>? items,
}) {
  final now = DateTime.utc(2026, 12, 22, 6, 0);
  return RemoteSaleDto(
    id: id,
    cashierId: 'c1',
    cashierName: 'Ali',
    deviceId: 'dev-1',
    totalAmount: Decimal.parse(amount),
    discountAmount: discount == null ? null : Decimal.parse(discount),
    totalCost: Decimal.parse('5000.00'),
    paymentType: payment,
    note: 'Ichki eslatma — mijozga chiqmasin',
    isReturned: false,
    soldAt: now,
    syncedAt: now,
    items:
        items ??
        [
          RemoteSaleItemDto(
            id: '$id-item-1',
            productId: 'p1',
            productName: 'Non',
            unitType: 'pcs',
            quantity: Decimal.one,
            returnedQuantity: Decimal.zero,
            unitPrice: Decimal.parse(amount),
            lineTotal: Decimal.parse(amount),
          ),
        ],
  );
}

void main() {
  group('FIN-01: True Net Profit vs Gross Profit', () {
    test('SummaryReportResponseDto keeps trueNetProfit null when absent', () {
      final dto = SummaryReportResponseDto.fromJson({
        'date_from': '2026-12-22',
        'date_to': '2026-12-22',
        'total_revenue': '10000000.00',
        'total_cost': '7000000.00',
        'gross_profit': '3000000.00',
        'sales_count': 42,
        'payment_breakdown': {'cash': '10000000.00'},
        'top_10_products': const [],
        'negative_stock_products': const [],
      });

      expect(dto.grossProfit, Decimal.parse('3000000.00'));
      expect(dto.trueNetProfit, isNull);
    });

    testWidgets(
      'OwnerDashboardScreen displays trueNetProfit as Sof foyda and grossProfit as Yalpi foyda',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'device_id': 'phase1-test',
        });
        final prefs = await SharedPreferences.getInstance();
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        // REP-05: 2 positive-stock products, 1 missing cost_price
        final now = DateTime.now().toUtc();
        await tester.runAsync(() async {
          await db.productDao.upsertProducts([
            LocalProductsCompanion.insert(
              id: 'p-cost',
              name: 'Costed',
              unitType: 'pcs',
              packageQty: Decimal.one,
              sellingPrice: Decimal.parse('12000.00'),
              costPrice: const Value.absent(),
              minStock: Decimal.one,
              serverStock: Decimal.parse('5.000'),
              updatedAt: now,
            ),
            LocalProductsCompanion.insert(
              id: 'p-valued',
              name: 'Valued',
              unitType: 'pcs',
              packageQty: Decimal.one,
              sellingPrice: Decimal.parse('15000.00'),
              costPrice: Value(Decimal.parse('10000.00')),
              minStock: Decimal.one,
              serverStock: Decimal.parse('3.000'),
              updatedAt: now,
            ),
          ]);
        });

        final mockApi = _MockReportsApi();
        when(
          () => mockApi.getSummary(
            dateFrom: any(named: 'dateFrom'),
            dateTo: any(named: 'dateTo'),
          ),
        ).thenAnswer((_) async {
          return SummaryReportResponseDto(
            dateFrom: DateTime(2026, 12, 22),
            dateTo: DateTime(2026, 12, 22),
            totalRevenue: Decimal.parse('10000000.00'),
            totalCost: Decimal.parse('7000000.00'),
            grossProfit: Decimal.parse('3000000.00'),
            totalExpenses: Decimal.parse('800000.00'),
            writeOffsCost: Decimal.parse('200000.00'),
            trueNetProfit: Decimal.parse('2000000.00'),
            salesCount: 20,
            paymentBreakdown: {'cash': Decimal.parse('10000000.00')},
            top10Products: const [],
            negativeStockProducts: const [],
          );
        });

        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
            reportsApiProvider.overrideWithValue(mockApi),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(body: OwnerDashboardScreen()),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        await tester.pump();

        expect(find.text(AppStringsUz.netProfitLabel), findsOneWidget);
        expect(find.text("2 000 000 so'm"), findsOneWidget);
        expect(
          find.textContaining("Yalpi foyda: 3 000 000 so'm"),
          findsOneWidget,
        );
        expect(
          find.text('Tannarxi mavjud: 1/2 • 1 ta hisobga olinmagan'),
          findsOneWidget,
        );
      },
    );
  });

  group('FIN-03: RefundCalculator proportional discount invariants', () {
    test('allocates discount across A=50k, B=50k, discount=20k -> 40k + 40k = 80k', () {
      final lineA = RefundSaleLineInput(
        saleItemId: 'a',
        quantity: Decimal.one,
        returnedQuantity: Decimal.zero,
        unitPrice: Decimal.parse('50000.00'),
        lineTotal: Decimal.parse('50000.00'),
      );
      final lineB = RefundSaleLineInput(
        saleItemId: 'b',
        quantity: Decimal.one,
        returnedQuantity: Decimal.zero,
        unitPrice: Decimal.parse('50000.00'),
        lineTotal: Decimal.parse('50000.00'),
      );

      final firstReturn = RefundCalculator.calculate(
        lines: [lineA, lineB],
        saleTotalAmount: Decimal.parse('80000.00'),
        discountAmount: Decimal.parse('20000.00'),
        requestedQuantities: {'a': Decimal.one},
      );
      expect(firstReturn.requestedRefundAmount, Decimal.parse('40000.00'));

      final secondReturn = RefundCalculator.calculate(
        lines: [
          RefundSaleLineInput(
            saleItemId: 'a',
            quantity: Decimal.one,
            returnedQuantity: Decimal.one,
            unitPrice: Decimal.parse('50000.00'),
            lineTotal: Decimal.parse('50000.00'),
          ),
          lineB,
        ],
        saleTotalAmount: Decimal.parse('80000.00'),
        discountAmount: Decimal.parse('20000.00'),
        requestedQuantities: {'b': Decimal.one},
      );
      expect(secondReturn.alreadyRefundedTotal, Decimal.parse('40000.00'));
      expect(secondReturn.requestedRefundAmount, Decimal.parse('40000.00'));
      expect(
        secondReturn.alreadyRefundedTotal + secondReturn.requestedRefundAmount,
        Decimal.parse('80000.00'),
      );
    });

    test('puts rounding remainder on last positive line for 3x10k with 10k discount', () {
      final lines = [
        for (final id in ['1', '2', '3'])
          RefundSaleLineInput(
            saleItemId: id,
            quantity: Decimal.one,
            returnedQuantity: Decimal.zero,
            unitPrice: Decimal.parse('10000.00'),
            lineTotal: Decimal.parse('10000.00'),
          ),
      ];
      final res = RefundCalculator.calculate(
        lines: lines,
        saleTotalAmount: Decimal.parse('20000.00'),
        discountAmount: Decimal.parse('10000.00'),
      );

      final discountSum = res.lineAllocations.fold(
        Decimal.zero,
        (s, a) => s + a.allocatedDiscount,
      );
      final netSum = res.lineAllocations.fold(
        Decimal.zero,
        (s, a) => s + a.netLineAmount,
      );
      expect(discountSum, Decimal.parse('10000.00'));
      expect(netSum, Decimal.parse('20000.00'));
    });

    test('handles partial kg returns in two steps without losing tiyin', () {
      final line = RefundSaleLineInput(
        saleItemId: 'kg1',
        quantity: Decimal.parse('2.000'),
        returnedQuantity: Decimal.zero,
        unitPrice: Decimal.parse('15000.00'),
        lineTotal: Decimal.parse('30000.00'),
      );

      final step1 = RefundCalculator.calculate(
        lines: [line],
        saleTotalAmount: Decimal.parse('25000.00'),
        discountAmount: Decimal.parse('5000.00'),
        requestedQuantities: {'kg1': Decimal.parse('0.5')},
      );
      expect(step1.requestedRefundAmount, Decimal.parse('6250.00'));

      final step2 = RefundCalculator.calculate(
        lines: [
          RefundSaleLineInput(
            saleItemId: 'kg1',
            quantity: Decimal.parse('2.000'),
            returnedQuantity: Decimal.parse('0.500'),
            unitPrice: Decimal.parse('15000.00'),
            lineTotal: Decimal.parse('30000.00'),
          ),
        ],
        saleTotalAmount: Decimal.parse('25000.00'),
        discountAmount: Decimal.parse('5000.00'),
        requestedQuantities: {'kg1': Decimal.parse('1.5')},
      );
      expect(
        step2.alreadyRefundedTotal + step2.requestedRefundAmount,
        Decimal.parse('25000.00'),
      );
    });
  });

  group('FIN-04: Sales history pagination honesty, dedup & failed exclusion', () {
    testWidgets(
      'shows loaded-page label when more pages exist and excludes failed sales from total',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'device_id': 'phase1-sales',
        });
        final prefs = await SharedPreferences.getInstance();
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        final soldAtUtc = DateTime.now().toUtc();
        await tester.runAsync(() async {
          await db.into(db.localSales).insert(
                LocalSalesCompanion.insert(
                  id: 'failed-1',
                  totalAmount: Decimal.parse('999000.00'),
                  paymentType: 'cash',
                  soldAt: soldAtUtc,
                  syncStatus: const Value('failed'),
                ),
              );
        });

        final page1 = List<RemoteSaleDto>.generate(
          50,
          (i) => _remoteSale(id: 'sale-$i', amount: '10000.00'),
        );
        // Overlapping id `sale-49` must be deduplicated on load-more.
        final page2 = <RemoteSaleDto>[
          _remoteSale(id: 'sale-49', amount: '10000.00'),
          _remoteSale(id: 'sale-50', amount: '10000.00'),
        ];

        final api = _FakeSalesApi([page1, page2]);
        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
            salesApiProvider.overrideWithValue(api),
            authControllerProvider.overrideWith(_FakeOwnerAuth.new),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(body: SalesHistoryScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Yuklangan 51 ta chek summasi'),
          findsOneWidget,
        );
        // Failed sale (999 000) must NOT be counted in total (500 000).
        expect(find.text("500 000 so'm"), findsOneWidget);
        expect(
          find.textContaining("Xato: 1 ta (tushumga qo'shilmadi)"),
          findsOneWidget,
        );

        final loadMore = find.text("Ko'proq yuklash");
        await tester.scrollUntilVisible(
          loadMore,
          400,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(loadMore);
        await tester.pumpAndSettle();

        // After dedup: 51 remote + 1 failed local = 52 total, revenue = 510 000.
        final updatedTotal = find.text("510 000 so'm");
        await tester.scrollUntilVisible(
          updatedTotal,
          -600,
          scrollable: find.byType(Scrollable).last,
        );
        expect(updatedTotal, findsOneWidget);
      },
    );
  });

  group('FIN-06: Strict money parsing', () {
    test('throws FormatException on malformed money fields', () {
      expect(
        () => DecimalUtils.parseRequiredMoney('abc', 'total_revenue'),
        throwsFormatException,
      );
      expect(
        () => SummaryReportResponseDto.fromJson({
          'date_from': '2026-12-22',
          'date_to': '2026-12-22',
          'total_revenue': 'not-a-number',
          'total_cost': '0',
          'gross_profit': '0',
          'sales_count': 0,
          'payment_breakdown': <String, dynamic>{},
          'top_10_products': const [],
          'negative_stock_products': const [],
        }),
        throwsFormatException,
      );
      expect(
        () => DebtCustomerDto.fromJson({
          'id': 'c1',
          'full_name': 'Test',
          'current_balance': 'oops',
          'created_at': '2026-01-01T00:00:00Z',
          'updated_at': '2026-01-01T00:00:00Z',
        }),
        throwsFormatException,
      );
    });
  });

  group('FIN-07: Discount receipt formatting & internal note isolation', () {
    test('formatCustomerReceiptText shows Mahsulotlar, Chegirma, To\'landi', () {
      final text = DecimalUtils.formatCustomerReceiptText(
        saleId: 'disc1234',
        soldAt: DateTime.utc(2026, 12, 22, 6, 0),
        paymentLabel: 'Naqd',
        totalAmount: Decimal.parse('55000.00'),
        discountAmount: Decimal.parse('5000.00'),
        items: [
          (
            name: 'Sut',
            quantity: Decimal.fromInt(2),
            unitType: 'pcs',
            unitPrice: Decimal.parse('15000.00'),
            lineTotal: Decimal.parse('30000.00'),
          ),
          (
            name: 'Shakar',
            quantity: Decimal.fromInt(2),
            unitType: 'kg',
            unitPrice: Decimal.parse('15000.00'),
            lineTotal: Decimal.parse('30000.00'),
          ),
        ],
      );

      expect(text, contains("Mahsulotlar: 60 000 so'm"));
      expect(text, contains("Chegirma: -5 000 so'm"));
      expect(text, contains("To'landi: 55 000 so'm"));
    });

    testWidgets(
      'SaleDetailScreen excludes internal staff note from copied customer receipt',
      (tester) async {
        String? copiedText;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedText = (call.arguments as Map<dynamic, dynamic>)['text']
                  as String?;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );

        SharedPreferences.setMockInitialValues(<String, Object>{
          'device_id': 'phase1-copy',
        });
        final prefs = await SharedPreferences.getInstance();
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);

        final sale = _remoteSale(
          id: 'copy-sale-1',
          amount: '80000.00',
          discount: '20000.00',
          items: [
            RemoteSaleItemDto(
              id: 'i1',
              productId: 'p1',
              productName: 'A',
              unitType: 'pcs',
              quantity: Decimal.one,
              returnedQuantity: Decimal.zero,
              unitPrice: Decimal.parse('50000.00'),
              lineTotal: Decimal.parse('50000.00'),
            ),
            RemoteSaleItemDto(
              id: 'i2',
              productId: 'p2',
              productName: 'B',
              unitType: 'pcs',
              quantity: Decimal.one,
              returnedQuantity: Decimal.zero,
              unitPrice: Decimal.parse('50000.00'),
              lineTotal: Decimal.parse('50000.00'),
            ),
          ],
        );

        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            appDatabaseProvider.overrideWithValue(db),
            salesApiProvider.overrideWithValue(_FakeSalesApi([[sale]])),
            authControllerProvider.overrideWith(_FakeOwnerAuth.new),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(
                body: SaleDetailScreen(saleId: 'copy-sale-1'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Chegirma'), findsOneWidget);
        expect(find.text("-20 000 so'm"), findsOneWidget);

        await tester.tap(find.text('Nusxalash'));
        await tester.pumpAndSettle();

        expect(copiedText, isNotNull);
        expect(copiedText, contains("Chegirma: -20 000 so'm"));
        expect(copiedText, isNot(contains('Ichki eslatma')));
      },
    );
  });

  group('REP-01, REP-02, REP-03', () {
    test('REP-01: custom dateFrom and dateTo route params are applied', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(salesHistoryFilterProvider.notifier).applyInitialRouteFilters(
            initialPeriod: 'custom',
            initialPayment: 'cash',
            initialDateFrom: '2026-06-01',
            initialDateTo: '2026-06-15',
          );

      final filter = container.read(salesHistoryFilterProvider);
      expect(filter.period, SalesPeriod.custom);
      expect(filter.paymentFilter, 'cash');
      expect(filter.customFrom, DateTime(2026, 6, 1));
      expect(filter.customTo, DateTime(2026, 6, 15));
    });

    test('REP-02: BusinessClock handles UTC+5 midnight rollover', () {
      final utc = DateTime.utc(2026, 12, 21, 20, 30);
      final tashkent = BusinessClock.toTashkentWallClock(utc);
      expect(tashkent.year, 2026);
      expect(tashkent.month, 12);
      expect(tashkent.day, 22);
      expect(tashkent.hour, 1);
      expect(tashkent.minute, 30);
      expect(BusinessClock.todayTashkent(clock: utc), DateTime(2026, 12, 22));
    });

    testWidgets('REP-03: SalesTrendChartCard renders negative profit below baseline', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SalesTrendChartCard(
              dailySeries: [
                DailyTrendPointDto(
                  dateIso: '2026-12-20',
                  label: '20',
                  revenue: Decimal.parse('100000.00'),
                  profit: Decimal.parse('25000.00'),
                  salesCount: 4,
                ),
                DailyTrendPointDto(
                  dateIso: '2026-12-21',
                  label: '21',
                  revenue: Decimal.parse('80000.00'),
                  profit: Decimal.parse('-50000.00'),
                  salesCount: 2,
                ),
              ],
              hourlySeries: const [],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('−21'), findsOneWidget);
      await tester.tap(find.text('−21'));
      await tester.pump();
      expect(find.textContaining("Zarar: -50 000 so'm"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
