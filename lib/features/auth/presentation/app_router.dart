import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../inventory/presentation/inventory_hub_screen.dart';
import '../../inventory/presentation/standalone_stock_receipt_screen.dart';
import '../../inventory/presentation/stocktaking_screen.dart';
import '../../pos/presentation/pos_screen.dart';
import '../../sales/presentation/sale_detail_screen.dart';
import '../../sales/presentation/sales_history_screen.dart';
import '../../sales/presentation/write_off_screen.dart';
import '../../shell/presentation/role_shell_screen.dart';
import '../../shopping_list/presentation/shopping_list_screen.dart';
import '../../sync_center/presentation/sync_center_screen.dart';
import '../domain/user_model.dart';
import 'auth_controller.dart';
import 'login_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshListenable = _RouterRefreshNotifier(ref);
  ref.onDispose(refreshListenable.dispose);

  return GoRouter(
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
            path: '/sales',
            builder: (context, state) => const SalesHistoryScreen(),
          ),
          GoRoute(
            path: '/sales/write-off',
            builder: (context, state) => const WriteOffScreen(),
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
            builder: (context, state) => const PhasePlaceholderPage(
              title: AppStringsUz.tabDashboard,
              subtitle: '6-bosqichda egasi uchun kunlik foyda va hisobotlar qo\'shiladi.',
            ),
          ),
          GoRoute(
            path: '/owner/shopping-list',
            builder: (context, state) => const ShoppingListScreen(),
          ),
          GoRoute(
            path: '/owner/inventory',
            builder: (context, state) => const InventoryHubScreen(),
          ),
          GoRoute(
            path: '/owner/inventory/receipt',
            builder: (context, state) => const StandaloneStockReceiptScreen(),
          ),
          GoRoute(
            path: '/owner/inventory/stocktaking',
            builder:
                (context, state) => StocktakingScreen(
                  initialProductId: state.uri.queryParameters['productId'],
                ),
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
