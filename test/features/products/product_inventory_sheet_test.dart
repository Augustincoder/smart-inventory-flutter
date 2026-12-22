import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show Value;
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
import 'package:smart_inventory_app/data/local/daos/product_dao.dart';
import 'package:smart_inventory_app/data/remote/catalog_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/products/domain/product_inventory_metrics.dart';
import 'package:smart_inventory_app/features/products/presentation/product_catalog_screen.dart';
import 'package:smart_inventory_app/features/products/presentation/widgets/product_inventory_sheet.dart';
import 'package:smart_inventory_app/sync/sync_engine.dart';
import 'package:smart_inventory_app/sync/sync_state.dart';

class _MockCatalogApi extends Mock implements CatalogApi {}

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

void _set360dpPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

ProductWithEffectiveStock _makeEntry({
  required String id,
  required String name,
  required Decimal sellingPrice,
  Decimal? costPrice,
  required Decimal stock,
  Decimal? minStock,
  String? categoryId,
  String? barcode,
  String? shortCode,
  bool isQuickPick = false,
}) {
  return ProductWithEffectiveStock(
    product: LocalProduct(
      id: id,
      categoryId: categoryId,
      barcode: barcode,
      shortCode: shortCode,
      name: name,
      unitType: 'pcs',
      packageQty: Decimal.one,
      costPrice: costPrice,
      sellingPrice: sellingPrice,
      minStock: minStock ?? Decimal.fromInt(5),
      serverStock: stock,
      isQuickPick: isQuickPick,
      version: 1,
      updatedAt: DateTime.utc(2026, 12, 1),
    ),
    effectiveStock: stock,
  );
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

  group('ProductInventoryMetrics', () {
    test('computes unit metrics for profitable, loss, null-cost & negative stock', () {
      final profitable = _makeEntry(
        id: 'p1',
        name: 'Axe',
        costPrice: Decimal.parse('25000.00'),
        sellingPrice: Decimal.parse('30000.00'),
        stock: Decimal.fromInt(10),
      );
      final m1 = ProductInventoryMetrics.forProduct(profitable);
      expect(m1.unitProfit, Decimal.parse('5000.00'));
      expect(m1.marginPct, Decimal.parse('16.7'));
      expect(m1.markupPct, Decimal.parse('20.0'));
      expect(m1.stockCostValue, Decimal.parse('250000.00'));
      expect(m1.stockRetailValue, Decimal.parse('300000.00'));
      expect(m1.isLossPrice, isFalse);

      final loss = _makeEntry(
        id: 'p2',
        name: 'Shakar',
        costPrice: Decimal.parse('13000.00'),
        sellingPrice: Decimal.parse('12000.00'),
        stock: Decimal.fromInt(4),
      );
      final m2 = ProductInventoryMetrics.forProduct(loss);
      expect(m2.unitProfit, Decimal.parse('-1000.00'));
      expect(m2.isLossPrice, isTrue);
      expect(m2.stockCostValue, Decimal.parse('52000.00'));
      expect(m2.stockRetailValue, Decimal.parse('48000.00'));

      final nullCost = _makeEntry(
        id: 'p3',
        name: 'Suv',
        costPrice: null,
        sellingPrice: Decimal.parse('5000.00'),
        stock: Decimal.fromInt(3),
      );
      final m3 = ProductInventoryMetrics.forProduct(nullCost);
      expect(m3.unitProfit, isNull);
      expect(m3.marginPct, isNull);
      expect(m3.markupPct, isNull);
      expect(m3.stockCostValue, Decimal.zero);
      expect(m3.stockRetailValue, Decimal.parse('15000.00'));
      expect(m3.isLossPrice, isFalse);

      final negativeStock = _makeEntry(
        id: 'p4',
        name: 'Non',
        costPrice: Decimal.parse('2000.00'),
        sellingPrice: Decimal.parse('3000.00'),
        stock: Decimal.fromInt(-2),
      );
      final m4 = ProductInventoryMetrics.forProduct(negativeStock);
      expect(m4.stockCostValue, Decimal.zero);
      expect(m4.stockRetailValue, Decimal.zero);
      expect(m4.isLossPrice, isFalse);
    });

    test('summarizes catalog counts and exact warehouse totals', () {
      final summary = ProductInventoryMetrics.summarize([
        _makeEntry(
          id: 'p1',
          name: 'Axe',
          costPrice: Decimal.parse('25000.00'),
          sellingPrice: Decimal.parse('30000.00'),
          stock: Decimal.fromInt(10),
          minStock: Decimal.fromInt(5),
        ),
        _makeEntry(
          id: 'p2',
          name: 'Loss Low',
          costPrice: Decimal.parse('13000.00'),
          sellingPrice: Decimal.parse('12000.00'),
          stock: Decimal.fromInt(2),
          minStock: Decimal.fromInt(5),
        ),
        _makeEntry(
          id: 'p3',
          name: 'Zero',
          costPrice: Decimal.parse('5000.00'),
          sellingPrice: Decimal.parse('7000.00'),
          stock: Decimal.zero,
          minStock: Decimal.fromInt(2),
        ),
        _makeEntry(
          id: 'p4',
          name: 'Neg',
          costPrice: Decimal.parse('5000.00'),
          sellingPrice: Decimal.parse('7000.00'),
          stock: Decimal.fromInt(-1),
          minStock: Decimal.fromInt(2),
        ),
      ]);

      expect(summary.totalCount, 4);
      expect(summary.lowCount, 3);
      expect(summary.negativeCount, 1);
      expect(summary.zeroCount, 1);
      expect(summary.lossPriceCount, 1);
      expect(summary.totalCostValue, Decimal.parse('276000.00'));
      expect(summary.totalRetailValue, Decimal.parse('324000.00'));
      expect(summary.potentialProfit, Decimal.parse('48000.00'));
    });

    test('markupPrice rounds half-up to 100 UZS >= 500 and preserves < 500', () {
      expect(
        ProductInventoryMetrics.markupPrice(
          costPrice: Decimal.parse('25000.00'),
          markupPercent: 20,
        ),
        Decimal.parse('30000.00'),
      );
      expect(
        ProductInventoryMetrics.markupPrice(
          costPrice: Decimal.parse('1000.00'),
          markupPercent: 15,
        ),
        Decimal.parse('1200.00'),
      );
      expect(
        ProductInventoryMetrics.markupPrice(
          costPrice: Decimal.parse('200.00'),
          markupPercent: 25,
        ),
        Decimal.parse('250.00'),
      );
      expect(
        ProductInventoryMetrics.markupPrice(
          costPrice: Decimal.zero,
          markupPercent: 20,
        ),
        Decimal.zero,
      );
    });
  });

  group('ProductCatalogScreen & ProductInventorySheet widget tests', () {
    late AppDatabase db;
    late SharedPreferences prefs;
    late _MockCatalogApi mockCatalogApi;
    var dbClosed = false;

    setUp(() async {
      dbClosed = false;
      SharedPreferences.setMockInitialValues(<String, Object>{
        'device_id': 'android-catalog-test',
      });
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase(NativeDatabase.memory());
      mockCatalogApi = _MockCatalogApi();

      when(
        () => mockCatalogApi.updateProduct(any(), any()),
      ).thenAnswer((_) async => <String, dynamic>{'id': 'p-axe'});

      final now = DateTime.utc(2026, 12, 1);
      await db.into(db.localCategories).insert(
        LocalCategoriesCompanion.insert(
          id: 'cat-hygiene',
          name: 'Gigiyena',
          updatedAt: now,
        ),
      );
      await db.into(db.localCategories).insert(
        LocalCategoriesCompanion.insert(
          id: 'cat-grocery',
          name: 'Oziq-ovqat',
          updatedAt: now,
        ),
      );
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'p-axe',
          categoryId: const Value('cat-hygiene'),
          barcode: const Value('4600001112223'),
          shortCode: const Value('101'),
          name: 'axe dezodarant',
          unitType: 'pcs',
          packageQty: Decimal.one,
          costPrice: Value(Decimal.parse('25000.00')),
          sellingPrice: Decimal.parse('30000.00'),
          minStock: Decimal.fromInt(5),
          serverStock: Decimal.fromInt(10),
          isQuickPick: const Value(false),
          updatedAt: now,
        ),
        LocalProductsCompanion.insert(
          id: 'p-sugar',
          categoryId: const Value('cat-grocery'),
          name: 'Shakar',
          unitType: 'kg',
          packageQty: Decimal.one,
          costPrice: Value(Decimal.parse('13000.00')),
          sellingPrice: Decimal.parse('12000.00'),
          minStock: Decimal.fromInt(5),
          serverStock: Decimal.fromInt(2),
          updatedAt: now,
        ),
      ]);
    });

    tearDown(() async {
      if (!dbClosed) {
        await db.close();
      }
    });

    Future<void> disposeAndClose(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
      await tester.runAsync(() async {
        await db.close();
        dbClosed = true;
      });
    }

    Widget buildCatalogApp() {
      return ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authControllerProvider.overrideWith(_FakeOwnerAuth.new),
          appDatabaseProvider.overrideWithValue(db),
          catalogApiProvider.overrideWithValue(mockCatalogApi),
          syncEngineProvider.overrideWith(_NoopSyncEngine.new),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: ProductCatalogScreen()),
        ),
      );
    }

    testWidgets(
      'card tap opens ProductInventorySheet, Zararda chip filters, category picker works, sort cycles',
      (tester) async {
        _set360dpPhoneViewport(tester);
        await tester.pumpWidget(buildCatalogApp());
        await tester.pumpAndSettle();

        // Summary strip & conditional Zararda (1) chip
        expect(find.textContaining('2 ta tovar'), findsOneWidget);
        expect(find.text('Zararda (1)'), findsOneWidget);

        // Sort cycles through all 4 modes
        expect(find.text('Saralash: A–Z'), findsOneWidget);
        await tester.tap(find.text('Saralash: A–Z'));
        await tester.pump();
        expect(find.text('Saralash: Kam qoldiq'), findsOneWidget);
        await tester.tap(find.text('Saralash: Kam qoldiq'));
        await tester.pump();
        expect(find.text("Saralash: Band mablag' ↓"), findsOneWidget);
        await tester.tap(find.text("Saralash: Band mablag' ↓"));
        await tester.pump();
        expect(find.text('Saralash: Narx ↓'), findsOneWidget);

        // Zararda (1) filters down to Shakar
        await tester.tap(find.text('Zararda (1)'));
        await tester.pumpAndSettle();
        expect(find.text('Shakar'), findsOneWidget);
        expect(find.text('axe dezodarant'), findsNothing);
        await tester.tap(find.text('Zararda (1)'));
        await tester.pumpAndSettle();

        // Category picker opens sheet with counts & filters
        await tester.tap(find.text('Toifa: Barchasi'));
        await tester.pumpAndSettle();
        expect(find.text('Toifa tanlang'), findsOneWidget);
        final gigiyenaTile = find.widgetWithText(ListTile, 'Gigiyena');
        expect(gigiyenaTile, findsOneWidget);
        await tester.tap(gigiyenaTile);
        await tester.pumpAndSettle();
        expect(find.text('Toifa: Gigiyena'), findsOneWidget);
        expect(find.text('axe dezodarant'), findsOneWidget);
        expect(find.text('Shakar'), findsNothing);

        // Tapping card opens ProductInventorySheet directly (not Edit Product)
        await tester.tap(find.text('axe dezodarant'));
        await tester.pumpAndSettle();

        expect(find.byType(ProductInventorySheet), findsOneWidget);
        expect(find.text('Tovarni tahrirlash'), findsNothing);
        expect(find.text('Ombordagi qiymat (tannarx)'), findsOneWidget);
        expect(find.text('Narxni tez yangilash'), findsOneWidget);
        expect(find.text('Chiqarish'), findsOneWidget);
        expect(
          find.text("To'liq tahrirlash (shtrix-kod, nom, qadoq)"),
          findsOneWidget,
        );

        await disposeAndClose(tester);
      },
    );

    testWidgets(
      '+20% markup updates preview, and toggling Quick Pick persists across price save',
      (tester) async {
        _set360dpPhoneViewport(tester);
        await tester.pumpWidget(buildCatalogApp());
        await tester.pumpAndSettle();

        await tester.tap(find.text('axe dezodarant'));
        await tester.pumpAndSettle();

        // Toggle Quick Pick first
        final switchFinder = find.byType(Switch);
        await tester.ensureVisible(switchFinder);
        await tester.pumpAndSettle();
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        // Tap +25% markup -> 25 000 * 1.25 = 31 250 -> 31 300 (ROUND_HALF_UP to 100)
        final plus25 = find.text('+25%');
        await tester.ensureVisible(plus25);
        await tester.pumpAndSettle();
        await tester.tap(plus25);
        await tester.pump();

        final field = tester.widget<MoneyField>(find.byType(MoneyField));
        expect(field.controller.text, '31 300');
        expect(
          find.textContaining('1 dona foyda: +6 300 so\'m'),
          findsOneWidget,
        );

        final saveBtn = find.text('Narxni saqlash');
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final calls = verify(
          () => mockCatalogApi.updateProduct('p-axe', captureAny()),
        ).captured;
        expect(calls.length, 2);

        final toggleReq = calls[0] as ProductUpsertRequest;
        expect(toggleReq.isQuickPick, isTrue);
        expect(toggleReq.sellingPrice, Decimal.parse('30000.00'));

        final priceReq = calls[1] as ProductUpsertRequest;
        expect(priceReq.isQuickPick, isTrue);
        expect(priceReq.sellingPrice, Decimal.parse('31300.00'));
        expect(priceReq.barcode, '4600001112223');
        expect(priceReq.categoryId, 'cat-hygiene');

        await disposeAndClose(tester);
      },
    );
  });
}
