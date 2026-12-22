import 'dart:math' as math;

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/app.dart';
import 'package:smart_inventory_app/core/config/app_config.dart';
import 'package:smart_inventory_app/core/constants/app_strings_uz.dart';
import 'package:smart_inventory_app/core/network/api_exception.dart';
import 'package:smart_inventory_app/core/network/failure_mapper.dart';
import 'package:smart_inventory_app/core/security/token_storage.dart';
import 'package:smart_inventory_app/core/theme/app_theme.dart';
import 'package:smart_inventory_app/core/theme/app_tokens.dart';
import 'package:smart_inventory_app/core/utils/business_date_formatter.dart';
import 'package:smart_inventory_app/core/utils/package_calculator.dart';
import 'package:smart_inventory_app/core/utils/stock_formatter.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/auth_api.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';
import 'package:smart_inventory_app/features/auth/presentation/auth_controller.dart';
import 'package:smart_inventory_app/features/shell/presentation/role_shell_screen.dart';
import 'package:smart_inventory_app/features/shell/presentation/sync_status_banner.dart';
import 'package:smart_inventory_app/sync/connectivity_watcher.dart';
import 'package:smart_inventory_app/sync/sync_engine.dart';
import 'package:smart_inventory_app/sync/sync_state.dart';

double _relativeLuminance(Color c) {
  double channel(double v) {
    return v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * channel(c.r) +
      0.7152 * channel(c.g) +
      0.0722 * channel(c.b);
}

double _contrastRatio(Color fg, Color bg) {
  final l1 = _relativeLuminance(fg);
  final l2 = _relativeLuminance(bg);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

class _FakeTokenStorage implements TokenStorage {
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

class _FakeAuthApi implements AuthApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GraceExpiredAuthController extends AuthController {
  @override
  AuthState build() {
    final now = DateTime.utc(2026, 12, 22);
    return AuthState.authenticated(
      UserModel(
        id: 'cashier-1',
        username: 'cashier1',
        fullName: 'Ali Sotuvchi',
        role: UserRole.cashier,
        isActive: true,
        createdAt: now,
        updatedAt: now,
      ),
      trustState: SessionTrustState.offlineGraceExpired,
    );
  }
}

class _OnlineIdleSyncEngine extends SyncEngine {
  @override
  SyncState build() {
    return const SyncState(
      phase: SyncPhase.idle,
      isOnline: true,
      pendingCount: 0,
      failedCount: 0,
    );
  }
}

void main() {
  group('UX-03: WCAG AA color contrast', () {
    test('primary semantic colors achieve >= 4.5:1 contrast on white and canvas', () {
      for (final fg in [
        AppColors.emerald,
        AppColors.crimson,
        AppColors.amberInk,
        AppColors.inkMuted,
      ]) {
        expect(
          _contrastRatio(fg, AppColors.surface),
          greaterThanOrEqualTo(4.5),
          reason: '$fg should pass WCAG AA on white surface',
        );
        expect(
          _contrastRatio(fg, AppColors.canvas),
          greaterThanOrEqualTo(4.5),
          reason: '$fg should pass WCAG AA on light canvas',
        );
      }
    });
  });

  group('UX-01 & UX-02: Theme typography and touch targets', () {
    test('NavigationBar labels are >= 12sp and IconButton minSize is >= 48x48', () {
      final theme = AppTheme.light();
      final selectedStyle = theme.navigationBarTheme.labelTextStyle!.resolve(
        {WidgetState.selected},
      )!;
      final unselectedStyle = theme.navigationBarTheme.labelTextStyle!.resolve(
        {},
      )!;
      expect(selectedStyle.fontSize, greaterThanOrEqualTo(12));
      expect(unselectedStyle.fontSize, greaterThanOrEqualTo(12));

      final minSize = theme.iconButtonTheme.style!.minimumSize!.resolve({});
      expect(minSize!.width, greaterThanOrEqualTo(48));
      expect(minSize.height, greaterThanOrEqualTo(48));
    });
  });

  group('UX-04: Double header detection', () {
    test('identifies sub-pages with AppSubPageHeader vs top-level tabs', () {
      expect(RoleShellScreen.hasOwnSubPageHeader('/owner/products/new'), isTrue);
      expect(
        RoleShellScreen.hasOwnSubPageHeader('/owner/products/abc/edit'),
        isTrue,
      );
      expect(
        RoleShellScreen.hasOwnSubPageHeader('/owner/inventory/receipt'),
        isTrue,
      );
      expect(
        RoleShellScreen.hasOwnSubPageHeader('/owner/inventory/stocktaking'),
        isTrue,
      );
      expect(
        RoleShellScreen.hasOwnSubPageHeader('/owner/inventory/alerts'),
        isTrue,
      );
      expect(RoleShellScreen.hasOwnSubPageHeader('/owner/finance'), isTrue);
      expect(RoleShellScreen.hasOwnSubPageHeader('/owner/users'), isTrue);
      expect(RoleShellScreen.hasOwnSubPageHeader('/inventory/receipt'), isTrue);
      expect(RoleShellScreen.hasOwnSubPageHeader('/debts'), isTrue);
      expect(RoleShellScreen.hasOwnSubPageHeader('/sales/write-off'), isTrue);
      expect(RoleShellScreen.hasOwnSubPageHeader('/sales/123'), isTrue);

      expect(RoleShellScreen.hasOwnSubPageHeader('/pos'), isFalse);
      expect(RoleShellScreen.hasOwnSubPageHeader('/stock'), isFalse);
      expect(RoleShellScreen.hasOwnSubPageHeader('/sales'), isFalse);
      expect(RoleShellScreen.hasOwnSubPageHeader('/owner/dashboard'), isFalse);
      expect(
        RoleShellScreen.hasOwnSubPageHeader('/owner/shopping-list'),
        isFalse,
      );
      expect(RoleShellScreen.hasOwnSubPageHeader('/owner/inventory'), isFalse);
      expect(RoleShellScreen.hasOwnSubPageHeader('/owner/settings'), isFalse);
    });
  });

  group('UX-06: Terminology unification', () {
    test('core Uzbek strings avoid legacy Russian loanwords', () {
      expect(AppStringsUz.writeOffTitle, 'Hisobdan chiqarish');
      expect(AppStringsUz.writeOffSuccess, 'Hisobdan chiqarish saqlandi!');
      expect(
        AppStringsUz.supplierNoteHint,
        'Yetkazib beruvchi / bozor (ixtiyoriy)',
      );
      expect(AppStringsUz.writeOffTitle, isNot(contains('Spisaniya')));
      expect(AppStringsUz.supplierNoteHint, isNot(contains('Postavshik')));
    });
  });

  group('Shared services: PackageCalculator, BusinessDateFormatter, FailureMapper', () {
    test('PackageCalculator formats conversions and exact Decimal remainders', () {
      expect(PackageCalculator.normalizedPackName(null), 'qadoq');
      expect(PackageCalculator.normalizedPackName('  blok  '), 'blok');

      expect(
        PackageCalculator.formatPackConversion(
          packageQty: Decimal.one,
          unitType: 'pcs',
        ),
        isNull,
      );
      expect(
        PackageCalculator.formatPackConversion(
          packageQty: Decimal.fromInt(12),
          packageName: 'blok',
          unitType: 'pcs',
        ),
        '1 blok = 12 dona',
      );
      expect(
        PackageCalculator.formatPackBreakdown(
          stock: Decimal.fromInt(24),
          packageQty: Decimal.fromInt(12),
          packageName: 'blok',
          unitType: 'pcs',
        ),
        '2 blok',
      );
      expect(
        PackageCalculator.formatPackBreakdown(
          stock: Decimal.fromInt(27),
          packageQty: Decimal.fromInt(12),
          packageName: 'blok',
          unitType: 'pcs',
        ),
        '2 blok + 3 dona',
      );
      expect(
        PackageCalculator.formatPackBreakdown(
          stock: Decimal.fromInt(5),
          packageQty: Decimal.fromInt(12),
          packageName: 'blok',
          unitType: 'pcs',
        ),
        isNull,
      );
    });

    test('BusinessDateFormatter uses Tashkent UTC+5 calendar day', () {
      // 2026-12-21 20:30 UTC is 2026-12-22 01:30 in Tashkent (UTC+5)
      final instant = DateTime.utc(2026, 12, 21, 20, 30);
      final nowUtc = DateTime.utc(2026, 12, 22, 6, 0);
      expect(BusinessDateFormatter.formatUzDate(instant), '22.12.2026');
      expect(
        BusinessDateFormatter.formatUzDateTime(instant),
        '22.12.2026 01:30',
      );
      expect(
        BusinessDateFormatter.formatUzDayHeading(instant, now: nowUtc),
        'Bugun, 22.12.2026',
      );
      expect(
        BusinessDateFormatter.formatUzDayHeading(
          DateTime.utc(2026, 12, 21, 10, 0),
          now: nowUtc,
        ),
        'Kecha, 21.12.2026',
      );
    });

    test('StockFormatter formats qty and pack breakdown using Decimal', () {
      expect(
        StockFormatter.formatQty(Decimal.fromInt(15), unitType: 'pcs'),
        '15 dona',
      );
      expect(
        StockFormatter.formatWithPack(
          stock: Decimal.fromInt(27),
          packageQty: Decimal.fromInt(12),
          packageName: 'blok',
          unitType: 'pcs',
        ),
        '27 dona (2 blok + 3 dona)',
      );
      expect(
        StockFormatter.formatWithPack(
          stock: Decimal.fromInt(5),
          packageQty: Decimal.fromInt(12),
          packageName: 'blok',
          unitType: 'pcs',
        ),
        '5 dona',
      );
    });

    test('FailureMapper maps ApiException and DioException cleanly', () {
      expect(
        FailureMapper.toUserMessage(
          const ApiException(code: 'ERR', message: 'Maxsus xato'),
        ),
        'Maxsus xato',
      );
      final req = RequestOptions(path: '/test');
      expect(
        FailureMapper.toUserMessage(
          DioException(
            requestOptions: req,
            type: DioExceptionType.connectionTimeout,
          ),
        ),
        AppStringsUz.timeoutError,
      );
      expect(
        FailureMapper.toUserMessage(
          DioException(
            requestOptions: req,
            type: DioExceptionType.connectionError,
          ),
        ),
        AppStringsUz.networkError,
      );
      expect(
        FailureMapper.toUserMessage(
          DioException(
            requestOptions: req,
            type: DioExceptionType.badResponse,
            response: Response<void>(requestOptions: req, statusCode: 503),
          ),
        ),
        'Serverda vaqtinchalik xatolik yuz berdi.',
      );
    });
  });

  group('L10N-01 & UX-05: App localization and account menu logout', () {
    testWidgets('SmartInventoryApp configures uz localization delegates and account menu', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final tokenStorage = _FakeTokenStorage();
      final now = DateTime.utc(2026, 12, 22);
      await tokenStorage.saveSession(
        TokenResponseModel(
          accessToken: 'access-cashier',
          refreshToken: 'refresh-cashier',
          tokenType: 'bearer',
          expiresIn: 1800,
          user: UserModel(
            id: 'cashier-1',
            username: 'cashier1',
            fullName: 'Ali Sotuvchi',
            role: UserRole.cashier,
            isActive: true,
            createdAt: now,
            updatedAt: now,
          ),
        ),
      );
      final db = AppDatabase(NativeDatabase.memory());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            tokenStorageProvider.overrideWithValue(tokenStorage),
            appDatabaseProvider.overrideWithValue(db),
            authApiProvider.overrideWithValue(_FakeAuthApi()),
            syncApiProvider.overrideWithValue(_FakeSyncApi()),
            connectivityWatcherProvider.overrideWithValue(
              _FakeOfflineConnectivity(),
            ),
          ],
          child: const SmartInventoryApp(),
        ),
      );
      await tester.pumpAndSettle();

      final appWidget = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(appWidget.locale, const Locale('uz'));
      expect(
        appWidget.localizationsDelegates,
        contains(GlobalMaterialLocalizations.delegate),
      );

      // Direct logout IconButton is replaced by the account menu button.
      final menuButton = find.byKey(const ValueKey('shell_account_menu_button'));
      expect(menuButton, findsOneWidget);
      await tester.tap(menuButton);
      await tester.pumpAndSettle();

      expect(find.text(AppStringsUz.lockSession), findsOneWidget);
      expect(find.text(AppStringsUz.logout), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
      await tester.runAsync(() => db.close());
    });

    testWidgets('SyncStatusBanner warns when offlineGraceExpired (AUTH-03)', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              _GraceExpiredAuthController.new,
            ),
            syncEngineProvider.overrideWith(_OnlineIdleSyncEngine.new),
          ],
          child: const MaterialApp(
            home: Scaffold(body: SyncStatusBanner()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Oflayn sessiya muddati eskirgan — internetga ulanib sinxronlang',
        ),
        findsOneWidget,
      );
    });
  });
}
