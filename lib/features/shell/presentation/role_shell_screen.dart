import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../sync/sync_engine.dart';
import '../../../sync/sync_state.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../pos/presentation/pos_controller.dart';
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
      location: '/stock',
      label: AppStringsUz.tabInventory,
      icon: Icons.inventory_2_rounded,
    ),
    _ShellTab(
      location: '/sales',
      label: AppStringsUz.tabHistory,
      icon: Icons.receipt_long_rounded,
    ),
    _ShellTab(
      location: '/debts',
      label: AppStringsUz.tabDebts,
      icon: Icons.menu_book_rounded,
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

  Future<void> _handleLogout(
    BuildContext context,
    WidgetRef ref,
    UserModel user,
  ) async {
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
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.brandSlate,
            ),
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
          content: Text(
            AppStringsUz.logoutBlockedMessage(result.unsyncedCount),
          ),
          actions: [
            if (user.role == UserRole.owner)
              TextButton(
                onPressed: () async {
                  Navigator.of(dialogContext).pop();
                  await ref
                      .read(authControllerProvider.notifier)
                      .logout(force: true);
                },
                style: TextButton.styleFrom(foregroundColor: AppColors.crimson),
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

  int _resolveActiveTabIndex(String location, bool isOwner) {
    if (isOwner) {
      if (location.startsWith('/owner/products') ||
          location.startsWith('/owner/inventory') ||
          location.startsWith('/inventory')) {
        return 3;
      }
      if (location.startsWith('/owner/users') ||
          location.startsWith('/owner/settings')) {
        return 4;
      }
      if (location.startsWith('/pos') || location.startsWith('/sales')) {
        return 2;
      }
      if (location.startsWith('/owner/shopping-list')) {
        return 1;
      }
      return 0;
    }

    if (location.startsWith('/stock') || location.startsWith('/inventory')) {
      return 1;
    }
    if (location.startsWith('/sales')) return 2;
    if (location.startsWith('/debts')) return 3;
    return 0;
  }

  String _resolveAppBarTitle(
    String location,
    List<_ShellTab> tabs,
    int activeIndex,
  ) {
    if (location.startsWith('/sales')) {
      return AppStringsUz.tabHistory;
    }
    return tabs[activeIndex].label;
  }

  Widget _buildTabIcon(
    _ShellTab tab,
    int cartCount,
    int unsyncedCount,
    bool hasFailed,
  ) {
    if (tab.location == '/pos' && cartCount > 0) {
      return Badge.count(
        count: cartCount,
        backgroundColor: AppColors.emerald,
        child: Icon(tab.icon),
      );
    }
    if ((tab.location == '/sync' || tab.location == '/owner/settings') &&
        unsyncedCount > 0) {
      return Badge.count(
        count: unsyncedCount,
        backgroundColor: hasFailed ? AppColors.crimson : AppColors.amber,
        child: Icon(tab.icon),
      );
    }
    return Icon(tab.icon);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authControllerProvider).user;
    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final isOwner = user.role == UserRole.owner;
    final tabs = isOwner ? _ownerTabs : _cashierTabs;
    final activeIndex = _resolveActiveTabIndex(currentLocation, isOwner);
    final roleLabel = isOwner
        ? AppStringsUz.roleOwner
        : AppStringsUz.roleCashier;
    final cartCount = ref.watch(
      posControllerProvider.select((s) => s.totalLineCount),
    );
    final unsyncedCount = ref.watch(
      syncEngineProvider.select((s) => s.totalUnsynced),
    );
    final hasFailed = ref.watch(
      syncEngineProvider.select((s) => s.failedCount > 0),
    );

    return Scaffold(
      appBar: AppBar(
        titleSpacing: AppSpacing.lg,
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _resolveAppBarTitle(currentLocation, tabs, activeIndex),
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 18,
                color: AppColors.inkPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Text(
                  user.fullName,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.inkSecondary,
                  ),
                ),
                const SizedBox(width: 6),
                StatusPill(
                  label: roleLabel,
                  tone: isOwner ? StatusTone.success : StatusTone.neutral,
                ),
              ],
            ),
          ],
        ),
        actions: [
          _CompactSyncAction(isOwner: isOwner),
          IconButton(
            tooltip: AppStringsUz.logout,
            onPressed: () => _handleLogout(context, ref, user),
            icon: const Icon(
              Icons.logout_rounded,
              color: AppColors.inkSecondary,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          const SyncStatusBanner(),
          Expanded(child: child),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: NavigationBar(
          selectedIndex: activeIndex,
          onDestinationSelected: (index) {
            context.go(tabs[index].location);
          },
          destinations: tabs
              .map(
                (tab) => NavigationDestination(
                  icon: _buildTabIcon(tab, cartCount, unsyncedCount, hasFailed),
                  label: tab.label,
                ),
              )
              .toList(growable: false),
        ),
      ),
    );
  }
}

/// Compact AppBar sync status icon with badge when attention is needed.
class _CompactSyncAction extends ConsumerWidget {
  const _CompactSyncAction({required this.isOwner});

  final bool isOwner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncState = ref.watch(syncEngineProvider);
    final targetRoute = isOwner ? '/owner/settings' : '/sync';
    final isOffline =
        !syncState.isOnline || syncState.phase == SyncPhase.offline;
    final isUnstable = syncState.isConnectionUnstable && !isOffline;
    final hasFailed = syncState.failedCount > 0;
    final unsynced = syncState.totalUnsynced;

    if (syncState.phase == SyncPhase.syncing) {
      return IconButton(
        tooltip: AppStringsUz.syncingNow,
        onPressed: () => context.go(targetRoute),
        icon: const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    final IconData iconData;
    final Color iconColor;
    final String tooltip;

    if (hasFailed) {
      iconData = Icons.sync_problem_rounded;
      iconColor = AppColors.crimson;
      tooltip = AppStringsUz.failedBanner(syncState.failedCount);
    } else if (isOffline) {
      iconData = Icons.cloud_off_rounded;
      iconColor = AppColors.amber;
      tooltip = AppStringsUz.offlinePendingBanner(unsynced);
    } else if (isUnstable) {
      iconData = Icons.wifi_tethering_error_rounded;
      iconColor = AppColors.amber;
      tooltip = AppStringsUz.unstablePendingBanner(unsynced);
    } else if (unsynced > 0) {
      iconData = Icons.cloud_upload_outlined;
      iconColor = AppColors.amber;
      tooltip = AppStringsUz.pendingBanner(unsynced);
    } else {
      iconData = Icons.cloud_done_outlined;
      iconColor = AppColors.emerald;
      tooltip = AppStringsUz.syncedAll;
    }

    Widget icon = Icon(iconData, size: 20, color: iconColor);
    if (unsynced > 0) {
      icon = Badge.count(
        count: unsynced,
        backgroundColor: hasFailed ? AppColors.crimson : AppColors.amber,
        child: icon,
      );
    }

    return IconButton(
      tooltip: tooltip,
      onPressed: () => context.go(targetRoute),
      icon: icon,
    );
  }
}

/// Temporary placeholder body if needed by future extensions.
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
    return AppEmptyState(
      icon: Icons.construction_rounded,
      title: title,
      subtitle: subtitle,
    );
  }
}
