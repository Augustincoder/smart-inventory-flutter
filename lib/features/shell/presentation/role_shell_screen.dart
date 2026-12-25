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
import '../../update/presentation/update_controller.dart';
import '../../update/presentation/update_dialog.dart';
import 'sync_status_banner.dart';

class _ShellTab {
  const _ShellTab({
    required this.location,
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String location;
  final String label;
  final IconData icon;
  final IconData activeIcon;
}

enum _AccountMenuAction { settings, lockSession, logout }

/// Role-aware BottomNavigationBar shell (4 tabs for cashier, 5 tabs for owner).
class RoleShellScreen extends ConsumerWidget {
  const RoleShellScreen({
    required this.currentLocation,
    required this.child,
    super.key,
  });

  final String currentLocation;
  final Widget child;

  /// Returns `true` when the child route renders its own [AppSubPageHeader],
  /// so the outer shell hides its AppBar to avoid stacked double headers (`UX-04`).
  static bool hasOwnSubPageHeader(String location) {
    return location.startsWith('/owner/products/') ||
        location == '/owner/inventory/receipt' ||
        location == '/owner/inventory/stocktaking' ||
        location == '/owner/inventory/alerts' ||
        location == '/owner/finance' ||
        location == '/owner/users' ||
        location == '/inventory/receipt' ||
        location == '/debts' ||
        location.startsWith('/sales/');
  }

  /// Returns `true` for focused transactional/sub-page flows where the bottom
  /// navigation bar should be hidden to maximize space and protect drafts.
  static bool shouldHideBottomNav(String location) {
    return location.startsWith('/owner/products/') ||
        location == '/owner/inventory/receipt' ||
        location == '/owner/inventory/stocktaking' ||
        location == '/owner/users' ||
        location == '/inventory/receipt' ||
        location == '/sales/write-off' ||
        (location.startsWith('/sales/') && location != '/sales');
  }

  /// Only show user/role subheader on Home and Settings tabs to avoid
  /// repeating vertical chrome on POS, Shopping List, and Warehouse.
  static bool _shouldShowUserSubtitle(String location) {
    return location == '/owner/dashboard' ||
        location == '/owner/settings' ||
        location == '/sync';
  }

  static const List<_ShellTab> _cashierTabs = [
    _ShellTab(
      location: '/pos',
      label: AppStringsUz.tabPos,
      icon: Icons.point_of_sale_outlined,
      activeIcon: Icons.point_of_sale_rounded,
    ),
    _ShellTab(
      location: '/stock',
      label: AppStringsUz.tabInventory,
      icon: Icons.inventory_2_outlined,
      activeIcon: Icons.inventory_2_rounded,
    ),
    _ShellTab(
      location: '/sales',
      label: AppStringsUz.tabHistory,
      icon: Icons.receipt_long_outlined,
      activeIcon: Icons.receipt_long_rounded,
    ),
    _ShellTab(
      location: '/debts',
      label: AppStringsUz.tabDebts,
      icon: Icons.menu_book_outlined,
      activeIcon: Icons.menu_book_rounded,
    ),
  ];

  static const List<_ShellTab> _ownerTabs = [
    _ShellTab(
      location: '/owner/dashboard',
      label: AppStringsUz.tabDashboard,
      icon: Icons.grid_view_outlined,
      activeIcon: Icons.grid_view_rounded,
    ),
    _ShellTab(
      location: '/owner/shopping-list',
      label: AppStringsUz.tabShoppingList,
      icon: Icons.shopping_basket_outlined,
      activeIcon: Icons.shopping_basket_rounded,
    ),
    _ShellTab(
      location: '/pos',
      label: AppStringsUz.tabPos,
      icon: Icons.point_of_sale_outlined,
      activeIcon: Icons.point_of_sale_rounded,
    ),
    _ShellTab(
      location: '/owner/inventory',
      label: AppStringsUz.tabInventory,
      icon: Icons.inventory_2_outlined,
      activeIcon: Icons.inventory_2_rounded,
    ),
    _ShellTab(
      location: '/owner/settings',
      label: AppStringsUz.tabSettings,
      icon: Icons.settings_outlined,
      activeIcon: Icons.settings_rounded,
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
            '${AppStringsUz.logoutBlockedMessage(result.unsyncedCount)}\n\n'
            'Ma\'lumotlarni yo\'qotmasdan chiqish uchun "Sessiyani qulflash"dan foydalaning.',
          ),
          actions: [
            if (user.role == UserRole.owner)
              TextButton(
                onPressed: () async {
                  Navigator.of(dialogContext).pop();
                  if (!context.mounted) return;
                  final confirmedForce = await showDialog<bool>(
                    context: context,
                    builder: (confirmCtx) => AlertDialog(
                      title: const Text('Majburiy chiqishni tasdiqlang'),
                      content: Text(
                        '${result.unsyncedCount} ta sinxronlanmagan amal BUTUNLAY O\'CHIRILADI va tiklab bo\'lmaydi. Davom etasizmi?',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(confirmCtx).pop(false),
                          child: const Text(AppStringsUz.cancel),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.crimson,
                          ),
                          onPressed: () => Navigator.of(confirmCtx).pop(true),
                          child: const Text(AppStringsUz.forceLogout),
                        ),
                      ],
                    ),
                  );
                  if (confirmedForce == true) {
                    await ref
                        .read(authControllerProvider.notifier)
                        .logout(force: true);
                  }
                },
                style: TextButton.styleFrom(foregroundColor: AppColors.crimson),
                child: const Text(AppStringsUz.forceLogout),
              ),
            OutlinedButton(
              onPressed: () async {
                Navigator.of(dialogContext).pop();
                await ref.read(authControllerProvider.notifier).lockSession();
              },
              child: const Text('Sessiyani qulflash'),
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
    bool selected,
    int cartCount,
    int unsyncedCount,
    bool hasFailed,
  ) {
    final iconData = selected ? tab.activeIcon : tab.icon;
    final color = selected ? AppColors.inkPrimary : AppColors.inkMuted;
    final baseIcon = Icon(iconData, size: 22, color: color);

    if (tab.location == '/pos' && cartCount > 0) {
      return Badge.count(
        count: cartCount,
        backgroundColor: AppColors.emerald,
        child: baseIcon,
      );
    }
    if ((tab.location == '/sync' || tab.location == '/owner/settings') &&
        unsyncedCount > 0) {
      return Badge.count(
        count: unsyncedCount,
        backgroundColor: hasFailed ? AppColors.crimson : AppColors.amber,
        child: baseIcon,
      );
    }
    return baseIcon;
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

    final hideOuterAppBar = hasOwnSubPageHeader(currentLocation);
    final hideBottomNav = shouldHideBottomNav(currentLocation);
    final showUserSubtitle = _shouldShowUserSubtitle(currentLocation);

    return Scaffold(
      appBar: hideOuterAppBar
          ? null
          : AppBar(
              backgroundColor: AppColors.canvas,
              toolbarHeight: showUserSubtitle ? 64 : 56,
              leading: isOwner && currentLocation == '/sales'
                  ? IconButton(
                      tooltip: 'Orqaga',
                      onPressed: () => context.go('/pos'),
                      icon: const Icon(Icons.arrow_back_rounded),
                    )
                  : null,
              titleSpacing: isOwner && currentLocation == '/sales'
                  ? 0
                  : AppSpacing.lg,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _resolveAppBarTitle(currentLocation, tabs, activeIndex),
                    style: const TextStyle(
                      fontFamily: AppTypography.headingFamily,
                      fontWeight: FontWeight.w700,
                      fontSize: 22,
                      letterSpacing: -0.5,
                      color: AppColors.inkPrimary,
                    ),
                  ),
                  if (showUserSubtitle) ...[
                    const SizedBox(height: 1),
                    Text(
                      '${user.fullName} · $roleLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.inkMuted,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                _CompactSyncAction(isOwner: isOwner),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: PopupMenuButton<_AccountMenuAction>(
                    key: const ValueKey('shell_account_menu_button'),
                    tooltip: AppStringsUz.accountMenuTooltip,
                    position: PopupMenuPosition.under,
                    icon: Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                        color: AppColors.surface,
                        shape: BoxShape.circle,
                        boxShadow: AppShadows.subtlePill,
                      ),
                      child: const Icon(
                        Icons.person_outline_rounded,
                        size: 20,
                        color: AppColors.inkPrimary,
                      ),
                    ),
                  onSelected: (action) {
                    switch (action) {
                      case _AccountMenuAction.settings:
                        context.go('/owner/settings');
                      case _AccountMenuAction.lockSession:
                        ref.read(authControllerProvider.notifier).lockSession();
                      case _AccountMenuAction.logout:
                        _handleLogout(context, ref, user);
                    }
                  },
                  itemBuilder: (menuContext) => [
                    PopupMenuItem<_AccountMenuAction>(
                      enabled: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            user.fullName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppColors.inkPrimary,
                            ),
                          ),
                          Text(
                            roleLabel,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(),
                    if (isOwner)
                      const PopupMenuItem<_AccountMenuAction>(
                        value: _AccountMenuAction.settings,
                        child: Row(
                          children: [
                            Icon(Icons.settings_outlined, size: 18),
                            SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                'Sozlamalar',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const PopupMenuItem<_AccountMenuAction>(
                      value: _AccountMenuAction.lockSession,
                      child: Row(
                        children: [
                          Icon(Icons.lock_outline_rounded, size: 18),
                          SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              AppStringsUz.lockSession,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuItem<_AccountMenuAction>(
                      value: _AccountMenuAction.logout,
                      child: Row(
                        children: [
                          Icon(
                            Icons.logout_rounded,
                            size: 18,
                            color: AppColors.crimson,
                          ),
                          SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              AppStringsUz.logout,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: AppColors.crimson),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  ),
                ),
              ],
            ),
      body: SafeArea(
        top: hideOuterAppBar,
        bottom: false,
        child: Column(
          children: [
            const SyncStatusBanner(),
            const _NonBlockingUpdateBanner(),
            Expanded(child: child),
          ],
        ),
      ),
      bottomNavigationBar: hideBottomNav
          ? null
          : _CleanBottomNavBar(
              tabs: tabs,
              activeIndex: activeIndex,
              onSelect: (index) => context.go(tabs[index].location),
              iconBuilder: (tab, selected) => _buildTabIcon(
                tab,
                selected,
                cartCount,
                unsyncedCount,
                hasFailed,
              ),
            ),
    );
  }
}

/// Custom minimal bottom navigation bar replacing the chunky Material 3 oval pill.
class _CleanBottomNavBar extends StatelessWidget {
  const _CleanBottomNavBar({
    required this.tabs,
    required this.activeIndex,
    required this.onSelect,
    required this.iconBuilder,
  });

  final List<_ShellTab> tabs;
  final int activeIndex;
  final ValueChanged<int> onSelect;
  final Widget Function(_ShellTab tab, bool selected) iconBuilder;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          top: BorderSide(color: AppColors.border, width: 0.5),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(
            children: List.generate(tabs.length, (index) {
              final tab = tabs[index];
              final selected = index == activeIndex;
              return Expanded(
                child: Semantics(
                  key: ValueKey('shell_nav_tab_${tab.location}'),
                  button: true,
                  selected: selected,
                  label: tab.label,
                  child: InkWell(
                    onTap: () => onSelect(index),
                    splashColor: AppColors.surfaceSubtle,
                    highlightColor: Colors.transparent,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AnimatedContainer(
                          duration: reduceMotion
                              ? Duration.zero
                              : AppMotion.fast,
                          curve: AppMotion.easeOut,
                          width: selected ? 20 : 0,
                          height: 2.5,
                          margin: const EdgeInsets.only(bottom: 5),
                          decoration: BoxDecoration(
                            color: selected
                                ? AppColors.inkPrimary
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                          ),
                        ),
                        iconBuilder(tab, selected),
                        const SizedBox(height: 3),
                        Text(
                          tab.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTypography.headingFamily,
                            fontSize: 12,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: selected
                                ? AppColors.inkPrimary
                                : AppColors.inkMuted,
                            letterSpacing: -0.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

/// Compact non-blocking banner shown when a new update is ready or available
/// without interrupting active checkout or scanning (`UPD-01`).
class _NonBlockingUpdateBanner extends ConsumerWidget {
  const _NonBlockingUpdateBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final updateState = ref.watch(updateControllerProvider);
    final shouldShow =
        updateState.isDownloadedReady ||
        (updateState.hasUpdate && !updateState.dismissedForSession);
    if (!shouldShow) return const SizedBox.shrink();

    final update = updateState.availableUpdate;
    final label = updateState.isDownloadedReady
        ? "Yangilanish yuklab olindi — o'rnatishga tayyor"
        : 'Yangi v${update?.latestVersionName ?? ''} versiyasi tayyor';
    final isForced = update?.forceUpdate == true;

    return Container(
      width: double.infinity,
      color: AppColors.emeraldBg,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          const Icon(
            Icons.system_update_rounded,
            size: 16,
            color: AppColors.emeraldInk,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.emeraldInk,
              ),
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(48, 48),
              foregroundColor: AppColors.emeraldInk,
            ),
            onPressed: () => showAppUpdateDialog(context),
            child: Text(
              updateState.isDownloadedReady ? "O'rnatish" : 'Yangilash',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          if (!isForced)
            IconButton(
              tooltip: 'Yopish',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              padding: EdgeInsets.zero,
              icon: const Icon(
                Icons.close_rounded,
                size: 18,
                color: AppColors.emeraldInk,
              ),
              onPressed: () => ref
                  .read(updateControllerProvider.notifier)
                  .dismissForSession(),
            ),
        ],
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

    Widget icon = Container(
      width: 36,
      height: 36,
      decoration: const BoxDecoration(
        color: AppColors.surface,
        shape: BoxShape.circle,
        boxShadow: AppShadows.subtlePill,
      ),
      child: Icon(iconData, size: 19, color: iconColor),
    );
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
