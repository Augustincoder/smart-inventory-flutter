import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/security/diagnostic_redactor.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/utils/business_date_formatter.dart';
import '../../../core/widgets/app_ui_components.dart';
import '../../../data/local/app_database.dart';
import '../../../sync/sync_engine.dart';
import '../../../sync/sync_state.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../auth/presentation/server_url_dialog.dart';
import '../../auth/presentation/widgets/edit_user_credentials_sheet.dart';
import '../../update/presentation/update_controller.dart';
import '../../update/presentation/update_dialog.dart';

final _outboxEventsProvider = StreamProvider<List<SyncOutboxData>>((ref) {
  return ref.watch(appDatabaseProvider).syncDao.watchOutboxEvents();
});

class SyncCenterScreen extends ConsumerWidget {
  const SyncCenterScreen({this.isOwnerSettingsTab = false, super.key});

  final bool isOwnerSettingsTab;

  String _eventTypeLabel(String eventType) {
    return switch (eventType) {
      'sale' => 'Sotuv',
      'return' => 'Qaytarish',
      'write_off' => 'Hisobdan chiqarish',
      'receipt' => 'Kirim',
      _ => eventType,
    };
  }

  String _formatLocalTime(DateTime utc) {
    return BusinessDateFormatter.formatUzDateTime(utc);
  }

  String _buildHumanEventSummary(SyncOutboxData event) {
    try {
      final decoded = jsonDecode(event.payloadJson);
      if (decoded is! Map<String, dynamic>) {
        return '${_eventTypeLabel(event.eventType)} • ma\'lumot tayyor';
      }
      if (event.eventType == 'sale') {
        final items = decoded['items'];
        final count = items is List ? items.length : 0;
        final payment = switch (decoded['payment_type']) {
          'cash' => 'Naqd',
          'card' => 'Karta',
          'debt' => 'Nasiya',
          'mixed' => 'Aralash',
          _ => null,
        };
        return [
          'Sotuv',
          '$count ta satr',
          if (payment != null) 'To\'lov: $payment',
        ].join(' • ');
      }
      if (event.eventType == 'return') {
        final items = decoded['items'];
        final count = items is List ? items.length : 0;
        return 'Qaytarish • $count ta satr';
      }
      if (event.eventType == 'receipt') {
        final items = decoded['items'];
        final count = items is List ? items.length : 0;
        return 'Kirim • $count ta satr';
      }
      if (event.eventType == 'write_off') {
        final qty = decoded['quantity'];
        return 'Hisobdan chiqarish${qty != null ? ' • $qty' : ''}';
      }
    } catch (_) {}
    return _eventTypeLabel(event.eventType);
  }

  Future<void> _showEventDetails(
    BuildContext context,
    WidgetRef ref,
    SyncOutboxData event,
    bool isOwner,
  ) async {
    final summary = _buildHumanEventSummary(event);
    final redactedPayload = isOwner
        ? DiagnosticRedactor.redactJsonString(event.payloadJson)
        : null;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        var showDiagnostics = false;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: Text(_eventTypeLabel(event.eventType)),
            content: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    summary,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Vaqt: ${_formatLocalTime(event.occurredAt)}',
                    style: AppTypography.tabular(const TextStyle()),
                  ),
                  Text(
                    'Urinishlar: ${event.retryCount}',
                    style: AppTypography.tabular(const TextStyle()),
                  ),
                  if (event.lastErrorCode != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Xato kodi: ${event.lastErrorCode}',
                      style: const TextStyle(
                        color: AppColors.crimson,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (event.lastErrorMessage != null)
                    Text(
                      event.lastErrorMessage!,
                      style: const TextStyle(color: AppColors.crimsonInk),
                    ),
                  if (isOwner && redactedPayload != null) ...[
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: () => setDialogState(
                        () => showDiagnostics = !showDiagnostics,
                      ),
                      icon: Icon(
                        showDiagnostics
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 18,
                      ),
                      label: const Text('Texnik diagnostika (JSON)'),
                    ),
                    if (showDiagnostics)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: SelectableText(
                          redactedPayload,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
            actions: [
              if (isOwner && event.status == 'failed')
                TextButton(
                  onPressed: () async {
                    Navigator.of(dialogContext).pop();
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (confirmCtx) => AlertDialog(
                        title: const Text(AppStringsUz.deleteEventConfirmTitle),
                        content: const Text(
                          AppStringsUz.deleteEventConfirmMessage,
                        ),
                        actions: [
                          TextButton(
                            onPressed: () =>
                                Navigator.of(confirmCtx).pop(false),
                            child: const Text(AppStringsUz.cancel),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.of(confirmCtx).pop(true),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.crimson,
                            ),
                            child: const Text(AppStringsUz.deleteEvent),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == true && context.mounted) {
                      await ref
                          .read(syncEngineProvider.notifier)
                          .deleteFailedEvent(event.eventId);
                    }
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.crimson,
                  ),
                  child: const Text(AppStringsUz.deleteEvent),
                ),
              if (event.status == 'failed')
                FilledButton(
                  onPressed: () async {
                    Navigator.of(dialogContext).pop();
                    await ref
                        .read(syncEngineProvider.notifier)
                        .retryFailedEvent(event.eventId);
                  },
                  child: const Text(AppStringsUz.retryEvent),
                )
              else
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text(AppStringsUz.understand),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncState = ref.watch(syncEngineProvider);
    final outboxAsync = ref.watch(_outboxEventsProvider);
    final user = ref.watch(authControllerProvider).user;
    final isOwner = user?.role == UserRole.owner;
    final updateState = ref.watch(updateControllerProvider);
    final isUnstable = syncState.isConnectionUnstable && syncState.isOnline;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        AppSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  StatusPill(
                    label: isUnstable
                        ? AppStringsUz.unstableNetworkLabel
                        : (syncState.isOnline
                              ? AppStringsUz.onlineLabel
                              : AppStringsUz.offlineLabel),
                    tone: isUnstable || !syncState.isOnline
                        ? StatusTone.warning
                        : StatusTone.success,
                    icon: isUnstable
                        ? Icons.wifi_tethering_error_rounded
                        : (syncState.isOnline
                              ? Icons.wifi_rounded
                              : Icons.wifi_off_rounded),
                  ),
                  Text(
                    '${AppStringsUz.lastSyncLabel}: '
                    '${syncState.lastSyncSuccessAt == null ? AppStringsUz.neverSynced : _formatLocalTime(syncState.lastSyncSuccessAt!)}',
                    style: AppTypography.tabular(
                      const TextStyle(
                        fontSize: 12,
                        color: AppColors.inkMuted,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSubtle,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            AppStringsUz.pendingCountLabel,
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.inkMuted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${syncState.pendingCount} ta',
                            style: AppTypography.tabular(
                              const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                color: AppColors.inkPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: syncState.failedCount > 0
                            ? AppColors.crimsonBg
                            : AppColors.surfaceSubtle,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(
                          color: syncState.failedCount > 0
                              ? AppColors.crimsonBorder
                              : AppColors.border,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppStringsUz.failedCountLabel,
                            style: TextStyle(
                              fontSize: 12,
                              color: syncState.failedCount > 0
                                  ? AppColors.crimsonInk
                                  : AppColors.inkMuted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${syncState.failedCount} ta',
                            style: AppTypography.tabular(
                              TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                color: syncState.failedCount > 0
                                    ? AppColors.crimsonInk
                                    : AppColors.inkPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (syncState.lastErrorMessage != null) ...[
                const SizedBox(height: AppSpacing.md),
                AppAlertBanner(
                  message: isUnstable
                      ? AppStringsUz.unstableBanner
                      : syncState.lastErrorMessage!,
                  tone: isUnstable ? AppAlertTone.warning : AppAlertTone.danger,
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: TactilePress(
                      enabled: syncState.phase != SyncPhase.syncing,
                      child: FilledButton.icon(
                        onPressed: syncState.phase == SyncPhase.syncing
                            ? null
                            : () {
                                final notifier = ref.read(
                                  syncEngineProvider.notifier,
                                );
                                if (syncState.failedCount > 0) {
                                  unawaited(notifier.retryAllFailedEvents());
                                } else {
                                  unawaited(notifier.syncNow());
                                }
                              },
                        icon: const Icon(Icons.sync_rounded),
                        label: Text(
                          syncState.phase == SyncPhase.syncing
                              ? AppStringsUz.syncingNow
                              : (syncState.failedCount > 0
                                    ? '${AppStringsUz.syncNowButton} (${syncState.failedCount})'
                                    : 'Sinxronlash'),
                        ),
                      ),
                    ),
                  ),
                  if (isOwner || !kReleaseMode) ...[
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      tooltip: AppStringsUz.serverSettings,
                      onPressed: () {
                        showDialog<void>(
                          context: context,
                          builder: (_) => const ServerUrlDialog(),
                        );
                      },
                      icon: const Icon(Icons.dns_outlined),
                    ),
                  ],
                ],
              ),
              if (syncState.pendingCount == 0 && syncState.failedCount == 0) ...[
                const SizedBox(height: 12),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.cloud_done_outlined,
                      size: 16,
                      color: AppColors.emeraldInk,
                    ),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        AppStringsUz.syncCenterEmpty,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.emeraldInk,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppGroupedSection(
          title: 'Ilova va boshqaruv',
          dividerIndent: 64,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: updateState.hasUpdate
                          ? AppColors.emeraldBg
                          : AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.system_update_rounded,
                      size: 19,
                      color: updateState.hasUpdate
                          ? AppColors.emerald
                          : AppColors.inkPrimary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          updateState.installedVersionName.isEmpty
                              ? 'Ilova versiyasi: —'
                              : 'Ilova versiyasi: v${updateState.installedVersionName}',
                          style: AppTypography.tabular(
                            const TextStyle(
                              fontFamily: AppTypography.headingFamily,
                              fontWeight: FontWeight.w600,
                              color: AppColors.inkPrimary,
                            ),
                          ),
                        ),
                        Text(
                          updateState.hasUpdate
                              ? 'Yangi v${updateState.availableUpdate!.latestVersionName} tayyor'
                              : (updateState.errorMessage ??
                                    'Eng so\'nggi versiya'),
                          style: TextStyle(
                            fontSize: 12,
                            color: updateState.hasUpdate
                                ? AppColors.emeraldInk
                                : AppColors.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: AppColors.surfaceSubtle,
                      side: BorderSide.none,
                      minimumSize: const Size(48, 40),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    onPressed:
                        updateState.stage == UpdateDownloadStage.checking
                        ? null
                        : () async {
                            if (updateState.hasUpdate) {
                              await showAppUpdateDialog(context);
                              return;
                            }
                            final res = await ref
                                .read(updateControllerProvider.notifier)
                                .checkForUpdate(silent: false);
                            if (!context.mounted) return;
                            if (res != null && !res.updateAvailable) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Ilova eng so\'nggi versiyada'),
                                ),
                              );
                            }
                          },
                    child: Text(
                      updateState.stage == UpdateDownloadStage.checking
                          ? 'Tekshirilmoqda...'
                          : (updateState.hasUpdate
                                ? 'Yangilash'
                                : 'Tekshirish'),
                    ),
                  ),
                ],
              ),
            ),
            if (isOwnerSettingsTab && isOwner && user != null)
              InkWell(
                onTap: () async {
                  final updated = await showEditUserCredentialsSheet(
                    context,
                    targetUser: user,
                    isSelf: true,
                  );
                  if (updated != null && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text("Hisob ma'lumotlari yangilandi"),
                      ),
                    );
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.manage_accounts_outlined,
                          size: 19,
                          color: AppColors.inkPrimary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              AppStringsUz.myAccountTitle,
                              style: TextStyle(
                                fontFamily: AppTypography.headingFamily,
                                fontWeight: FontWeight.w600,
                                color: AppColors.inkPrimary,
                              ),
                            ),
                            Text(
                              '@${user.username} • Login va parolni o\'zgartirish',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: AppColors.inkMuted,
                      ),
                    ],
                  ),
                ),
              ),
            if (isOwnerSettingsTab && isOwner)
              InkWell(
                onTap: () => context.go('/owner/users'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.people_outline_rounded,
                          size: 19,
                          color: AppColors.inkPrimary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppStringsUz.staffManagementTitle,
                              style: TextStyle(
                                fontFamily: AppTypography.headingFamily,
                                fontWeight: FontWeight.w600,
                                color: AppColors.inkPrimary,
                              ),
                            ),
                            Text(
                              'Xodimlar, login va parollarni boshqarish',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: AppColors.inkMuted,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (isOwnerSettingsTab && isOwner) ...[
          const SizedBox(height: AppSpacing.md),
          const SizedBox.shrink(),
        ],
        outboxAsync.when(
          loading: () => const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          ),
          error: (err, _) => AppErrorState(
            message: AppStringsUz.unknownError,
            onRetry: () => ref.invalidate(_outboxEventsProvider),
          ),
          data: (events) {
            if (events.isEmpty) {
              return const SizedBox.shrink();
            }

            return Column(
              children: events.map((event) {
                final isFailed = event.status == 'failed';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AppSurfaceCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    borderColor: isFailed
                        ? AppColors.crimsonBorder
                        : AppColors.border,
                    onTap: () =>
                        _showEventDetails(context, ref, event, isOwner),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _eventTypeLabel(event.eventType),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.inkPrimary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                isFailed
                                    ? (event.lastErrorMessage ??
                                          event.lastErrorCode ??
                                          AppStringsUz.statusFailed)
                                    : '${_formatLocalTime(event.occurredAt)} • Urinish: ${event.retryCount}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.tabular(
                                  TextStyle(
                                    fontSize: 12,
                                    color: isFailed
                                        ? AppColors.crimsonInk
                                        : AppColors.inkSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusPill(
                          label: isFailed
                              ? AppStringsUz.statusFailed
                              : AppStringsUz.statusPending,
                          tone: isFailed
                              ? StatusTone.danger
                              : StatusTone.warning,
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(growable: false),
            );
          },
        ),
      ],
    );
  }
}
