import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../sync/sync_engine.dart';
import '../../../sync/sync_state.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';

/// Quiet attention-only banner: completely hidden when online and everything is synced.
class SyncStatusBanner extends ConsumerWidget {
  const SyncStatusBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncState = ref.watch(syncEngineProvider);
    final authState = ref.watch(authControllerProvider);
    final user = authState.user;
    final targetRoute = user?.role == UserRole.owner
        ? '/owner/settings'
        : '/sync';

    final isOffline =
        !syncState.isOnline || syncState.phase == SyncPhase.offline;
    final isUnstable = syncState.isConnectionUnstable && !isOffline;
    final hasFailed = syncState.failedCount > 0;
    final hasPending = syncState.pendingCount > 0;
    final graceExpired =
        authState.trustState == SessionTrustState.offlineGraceExpired;

    if (!isOffline && !isUnstable && !hasFailed && !hasPending && !graceExpired) {
      return const SizedBox.shrink();
    }

    late final Color backgroundColor;
    late final Color borderColor;
    late final Color foregroundColor;
    late final Widget leading;
    late final String text;

    if (hasFailed) {
      backgroundColor = AppColors.crimsonBg;
      borderColor = AppColors.crimsonBorder;
      foregroundColor = AppColors.crimsonInk;
      leading = Icon(
        Icons.error_outline_rounded,
        size: 15,
        color: foregroundColor,
      );
      text = AppStringsUz.failedBanner(syncState.failedCount);
    } else if (graceExpired && !isOffline) {
      backgroundColor = AppColors.amberBg;
      borderColor = AppColors.amberBorder;
      foregroundColor = AppColors.amberInk;
      leading = Icon(
        Icons.timer_off_outlined,
        size: 15,
        color: foregroundColor,
      );
      text = 'Oflayn sessiya muddati eskirgan — internetga ulanib sinxronlang';
    } else if (isOffline) {
      backgroundColor = AppColors.amberBg;
      borderColor = AppColors.amberBorder;
      foregroundColor = AppColors.amberInk;
      leading = Icon(Icons.wifi_off_rounded, size: 15, color: foregroundColor);
      text = AppStringsUz.offlinePendingBanner(syncState.totalUnsynced);
    } else if (isUnstable) {
      backgroundColor = AppColors.amberBg;
      borderColor = AppColors.amberBorder;
      foregroundColor = AppColors.amberInk;
      leading = const Icon(
        Icons.wifi_tethering_error_rounded,
        size: 15,
        color: AppColors.amberInk,
      );
      text = AppStringsUz.unstablePendingBanner(syncState.pendingCount);
    } else {
      backgroundColor = AppColors.amberBg;
      borderColor = AppColors.amberBorder;
      foregroundColor = AppColors.amberInk;
      leading = syncState.phase == SyncPhase.syncing
          ? SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: foregroundColor,
              ),
            )
          : Icon(Icons.schedule_rounded, size: 15, color: foregroundColor);
      text = AppStringsUz.pendingBanner(syncState.pendingCount);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Material(
        color: backgroundColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(color: borderColor, width: 0.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.go(targetRoute),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 8,
            ),
            child: Row(
              children: [
                leading,
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    text,
                    style: AppTypography.tabular(
                      TextStyle(
                        color: foregroundColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: foregroundColor.withValues(alpha: 0.7),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
