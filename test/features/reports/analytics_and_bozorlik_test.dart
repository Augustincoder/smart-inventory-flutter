import 'package:decimal/decimal.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/theme/app_theme.dart';
import 'package:smart_inventory_app/core/widgets/money_field.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/reports_api.dart';
import 'package:smart_inventory_app/features/inventory/domain/receipt_models.dart';
import 'package:smart_inventory_app/features/reports/presentation/analytics_charts.dart';
import 'package:smart_inventory_app/features/reports/presentation/owner_dashboard_screen.dart';
import 'package:smart_inventory_app/features/shopping_list/presentation/shopping_list_controller.dart';
import 'package:smart_inventory_app/features/shopping_list/presentation/shopping_list_screen.dart';

class _MockReportsApi extends Mock implements ReportsApi {}

ShoppingListItemDto _row({
  required String productId,
  required String name,
  required String urgency,
}) {
  return ShoppingListItemDto(
    productId: productId,
    name: name,
    unitType: 'pcs',
    packageQty: Decimal.one,
    currentStock: Decimal.one,
    minStock: Decimal.fromInt(5),
    avgDailySales: Decimal.one,
    targetStock: Decimal.fromInt(10),
    recommendedQty: Decimal.fromInt(9),
    costPrice: Decimal.parse('10000.00'),
    estimatedCost: Decimal.parse('90000.00'),
    urgency: urgency,
    reason: urgency == 'critical' ? 'Tugagan (0)' : '',
  );
}

void main() {
  group('Reports DTO backward compatibility & enriched parsing', () {
    test(
      'parses minimal legacy ShoppingListResponseDto and SummaryReportResponseDto',
      () {
        final shopDto = ShoppingListResponseDto.fromJson(<String, dynamic>{
          'coverage_days': 7,
          'lookback_days': 14,
          'total_estimated_budget': '120000.00',
          'items': [
            <String, dynamic>{
              'product_id': 'p1',
              'name': 'Choy',
              'unit_type': 'pcs',
              'package_name': null,
              'package_qty': '1.000',
              'current_stock': '1.000',
              'min_stock': '5.000',
              'avg_daily_sales': '0.500',
              'days_of_stock': '2.00',
              'target_stock': '10.000',
              'recommended_qty': '9.000',
              'recommended_packages': null,
              'cost_price': '10000.00',
              'estimated_cost': '90000.00',
            },
          ],
        });
        expect(shopDto.totalPackageBudget, Decimal.parse('120000.00'));
        expect(shopDto.items.single.urgency, 'normal');
        expect(shopDto.items.single.abcClass, 'C');

        final sumDto = SummaryReportResponseDto.fromJson(<String, dynamic>{
          'date_from': '2026-12-12',
          'date_to': '2026-12-12',
          'total_revenue': '100000.00',
          'total_cost': '70000.00',
          'gross_profit': '30000.00',
          'sales_count': 4,
          'payment_breakdown': <String, dynamic>{'cash': '100000.00'},
          'top_10_products': const [],
          'negative_stock_products': const [],
        });
        expect(sumDto.netProfit, Decimal.parse('30000.00'));
        expect(sumDto.dailySeries, isEmpty);
        expect(sumDto.insights, isEmpty);
      },
    );
  });

  group('Analytics & Bozorlik widgets', () {
    late AppDatabase db;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'device_id': 'android-analytics-test',
      });
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'SalesTrendChartCard renders hourly bars and updates selection on tap',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: SalesTrendChartCard(
                dailySeries: const [],
                hourlySeries: [
                  HourlyActivityPointDto(
                    hour: 9,
                    revenue: Decimal.parse('50000.00'),
                    salesCount: 2,
                  ),
                  HourlyActivityPointDto(
                    hour: 18,
                    revenue: Decimal.parse('250000.00'),
                    salesCount: 8,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Soatlik faollik'), findsOneWidget);
        expect(find.text('18:00 • 8 ta chek'), findsOneWidget);

        await tester.tap(find.text('09'));
        await tester.pump();
        expect(find.text('09:00 • 2 ta chek'), findsOneWidget);
      },
    );

    testWidgets(
      'ShoppingListScreen keeps the bazaar list dominant and opens setup sheets on demand',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 700));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final mockApi = _MockReportsApi();
        when(
          () => mockApi.getShoppingList(
            coverageDays: any(named: 'coverageDays'),
            lookbackDays: any(named: 'lookbackDays'),
          ),
        ).thenAnswer((inv) async {
          final days = inv.namedArguments[#coverageDays] as int;
          return ShoppingListResponseDto(
            coverageDays: days,
            lookbackDays: 14,
            totalEstimatedBudget: Decimal.parse('160000.00'),
            urgentCount: 1,
            urgentEstimatedBudget: Decimal.parse('160000.00'),
            totalPackageBudget: Decimal.parse('180000.00'),
            totalExpectedProfit: Decimal.parse('45000.00'),
            items: [
              ShoppingListItemDto(
                productId: 'p1',
                name: 'Coca-Cola 1.5L',
                unitType: 'pcs',
                packageName: 'blok',
                packageQty: Decimal.fromInt(6),
                currentStock: Decimal.zero,
                minStock: Decimal.fromInt(6),
                avgDailySales: Decimal.fromInt(2),
                daysOfStock: Decimal.zero,
                targetStock: Decimal.fromInt(14),
                recommendedQty: Decimal.fromInt(16),
                recommendedPackages: 3,
                costPrice: Decimal.parse('10000.00'),
                estimatedCost: Decimal.parse('160000.00'),
                categoryName: 'Ichimliklar',
                sellingPrice: Decimal.parse('13000.00'),
                urgency: 'critical',
                reason: 'Tugagan (0) — sotuv to\'xtagan',
                abcClass: 'A',
                packageEstimatedCost: Decimal.parse('180000.00'),
                expectedProfit: Decimal.parse('48000.00'),
              ),
            ],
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
              home: Scaffold(
                appBar: AppBar(
                  toolbarHeight: 78,
                  title: const Text('Bozorlik'),
                ),
                body: const ShoppingListScreen(),
                bottomNavigationBar: const SizedBox(height: 64),
              ),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        await tester.pump();

        // The actual shopping list owns most of the body instead of fighting a
        // stack of budget/filter cards for vertical space.
        final listSize = tester.getSize(
          find.byKey(const ValueKey('bozorlik-list')),
        );
        expect(listSize.height, greaterThan(360));
        expect(listSize.height / 700, greaterThan(0.5));

        // Budget setup is a sheet now, so its form does not live on the screen.
        expect(find.byType(MoneyField), findsNothing);
        expect(find.text('7 kun'), findsOneWidget);
        expect(find.text('Coca-Cola 1.5L'), findsOneWidget);
        expect(find.text('Tugagan (0) — sotuv to\'xtagan'), findsOneWidget);
        // ABC class is hidden from the main card (SHOP-04).
        expect(find.text('Ichimliklar'), findsOneWidget);
        expect(find.text('Ichimliklar · A'), findsNothing);
        expect(find.text("180 000 so'm"), findsOneWidget);

        // Coverage horizon is still one tap away through the compact pill.
        await tester.tap(find.text('7 kun'));
        await tester.pumpAndSettle();
        expect(find.text('3 kun — tez tugaydigan'), findsOneWidget);
        expect(find.text('14 kun — ikki haftalik'), findsOneWidget);
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();

        // Budget opens as a focused sheet with quick amounts.
        await tester.tap(find.byTooltip("Cho'ntak byudjeti"));
        await tester.pumpAndSettle();
        expect(find.text("Cho'ntak byudjeti"), findsOneWidget);
        expect(find.byType(MoneyField), findsOneWidget);
        expect(
          find.text("Ro'yxatning taxminiy summasi: 180 000 so'm"),
          findsOneWidget,
        );
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();

        // Filter sheet groups status and category separately.
        await tester.tap(find.byTooltip('Filtrlar'));
        await tester.pumpAndSettle();
        expect(find.text('Holat'), findsOneWidget);
        expect(find.text('Shoshilinch (1)'), findsOneWidget);
        await tester.tap(find.text("Ko'rsatish"));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('bozorlik-list')), findsOneWidget);
      },
    );

    testWidgets(
      'ShoppingListScreen search and status filter narrow rows without rebuilding chrome',
      (tester) async {
        final mockApi = _MockReportsApi();
        when(
          () => mockApi.getShoppingList(
            coverageDays: any(named: 'coverageDays'),
            lookbackDays: any(named: 'lookbackDays'),
          ),
        ).thenAnswer((_) async {
          return ShoppingListResponseDto(
            coverageDays: 7,
            lookbackDays: 14,
            totalEstimatedBudget: Decimal.parse('300000.00'),
            items: [
              _row(
                productId: 'cola',
                name: 'Coca-Cola 1.5L',
                urgency: 'critical',
              ),
              _row(productId: 'olma', name: 'Olma', urgency: 'normal'),
              _row(productId: 'non', name: 'Non', urgency: 'normal'),
            ],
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
              home: const Scaffold(body: ShoppingListScreen()),
            ),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byKey(const ValueKey('cola')), findsOneWidget);
        expect(find.byKey(const ValueKey('olma')), findsOneWidget);
        expect(find.byKey(const ValueKey('non')), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'olma');
        await tester.pump(const Duration(milliseconds: 240));
        await tester.pump();

        expect(find.byKey(const ValueKey('olma')), findsOneWidget);
        expect(find.byKey(const ValueKey('cola')), findsNothing);
        expect(find.byKey(const ValueKey('non')), findsNothing);

        await tester.tap(find.byTooltip('Qidiruvni tozalash'));
        await tester.pump();
        expect(find.byKey(const ValueKey('cola')), findsOneWidget);

        await tester.tap(find.byTooltip('Filtrlar'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Shoshilinch (1)'));
        await tester.pump();
        await tester.tap(find.text("Ko'rsatish"));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('cola')), findsOneWidget);
        expect(find.byKey(const ValueKey('olma')), findsNothing);
        expect(find.byKey(const ValueKey('non')), findsNothing);
        expect(find.text('Shoshilinch'), findsWidgets);

        // Back to all items so the picked section boundary is observable.
        await tester.tap(find.byTooltip('Filtrlar (1 ta faol)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Barchasi (3)'));
        await tester.pump();
        await tester.tap(find.text("Ko'rsatish"));
        await tester.pumpAndSettle();

        container
            .read(shoppingListControllerProvider.notifier)
            .markItemPicked(
              ReceiptLineDraft(
                productId: 'olma',
                productName: 'Olma',
                unitType: 'pcs',
                packageQty: Decimal.one,
                inputMode: ReceiptInputMode.unit,
                inputQty: Decimal.fromInt(4),
                inputCost: Decimal.fromInt(40000),
              ),
            );
        await tester.pump();

        // Checked goods drop below an explicit divider instead of vanishing.
        expect(find.text('Olinganlar'), findsOneWidget);
        expect(find.text('Kirim (1)'), findsOneWidget);
        expect(
          tester.getTopLeft(find.byKey(const ValueKey('olma'))).dy,
          greaterThan(tester.getTopLeft(find.byKey(const ValueKey('cola'))).dy),
        );
      },
    );

    testWidgets(
      'OwnerDashboardScreen renders delta badge, insights, category breakdown, TOP-10 sort & dead stock',
      (tester) async {
        final mockApi = _MockReportsApi();
        when(
          () => mockApi.getSummary(
            dateFrom: any(named: 'dateFrom'),
            dateTo: any(named: 'dateTo'),
          ),
        ).thenAnswer((_) async {
          return SummaryReportResponseDto(
            dateFrom: DateTime(2026, 12, 12),
            dateTo: DateTime(2026, 12, 12),
            totalRevenue: Decimal.parse('500000.00'),
            totalCost: Decimal.parse('350000.00'),
            grossProfit: Decimal.parse('150000.00'),
            salesCount: 10,
            paymentBreakdown: {'cash': Decimal.parse('500000.00')},
            averageBasket: Decimal.parse('50000.00'),
            grossMarginPct: Decimal.parse('30.0'),
            profitChangePct: Decimal.parse('18.5'),
            revenueChangePct: Decimal.parse('12.0'),
            insights: const [
              BusinessInsightDto(
                tone: 'success',
                title: "Sotuv o'sishi",
                detail: 'Tushum +12.0% ga oshdi.',
              ),
            ],
            categoryBreakdown: [
              CategoryPerformanceDto(
                categoryName: 'Ichimliklar',
                revenue: Decimal.parse('300000.00'),
                cost: Decimal.parse('200000.00'),
                profit: Decimal.parse('100000.00'),
                marginPct: Decimal.parse('33.3'),
                sharePct: Decimal.parse('60.0'),
                itemsSold: Decimal.fromInt(20),
              ),
            ],
            top10Products: [
              TopProductItemDto(
                productId: 'p1',
                name: 'Arzon Tovar',
                unitType: 'pcs',
                totalQtySold: Decimal.fromInt(50),
                totalRevenue: Decimal.parse('300000.00'),
                totalCost: Decimal.parse('270000.00'),
                grossProfit: Decimal.parse('30000.00'),
              ),
              TopProductItemDto(
                productId: 'p2',
                name: 'Foydali Tovar',
                unitType: 'pcs',
                totalQtySold: Decimal.fromInt(10),
                totalRevenue: Decimal.parse('200000.00'),
                totalCost: Decimal.parse('100000.00'),
                grossProfit: Decimal.parse('100000.00'),
              ),
            ],
            negativeStockProducts: const [],
            deadStockCount: 1,
            deadStockTotalValue: Decimal.parse('90000.00'),
            deadStockProducts: [
              DeadStockItemDto(
                productId: 'dead-1',
                name: 'Eski Krem',
                unitType: 'pcs',
                currentStock: Decimal.fromInt(3),
                costPrice: Decimal.parse('30000.00'),
                tiedUpValue: Decimal.parse('90000.00'),
              ),
            ],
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

        expect(find.text('Foyda ↑ +18.5% oldingi davrga'), findsOneWidget);
        expect(find.text('30% yalpi marja'), findsOneWidget);
        expect(
          find.text("Sotuv o'sishi: Tushum +12.0% ga oshdi"),
          findsOneWidget,
        );

        final catTitle = find.text("Toifalar bo'yicha savdo");
        await tester.scrollUntilVisible(
          catTitle,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(catTitle, findsOneWidget);

        final deadTitle = find.text('Muzlagan tovarlar (1)');
        await tester.scrollUntilVisible(
          deadTitle,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(deadTitle, findsOneWidget);
        expect(find.text('Eski Krem'), findsOneWidget);
      },
    );
  });
}
