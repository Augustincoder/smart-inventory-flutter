import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../sync/sync_engine.dart';
import '../../../sync/sync_state.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';

/// Quiet, progressive-urgency status strip at the top of the app shell.
class SyncStatusBanner extends ConsumerWidget {
  const SyncStatusBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncState = ref.watch(syncEngineProvider);
    final user = ref.watch(authControllerProvider).user;
    final targetRoute =
        user?.role == UserRole.owner ? '/owner/settings' : '/sync';

    late final Color backgroundColor;
    late final Color borderColor;
    late final Color foregroundColor;
    late final Widget leading;
    late final String text;
    var isQuietSynced = false;

    if (syncState.phase == SyncPhase.syncing) {
      backgroundColor = AppColors.surfaceSubtle;
      borderColor = AppColors.border;
      foregroundColor = AppColors.brandSlate;
      leading = SizedBox(
        width: 13,
        height: 13,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: foregroundColor,
        ),
      );
      text = AppStringsUz.syncingNow;
    } else if (!syncState.isOnline || syncState.phase == SyncPhase.offline) {
      backgroundColor = AppColors.amberBg;
      borderColor = AppColors.amberBorder;
      foregroundColor = AppColors.amberInk;
      leading = Icon(Icons.wifi_off_rounded, size: 15, color: foregroundColor);
      text = AppStringsUz.offlinePendingBanner(syncState.totalUnsynced);
    } else if (syncState.failedCount > 0) {
      backgroundColor = AppColors.crimsonBg;
      borderColor = AppColors.crimsonBorder;
      foregroundColor = AppColors.crimsonInk;
      leading = Icon(
        Icons.error_outline_rounded,
        size: 15,
        color: foregroundColor,
      );
      text = AppStringsUz.failedBanner(syncState.failedCount);
    } else if (syncState.pendingCount > 0) {
      backgroundColor = AppColors.amberBg;
      borderColor = AppColors.amberBorder;
      foregroundColor = AppColors.amberInk;
      leading = Icon(
        Icons.schedule_rounded,
        size: 15,
        color: foregroundColor,
      );
      text = AppStringsUz.pendingBanner(syncState.pendingCount);
    } else {
      isQuietSynced = true;
      backgroundColor = AppColors.surfaceSubtle;
      borderColor = AppColors.border;
      foregroundColor = AppColors.inkSecondary;
      leading = Container(
        width: 7,
        height: 7,
        decoration: const BoxDecoration(
          color: AppColors.emerald,
          shape: BoxShape.circle,
        ),
      );
      text = AppStringsUz.syncedAll;
    }

    return Material(
      color: backgroundColor,
      child: InkWell(
        onTap: () => context.go(targetRoute),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: isQuietSynced ? 6 : 8,
          ),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: borderColor)),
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
                      fontWeight:
                          isQuietSynced ? FontWeight.w500 : FontWeight.w600,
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
    );
  }
}
