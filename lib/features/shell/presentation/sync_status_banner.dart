import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../sync/sync_engine.dart';
import '../../../sync/sync_state.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';

/// Persistent compact banner showing offline/pending/failed/synced status.
class SyncStatusBanner extends ConsumerWidget {
  const SyncStatusBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncState = ref.watch(syncEngineProvider);
    final user = ref.watch(authControllerProvider).user;
    final targetRoute =
        user?.role == UserRole.owner ? '/owner/settings' : '/sync';

    late final Color backgroundColor;
    late final Color foregroundColor;
    late final Widget leading;
    late final String text;

    if (syncState.phase == SyncPhase.syncing) {
      backgroundColor = Colors.teal.shade50;
      foregroundColor = Colors.teal.shade900;
      leading = SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: foregroundColor,
        ),
      );
      text = AppStringsUz.syncingNow;
    } else if (!syncState.isOnline || syncState.phase == SyncPhase.offline) {
      backgroundColor = Colors.amber.shade100;
      foregroundColor = Colors.amber.shade900;
      leading = Icon(Icons.wifi_off_rounded, size: 16, color: foregroundColor);
      text = AppStringsUz.offlinePendingBanner(syncState.totalUnsynced);
    } else if (syncState.failedCount > 0) {
      backgroundColor = Colors.red.shade50;
      foregroundColor = Colors.red.shade900;
      leading = Icon(
        Icons.error_outline_rounded,
        size: 16,
        color: foregroundColor,
      );
      text = AppStringsUz.failedBanner(syncState.failedCount);
    } else if (syncState.pendingCount > 0) {
      backgroundColor = Colors.amber.shade50;
      foregroundColor = Colors.amber.shade900;
      leading = Icon(Icons.sync_problem_rounded, size: 16, color: foregroundColor);
      text = AppStringsUz.pendingBanner(syncState.pendingCount);
    } else {
      backgroundColor = Colors.green.shade50;
      foregroundColor = Colors.green.shade900;
      leading = Icon(
        Icons.cloud_done_outlined,
        size: 16,
        color: foregroundColor,
      );
      text = AppStringsUz.syncedAll;
    }

    return Material(
      color: backgroundColor,
      child: InkWell(
        onTap: () => context.go(targetRoute),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: foregroundColor.withValues(alpha: 0.15),
              ),
            ),
          ),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    color: foregroundColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: foregroundColor,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
