import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';
import 'sync_status_banner.dart';

class _ShellTab {
  const _ShellTab({
    required this.location,
    required this.label,
    required this.icon,
  });

  final String location;
  final String label;
  final IconData icon;
}

/// Role-aware BottomNavigationBar shell (3 tabs for cashier, 5 tabs for owner).
class RoleShellScreen extends ConsumerWidget {
  const RoleShellScreen({
    required this.currentLocation,
    required this.child,
    super.key,
  });

  final String currentLocation;
  final Widget child;

  static const List<_ShellTab> _cashierTabs = [
    _ShellTab(
      location: '/pos',
      label: AppStringsUz.tabPos,
      icon: Icons.point_of_sale_rounded,
    ),
    _ShellTab(
      location: '/sales',
      label: AppStringsUz.tabHistory,
      icon: Icons.receipt_long_rounded,
    ),
    _ShellTab(
      location: '/sync',
      label: AppStringsUz.tabSync,
      icon: Icons.sync_rounded,
    ),
  ];

  static const List<_ShellTab> _ownerTabs = [
    _ShellTab(
      location: '/owner/dashboard',
      label: AppStringsUz.tabDashboard,
      icon: Icons.dashboard_rounded,
    ),
    _ShellTab(
      location: '/owner/shopping-list',
      label: AppStringsUz.tabShoppingList,
      icon: Icons.shopping_basket_rounded,
    ),
    _ShellTab(
      location: '/pos',
      label: AppStringsUz.tabPos,
      icon: Icons.point_of_sale_rounded,
    ),
    _ShellTab(
      location: '/owner/inventory',
      label: AppStringsUz.tabInventory,
      icon: Icons.inventory_2_rounded,
    ),
    _ShellTab(
      location: '/owner/settings',
      label: AppStringsUz.tabSettings,
      icon: Icons.settings_rounded,
    ),
  ];

  Future<void> _handleLogout(BuildContext context, WidgetRef ref, UserModel user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStringsUz.logoutConfirmTitle),
        content: const Text(AppStringsUz.logoutConfirmMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(AppStringsUz.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(AppStringsUz.logout),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    final result = await ref.read(authControllerProvider.notifier).logout();
    if (!context.mounted) return;

    if (result is LogoutBlockedUnsynced) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text(AppStringsUz.logoutBlockedTitle),
          content: Text(AppStringsUz.logoutBlockedMessage(result.unsyncedCount)),
          actions: [
            if (user.role == UserRole.owner)
              TextButton(
                onPressed: () async {
                  Navigator.of(dialogContext).pop();
                  await ref
                      .read(authControllerProvider.notifier)
                      .logout(force: true);
                },
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                child: const Text(AppStringsUz.forceLogout),
              ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text(AppStringsUz.understand),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authControllerProvider).user;
    if (user == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final tabs = user.role == UserRole.owner ? _ownerTabs : _cashierTabs;
    final selectedIndex = tabs.indexWhere(
      (tab) => currentLocation.startsWith(tab.location),
    );
    final activeIndex = selectedIndex < 0 ? 0 : selectedIndex;
    final roleLabel =
        user.role == UserRole.owner
            ? AppStringsUz.roleOwner
            : AppStringsUz.roleCashier;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tabs[activeIndex].label,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              '${user.fullName} • $roleLabel',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: AppStringsUz.logout,
            onPressed: () => _handleLogout(context, ref, user),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          const SyncStatusBanner(),
          Expanded(child: child),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: activeIndex,
        onDestinationSelected: (index) {
          context.go(tabs[index].location);
        },
        destinations: tabs
            .map(
              (tab) => NavigationDestination(
                icon: Icon(tab.icon),
                label: tab.label,
              ),
            )
            .toList(growable: false),
      ),
    );
  }
}

/// Temporary Phase 1 placeholder body for upcoming feature screens.
class PhasePlaceholderPage extends StatelessWidget {
  const PhasePlaceholderPage({
    required this.title,
    required this.subtitle,
    super.key,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.construction_rounded,
              size: 48,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Colors.grey.shade600,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
