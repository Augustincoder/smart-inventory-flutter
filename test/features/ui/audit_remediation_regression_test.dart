import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/constants/app_strings_uz.dart';
import 'package:smart_inventory_app/core/security/token_storage.dart';
import 'package:smart_inventory_app/core/theme/app_theme.dart';
import 'package:smart_inventory_app/core/widgets/app_ui_components.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/inventory/presentation/standalone_stock_receipt_screen.dart';
import 'package:smart_inventory_app/features/products/domain/product_inventory_metrics.dart';
import 'package:smart_inventory_app/features/sales/presentation/sales_controller.dart';

class _StubAuthController extends AuthController {
  _StubAuthController(this._user);

  final UserModel _user;

  @override
  AuthState build() => AuthState.authenticated(_user);
}

class _NoopTokenStorage implements TokenStorage {
  _NoopTokenStorage();

  @override
  Future<String?> getAccessToken() async => 'tok';

  @override
  Future<String?> getRefreshToken() async => 'ref';

  @override
  Future<UserModel?> getCachedUser() async => null;

  @override
  Future<void> saveSession(TokenResponseModel session) async {}

  @override
  Future<void> clearAll() async {}
}

UserModel _makeUser(UserRole role) {
  final now = DateTime.utc(2026, 12, 25);
  return UserModel(
    id: role == UserRole.owner ? 'owner-1' : 'cashier-1',
    username: role == UserRole.owner ? 'owner' : 'cashier1',
    fullName: role == UserRole.owner ? 'Do\'kon Egasi' : 'Sotuvchi',
    role: role,
    isActive: true,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Audit remediation regression tests', () {
    test('ProductInventoryMetrics.markupPrice never rounds cheap items to zero', () {
      final selling = ProductInventoryMetrics.markupPrice(
        costPrice: Decimal.fromInt(30),
        markupPercent: 15,
      );
      expect(selling > Decimal.zero, isTrue);
      expect(selling, Decimal.parse('34.5'));
    });

    test('SyncDao.requeueAllFailedEvents moves failed events back to pending', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final now = DateTime.utc(2026, 12, 25);
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              eventId: 'ev-fail-1',
              eventType: 'write_off',
              payloadJson: '{"product_id":"p1","quantity":"1.000","note":"Test"}',
              status: const Value('failed'),
              occurredAt: now,
              createdAt: now,
            ),
          );

      final requeued = await db.syncDao.requeueAllFailedEvents();
      expect(requeued, 1);

      final row = await db.syncDao.getOutboxEvent('ev-fail-1');
      expect(row?.status, 'pending');
    });

    test('SalesController.submitWriteOff rejects fractional pcs quantity', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final now = DateTime.utc(2026, 12, 25);
      await db.into(db.localProducts).insert(
            LocalProductsCompanion.insert(
              id: 'p-pcs-1',
              name: 'Cola 1L',
              unitType: 'pcs',
              packageQty: Decimal.one,
              sellingPrice: Decimal.fromInt(12000),
              serverStock: Decimal.fromInt(10),
              minStock: Decimal.zero,
              updatedAt: now,
            ),
          );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      expect(
        () => container.read(salesControllerProvider).submitWriteOff(
              productId: 'p-pcs-1',
              quantity: Decimal.parse('0.5'),
              note: 'Singan',
            ),
        throwsA(isA<SalesOperationException>()),
      );
    });

    testWidgets(
      'StandaloneStockReceiptScreen hides cashier banner for Owner and hides AI button for Cashier',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await db.close();
        });

        // Owner empty state must NOT show "Sotuvchi kirimi..."
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              appDatabaseProvider.overrideWithValue(db),
              tokenStorageProvider.overrideWithValue(_NoopTokenStorage()),
              authControllerProvider.overrideWith(
                () => _StubAuthController(_makeUser(UserRole.owner)),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(body: StandaloneStockReceiptScreen()),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.textContaining('Sotuvchi kirimi'), findsNothing);
        expect(find.text(AppStringsUz.aiInvoiceScanButton), findsOneWidget);

        // Cashier empty state MUST show cashier info banner and MUST NOT show AI Invoice button
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('cashier_scope'),
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              appDatabaseProvider.overrideWithValue(db),
              tokenStorageProvider.overrideWithValue(_NoopTokenStorage()),
              authControllerProvider.overrideWith(
                () => _StubAuthController(_makeUser(UserRole.cashier)),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(body: StandaloneStockReceiptScreen()),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.textContaining('Sotuvchi kirimi'), findsOneWidget);
        expect(find.text(AppStringsUz.aiInvoiceScanButton), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 50));
      },
    );

    testWidgets(
      'AppPillTrack, AppGroupedSection, and AppFloatingSheetFrame render cleanly at 360dp',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var selected = 'bugun';
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  StatefulBuilder(
                    builder: (context, setState) => AppPillTrack<String>(
                      values: const ['bugun', 'kecha', '7 kun', '30 kun'],
                      selected: selected,
                      labelBuilder: (v) => v,
                      onChanged: (v) => setState(() => selected = v),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const AppGroupedSection(
                    title: 'Boshqaruv',
                    children: [
                      ListTile(title: Text('Ilova versiyasi')),
                      ListTile(title: Text('Xodimlar')),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const AppFloatingSheetFrame(
                    title: 'Tarozi',
                    subtitle: "15 000 so'm / kg",
                    child: Text('Kontent'),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('bugun'), findsOneWidget);
        expect(find.text('Boshqaruv'), findsOneWidget);
        expect(find.text('Ilova versiyasi'), findsOneWidget);
        expect(find.text('Tarozi'), findsOneWidget);
        await tester.tap(find.text('30 kun'));
        await tester.pumpAndSettle();
        expect(selected, '30 kun');
      },
    );
  });
}
