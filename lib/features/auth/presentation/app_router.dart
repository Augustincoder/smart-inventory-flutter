import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../shell/presentation/role_shell_screen.dart';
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
            builder: (context, state) => const PhasePlaceholderPage(
              title: AppStringsUz.tabPos,
              subtitle: '3-bosqichda kamera skaneri va tezkor kassa qo\'shiladi.',
            ),
          ),
          GoRoute(
            path: '/sales',
            builder: (context, state) => const PhasePlaceholderPage(
              title: AppStringsUz.tabHistory,
              subtitle: '4-bosqichda sotuvlar tarixi, vozvrat va spisaniya qo\'shiladi.',
            ),
          ),
          GoRoute(
            path: '/sync',
            builder: (context, state) => const PhasePlaceholderPage(
              title: AppStringsUz.tabSync,
              subtitle: '2-bosqichda Sync Center va offline navbat boshqaruvi qo\'shiladi.',
            ),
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
            builder: (context, state) => const PhasePlaceholderPage(
              title: AppStringsUz.tabShoppingList,
              subtitle: '5-bosqichda Bozorlik ro\'yxati va tezkor kirim qo\'shiladi.',
            ),
          ),
          GoRoute(
            path: '/owner/inventory',
            builder: (context, state) => const PhasePlaceholderPage(
              title: AppStringsUz.tabInventory,
              subtitle: '5-6-bosqichlarda ombor, reviziya va mahsulotlar katalogi qo\'shiladi.',
            ),
          ),
          GoRoute(
            path: '/owner/settings',
            builder: (context, state) => const PhasePlaceholderPage(
              title: AppStringsUz.tabSettings,
              subtitle: '2-6-bosqichlarda Sync Center va xodimlar boshqaruvi qo\'shiladi.',
            ),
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
