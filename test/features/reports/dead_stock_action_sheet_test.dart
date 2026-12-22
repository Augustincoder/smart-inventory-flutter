import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' hide isNull;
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
import 'package:smart_inventory_app/data/remote/catalog_api.dart';
import 'package:smart_inventory_app/data/remote/reports_api.dart';
import 'package:smart_inventory_app/features/reports/domain/dead_stock_clearance_calc.dart';
import 'package:smart_inventory_app/features/reports/presentation/owner_dashboard_screen.dart';
import 'package:smart_inventory_app/features/reports/presentation/widgets/dead_stock_action_sheet.dart';
import 'package:smart_inventory_app/sync/sync_engine.dart';
import 'package:smart_inventory_app/sync/sync_state.dart';

class _MockCatalogApi extends Mock implements CatalogApi {}

class _MockReportsApi extends Mock implements ReportsApi {}

class _NoopSyncEngine extends SyncEngine {
  @override
  SyncState build() {
    return const SyncState(
      phase: SyncPhase.idle,
      isOnline: true,
      pendingCount: 0,
      failedCount: 0,
    );
  }

  @override
  Future<SyncResult> syncNow({
    bool respectBackoff = false,
    bool forceFollowUp = false,
  }) async {
    return const SyncResult(outcome: SyncOutcome.completed);
  }
}

void main() {
  setUpAll(() {
    registerFallbackValue(
      ProductUpsertRequest(
        name: 'Fallback',
        unitType: 'pcs',
        packageQty: Decimal.one,
        costPrice: Decimal.zero,
        sellingPrice: Decimal.one,
        minStock: Decimal.zero,
        isQuickPick: false,
      ),
    );
  });

  group('DeadStockClearanceCalc', () {
    test('calculates -10%, -20%, -30% rounded to 100 UZS (ROUND_HALF_UP)', () {
      final selling = Decimal.parse('130000.00');
      expect(
        DeadStockClearanceCalc.discountedPrice(
          sellingPrice: selling,
          discountPercent: 10,
        ),
        Decimal.parse('117000.00'),
      );
      expect(
        DeadStockClearanceCalc.discountedPrice(
          sellingPrice: selling,
          discountPercent: 20,
        ),
        Decimal.parse('104000.00'),
      );
      expect(
        DeadStockClearanceCalc.discountedPrice(
          sellingPrice: selling,
          discountPercent: 30,
        ),
        Decimal.parse('91000.00'),
      );

      // Rounds half-up to nearest 100 UZS for >= 500 UZS
      expect(
        DeadStockClearanceCalc.discountedPrice(
          sellingPrice: Decimal.parse('1000.00'),
          discountPercent: 15,
        ),
        Decimal.parse('900.00'),
      );

      // Small price < 500 UZS keeps exact money precision and never rounds to 0
      expect(
        DeadStockClearanceCalc.discountedPrice(
          sellingPrice: Decimal.parse('250.00'),
          discountPercent: 20,
        ),
        Decimal.parse('200.00'),
      );
      expect(
        DeadStockClearanceCalc.discountedPrice(
          sellingPrice: Decimal.parse('100.00'),
          discountPercent: 30,
        ),
        Decimal.parse('70.00'),
      );
      expect(
        DeadStockClearanceCalc.discountedPrice(
          sellingPrice: Decimal.zero,
          discountPercent: 20,
        ),
        Decimal.zero,
      );
    });

    test('evaluates profit, break-even, and loss outcomes accurately', () {
      final cost = Decimal.parse('90000.00');
      final stock = Decimal.fromInt(15);
      final current = Decimal.parse('130000.00');

      final profitImpact = DeadStockClearanceCalc.evaluate(
        newSellingPrice: Decimal.parse('104000.00'),
        costPrice: cost,
        stock: stock,
        currentSellingPrice: current,
      );
      expect(profitImpact.outcome, ClearanceOutcome.profit);
      expect(profitImpact.unitProfit, Decimal.parse('14000.00'));
      expect(profitImpact.totalCashReturn, Decimal.parse('1560000.00'));
      expect(profitImpact.totalProfitOrLoss, Decimal.parse('210000.00'));
      expect(profitImpact.discountFromCurrentPct, Decimal.parse('20.0'));
      expect(profitImpact.marginPct, Decimal.parse('13.5'));

      final breakEven = DeadStockClearanceCalc.evaluate(
        newSellingPrice: cost,
        costPrice: cost,
        stock: stock,
        currentSellingPrice: current,
      );
      expect(breakEven.outcome, ClearanceOutcome.breakEven);
      expect(breakEven.unitProfit, Decimal.parse('0.00'));
      expect(breakEven.totalCashReturn, Decimal.parse('1350000.00'));
      expect(breakEven.totalProfitOrLoss, Decimal.parse('0.00'));
      expect(breakEven.discountFromCurrentPct, Decimal.parse('30.8'));
      expect(breakEven.marginPct, Decimal.parse('0.0'));

      final lossImpact = DeadStockClearanceCalc.evaluate(
        newSellingPrice: Decimal.parse('80000.00'),
        costPrice: cost,
        stock: stock,
        currentSellingPrice: current,
      );
      expect(lossImpact.outcome, ClearanceOutcome.loss);
      expect(lossImpact.unitProfit, Decimal.parse('-10000.00'));
      expect(lossImpact.totalCashReturn, Decimal.parse('1200000.00'));
      expect(lossImpact.totalProfitOrLoss, Decimal.parse('-150000.00'));
      expect(lossImpact.discountFromCurrentPct, Decimal.parse('38.5'));
      expect(lossImpact.marginPct, Decimal.parse('-12.5'));
    });
  });

  group('DeadStockActionSheet widget tests', () {
    late AppDatabase db;
    late SharedPreferences prefs;
    late _MockCatalogApi mockCatalogApi;
    late _MockReportsApi mockReportsApi;

    final sheaItem = DeadStockItemDto(
      productId: 'p-shea',
      name: 'Shea Butter namlantiruvchi',
      unitType: 'pcs',
      currentStock: Decimal.fromInt(15),
      costPrice: Decimal.parse('90000.00'),
      tiedUpValue: Decimal.parse('1350000.00'),
    );

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase(NativeDatabase.memory());
      mockCatalogApi = _MockCatalogApi();
      mockReportsApi = _MockReportsApi();

      when(
        () => mockCatalogApi.updateProduct(any(), any()),
      ).thenAnswer((_) async => <String, dynamic>{'id': 'p-shea'});
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> seedSheaProduct({bool isQuickPick = false}) async {
      await db.into(db.localProducts).insert(
        LocalProductsCompanion.insert(
          id: 'p-shea',
          categoryId: const Value('cat-1'),
          barcode: const Value('8806173473472'),
          name: 'Shea Butter namlantiruvchi',
          unitType: 'pcs',
          packageQty: Decimal.one,
          costPrice: Value(Decimal.parse('90000.00')),
          sellingPrice: Decimal.parse('130000.00'),
          minStock: Decimal.fromInt(5),
          serverStock: Decimal.fromInt(15),
          isQuickPick: Value(isQuickPick),
          updatedAt: DateTime.utc(2026, 12, 1),
        ),
      );
    }

    testWidgets(
      'tapping dead stock row on OwnerDashboardScreen opens DeadStockActionSheet',
      (tester) async {
        await seedSheaProduct();
        when(
          () => mockReportsApi.getSummary(
            dateFrom: any(named: 'dateFrom'),
            dateTo: any(named: 'dateTo'),
          ),
        ).thenAnswer((_) async {
          return SummaryReportResponseDto(
            dateFrom: DateTime(2026, 12, 22),
            dateTo: DateTime(2026, 12, 22),
            totalRevenue: Decimal.parse('120000.00'),
            totalCost: Decimal.parse('16417.50'),
            grossProfit: Decimal.parse('103582.50'),
            salesCount: 2,
            paymentBreakdown: {'cash': Decimal.parse('120000.00')},
            top10Products: const [],
            negativeStockProducts: const [],
            deadStockCount: 1,
            deadStockTotalValue: Decimal.parse('1350000.00'),
            deadStockProducts: [sheaItem],
          );
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              appDatabaseProvider.overrideWithValue(db),
              catalogApiProvider.overrideWithValue(mockCatalogApi),
              reportsApiProvider.overrideWithValue(mockReportsApi),
              syncEngineProvider.overrideWith(_NoopSyncEngine.new),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(body: OwnerDashboardScreen()),
            ),
          ),
        );

        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        final rowFinder = find.text('Shea Butter namlantiruvchi');
        await tester.scrollUntilVisible(
          rowFinder,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(rowFinder);
        await tester.pumpAndSettle();
        await tester.tap(rowFinder);
        await tester.pumpAndSettle();

        // Opened bottom sheet instead of navigating to Edit Product
        final sheetFinder = find.byType(DeadStockActionSheet);
        expect(sheetFinder, findsOneWidget);
        expect(find.text('Tovarni tahrirlash'), findsNothing);
        expect(
          find.descendant(of: sheetFinder, matching: find.text("Band mablag'")),
          findsOneWidget,
        );
        expect(
          find.descendant(of: sheetFinder, matching: find.text('Tannarx')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: sheetFinder, matching: find.text('Sotuv narxi')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: sheetFinder, matching: find.text('-10%')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: sheetFinder, matching: find.text('-20%')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: sheetFinder, matching: find.text('-30%')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: sheetFinder, matching: find.text('Tannarxda')),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      '-20% preset updates preview and saves discounted price, preserving fields',
      (tester) async {
        await seedSheaProduct();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              appDatabaseProvider.overrideWithValue(db),
              catalogApiProvider.overrideWithValue(mockCatalogApi),
              syncEngineProvider.overrideWith(_NoopSyncEngine.new),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () =>
                        showDeadStockActionSheet(context, item: sheaItem),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('-20%'));
        await tester.pump();

        final field = tester.widget<MoneyField>(find.byType(MoneyField));
        expect(field.controller.text, '104 000');
        expect(
          find.textContaining('1 dona foyda: +14 000 so\'m'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Jami tushum: 1 560 000 so\'m'),
          findsOneWidget,
        );

        await tester.tap(find.text('Aksiya narxini saqlash (-20%)'));
        await tester.pumpAndSettle();

        final captured =
            verify(
                  () => mockCatalogApi.updateProduct('p-shea', captureAny()),
                ).captured.single
                as ProductUpsertRequest;
        expect(captured.sellingPrice, Decimal.parse('104000.00'));
        expect(captured.costPrice, Decimal.parse('90000.00'));
        expect(captured.barcode, '8806173473472');
        expect(captured.categoryId, 'cat-1');
        expect(captured.isQuickPick, isFalse);
      },
    );

    testWidgets(
      'Tannarxda preset sets cost price and shows break-even banner',
      (tester) async {
        await seedSheaProduct();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              appDatabaseProvider.overrideWithValue(db),
              catalogApiProvider.overrideWithValue(mockCatalogApi),
              syncEngineProvider.overrideWith(_NoopSyncEngine.new),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () =>
                        showDeadStockActionSheet(context, item: sheaItem),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Tannarxda'));
        await tester.pump();

        final field = tester.widget<MoneyField>(find.byType(MoneyField));
        expect(field.controller.text, '90 000');
        expect(
          find.textContaining('Tannarxda (zararsiz)'),
          findsOneWidget,
        );
        expect(
          find.textContaining('1 350 000 so\'m naqd qaytadi'),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'toggling Quick Pick persists isQuickPick when saving price next',
      (tester) async {
        await seedSheaProduct(isQuickPick: false);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              appDatabaseProvider.overrideWithValue(db),
              catalogApiProvider.overrideWithValue(mockCatalogApi),
              syncEngineProvider.overrideWith(_NoopSyncEngine.new),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () =>
                        showDeadStockActionSheet(context, item: sheaItem),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        final switchFinder = find.byType(Switch);
        await tester.ensureVisible(switchFinder);
        await tester.pumpAndSettle();
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        final minus10 = find.text('-10%');
        await tester.ensureVisible(minus10);
        await tester.pumpAndSettle();
        await tester.tap(minus10);
        await tester.pump();
        final saveBtn = find.text('Aksiya narxini saqlash (-10%)');
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final calls = verify(
          () => mockCatalogApi.updateProduct('p-shea', captureAny()),
        ).captured;
        expect(calls.length, 2);

        final toggleReq = calls[0] as ProductUpsertRequest;
        expect(toggleReq.isQuickPick, isTrue);
        expect(toggleReq.sellingPrice, Decimal.parse('130000.00'));

        final priceReq = calls[1] as ProductUpsertRequest;
        expect(priceReq.isQuickPick, isTrue);
        expect(priceReq.sellingPrice, Decimal.parse('117000.00'));
      },
    );

    testWidgets(
      'falls back gracefully when local product is missing from Drift',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              appDatabaseProvider.overrideWithValue(db),
              catalogApiProvider.overrideWithValue(mockCatalogApi),
              syncEngineProvider.overrideWith(_NoopSyncEngine.new),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () =>
                        showDeadStockActionSheet(context, item: sheaItem),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('Shea Butter namlantiruvchi'), findsOneWidget);
        expect(find.text("Band mablag'"), findsOneWidget);
        expect(find.text('Aksiya narxi (tez sotish)'), findsNothing);
        expect(find.text('Reviziya'), findsOneWidget);
        expect(find.text('Hisobdan chiqarish'), findsOneWidget);
        expect(
          find.text("To'liq tahrirlash (shtrix-kod, nom, toifa)"),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });
}
