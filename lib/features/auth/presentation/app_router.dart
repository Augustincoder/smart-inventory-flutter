import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../finance/presentation/cash_and_expenses_screen.dart';
import '../../finance/presentation/debt_ledger_screen.dart';
import '../../inventory/presentation/standalone_stock_receipt_screen.dart';
import '../../inventory/presentation/stocktaking_screen.dart';
import '../../inventory/presentation/supplier_debts_and_expiry_screen.dart';
import '../../pos/presentation/pos_screen.dart';
import '../../products/presentation/product_catalog_screen.dart';
import '../../products/presentation/product_form_screen.dart';
import '../../products/presentation/stock_lookup_screen.dart';
import '../../reports/presentation/owner_dashboard_screen.dart';
import '../../sales/presentation/sale_detail_screen.dart';
import '../../sales/presentation/sales_history_screen.dart';
import '../../sales/presentation/write_off_screen.dart';
import '../../shell/presentation/role_shell_screen.dart';
import '../../shopping_list/presentation/shopping_list_screen.dart';
import '../../sync_center/presentation/sync_center_screen.dart';
import '../domain/user_model.dart';
import 'auth_controller.dart';
import 'login_screen.dart';
import 'users_management_screen.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshListenable = _RouterRefreshNotifier(ref);
  ref.onDispose(refreshListenable.dispose);

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/login',
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final location = state.matchedLocation;

      if (auth.status == AuthStatus.loading) {
        return null;
      }

      if (auth.status == AuthStatus.unauthenticated) {
        return location == '/login' ? null : '/login';
      }

      final user = auth.user;
      if (user == null) {
        return '/login';
      }

      final homeRoute =
          user.role == UserRole.owner ? '/owner/dashboard' : '/pos';

      if (location == '/login' || location == '/') {
        return homeRoute;
      }

      // Strict RBAC guard: cashiers can never access /owner/* routes.
      if (user.role == UserRole.cashier && location.startsWith('/owner')) {
        return '/pos';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) => RoleShellScreen(
          currentLocation: state.matchedLocation,
          child: child,
        ),
        routes: [
          GoRoute(
            path: '/pos',
            builder: (context, state) => const PosScreen(),
          ),
          GoRoute(
            path: '/stock',
            builder: (context, state) => const StockLookupScreen(),
          ),
          GoRoute(
            path: '/inventory/receipt',
            builder:
                (context, state) => StandaloneStockReceiptScreen(
                  initialProductId: state.uri.queryParameters['productId'],
                ),
          ),
          GoRoute(
            path: '/sales',
            builder:
                (context, state) => SalesHistoryScreen(
                  initialPayment: state.uri.queryParameters['payment'],
                  initialPeriod: state.uri.queryParameters['period'],
                  initialDateFrom: state.uri.queryParameters['dateFrom'],
                  initialDateTo: state.uri.queryParameters['dateTo'],
                ),
          ),
          GoRoute(
            path: '/debts',
            builder: (context, state) => const DebtLedgerScreen(),
          ),
          GoRoute(
            path: '/sales/write-off',
            builder: (context, state) => WriteOffScreen(
              initialProductId: state.uri.queryParameters['productId'],
              initialQty: state.uri.queryParameters['qty'],
              initialReason: state.uri.queryParameters['reason'],
              backRoute: switch (state.uri.queryParameters['from']) {
                'dashboard' => '/owner/dashboard',
                'inventory' => '/owner/inventory',
                _ => '/sales',
              },
            ),
          ),
          GoRoute(
            path: '/sales/:saleId',
            builder:
                (context, state) => SaleDetailScreen(
                  saleId: state.pathParameters['saleId']!,
                ),
          ),
          GoRoute(
            path: '/sync',
            builder: (context, state) => const SyncCenterScreen(),
          ),
          GoRoute(
            path: '/owner/dashboard',
            builder: (context, state) => const OwnerDashboardScreen(),
          ),
          GoRoute(
            path: '/owner/shopping-list',
            builder: (context, state) => const ShoppingListScreen(),
          ),
          GoRoute(
            path: '/owner/inventory',
            builder: (context, state) => const ProductCatalogScreen(),
          ),
          GoRoute(
            path: '/owner/inventory/receipt',
            builder:
                (context, state) => StandaloneStockReceiptScreen(
                  initialProductId: state.uri.queryParameters['productId'],
                  backRoute: state.uri.queryParameters['from'] == 'dashboard'
                      ? '/owner/dashboard'
                      : '/owner/inventory',
                ),
          ),
          GoRoute(
            path: '/owner/inventory/stocktaking',
            builder:
                (context, state) => StocktakingScreen(
                  initialProductId: state.uri.queryParameters['productId'],
                  backRoute: state.uri.queryParameters['from'] == 'dashboard'
                      ? '/owner/dashboard'
                      : '/owner/inventory',
                ),
          ),
          GoRoute(
            path: '/owner/inventory/alerts',
            builder: (context, state) => SupplierDebtsAndExpiryScreen(
              initialTab:
                  int.tryParse(state.uri.queryParameters['tab'] ?? '0') ?? 0,
              backRoute:
                  state.uri.queryParameters['from'] == 'inventory'
                      ? '/owner/inventory'
                      : '/owner/dashboard',
            ),
          ),
          GoRoute(
            path: '/owner/finance',
            builder:
                (context, state) => CashAndExpensesScreen(
                  initialTab:
                      int.tryParse(state.uri.queryParameters['tab'] ?? '0') ??
                      0,
                ),
          ),
          GoRoute(
            path: '/owner/products/new',
            builder:
                (context, state) => ProductFormScreen(
                  initialBarcode: state.uri.queryParameters['barcode'],
                ),
          ),
          GoRoute(
            path: '/owner/products/:productId/edit',
            builder:
                (context, state) => ProductFormScreen(
                  productId: state.pathParameters['productId'],
                  backRoute: state.uri.queryParameters['from'] == 'dashboard'
                      ? '/owner/dashboard'
                      : '/owner/inventory',
                ),
          ),
          GoRoute(
            path: '/owner/users',
            builder: (context, state) => const UsersManagementScreen(),
          ),
          GoRoute(
            path: '/owner/settings',
            builder:
                (context, state) =>
                    const SyncCenterScreen(isOwnerSettingsTab: true),
          ),
        ],
      ),
    ],
  );

  ref.onDispose(router.dispose);
  return router;
});

class _RouterRefreshNotifier extends ChangeNotifier {
  _RouterRefreshNotifier(Ref ref) {
    _sub = ref.listen<AuthState>(
      authControllerProvider,
      (_, _) => notifyListeners(),
    );
  }

  late final ProviderSubscription<AuthState> _sub;

  @override
  void dispose() {
    _sub.close();
    super.dispose();
  }
}
