import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../data/local/app_database.dart';
import '../../../sync/sync_engine.dart';
import '../../../sync/sync_state.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../auth/presentation/server_url_dialog.dart';

final _outboxEventsProvider = StreamProvider<List<SyncOutboxData>>((ref) {
  return ref.watch(appDatabaseProvider).syncDao.watchOutboxEvents();
});

class SyncCenterScreen extends ConsumerWidget {
  const SyncCenterScreen({
    this.isOwnerSettingsTab = false,
    super.key,
  });

  final bool isOwnerSettingsTab;

  String _eventTypeLabel(String eventType) {
    return switch (eventType) {
      'sale' => 'Sotuv',
      'return' => 'Qaytarish',
      'write_off' => 'Spisaniya',
      'receipt' => 'Kirim',
      _ => eventType,
    };
  }

  String _formatLocalTime(DateTime utc) {
    return DateFormat('dd.MM.yyyy HH:mm').format(utc.toLocal());
  }

  Future<void> _showEventDetails(
    BuildContext context,
    WidgetRef ref,
    SyncOutboxData event,
    bool isOwner,
  ) async {
    String formattedPayload = event.payloadJson;
    try {
      final decoded = jsonDecode(event.payloadJson);
      formattedPayload = const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {}

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_eventTypeLabel(event.eventType)),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('ID: ${event.eventId}'),
              const SizedBox(height: 6),
              Text('Vaqt: ${_formatLocalTime(event.occurredAt)}'),
              Text('Urinishlar: ${event.retryCount}'),
              if (event.lastErrorCode != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Xato kodi: ${event.lastErrorCode}',
                  style: const TextStyle(
                    color: Colors.red,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (event.lastErrorMessage != null)
                Text(
                  event.lastErrorMessage!,
                  style: const TextStyle(color: Colors.red),
                ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  formattedPayload,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (isOwner)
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
                        onPressed: () => Navigator.of(confirmCtx).pop(false),
                        child: const Text(AppStringsUz.cancel),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(confirmCtx).pop(true),
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.red,
                        ),
                        child: const Text(AppStringsUz.deleteEvent),
                      ),
                    ],
                  ),
                );
                if (confirmed == true) {
                  await ref
                      .read(syncEngineProvider.notifier)
                      .deleteFailedEvent(event.eventId);
                }
              },
              style: TextButton.styleFrom(foregroundColor: Colors.red),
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
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncState = ref.watch(syncEngineProvider);
    final outboxAsync = ref.watch(_outboxEventsProvider);
    final user = ref.watch(authControllerProvider).user;
    final isOwner = user?.role == UserRole.owner;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Chip(
                      avatar: Icon(
                        syncState.isOnline
                            ? Icons.wifi_rounded
                            : Icons.wifi_off_rounded,
                        size: 16,
                        color:
                            syncState.isOnline
                                ? Colors.green.shade800
                                : Colors.amber.shade900,
                      ),
                      label: Text(
                        syncState.isOnline
                            ? AppStringsUz.onlineLabel
                            : AppStringsUz.offlineLabel,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${AppStringsUz.pendingCountLabel}: ${syncState.pendingCount} • '
                      '${AppStringsUz.failedCountLabel}: ${syncState.failedCount}',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '${AppStringsUz.lastSyncLabel}: '
                  '${syncState.lastSyncSuccessAt == null ? AppStringsUz.neverSynced : _formatLocalTime(syncState.lastSyncSuccessAt!)}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.grey.shade700,
                  ),
                ),
                if (syncState.lastErrorMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    syncState.lastErrorMessage!,
                    style: const TextStyle(color: Colors.red, fontSize: 13),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed:
                            syncState.phase == SyncPhase.syncing
                                ? null
                                : () =>
                                    ref
                                        .read(syncEngineProvider.notifier)
                                        .syncNow(),
                        icon: const Icon(Icons.sync_rounded),
                        label: Text(
                          syncState.phase == SyncPhase.syncing
                              ? AppStringsUz.syncingNow
                              : AppStringsUz.syncNowButton,
                        ),
                      ),
                    ),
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
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (isOwnerSettingsTab && isOwner) ...[
          Card(
            child: ListTile(
              leading: const Icon(Icons.people_outline_rounded),
              title: const Text(
                AppStringsUz.staffManagementTitle,
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text('Sotuvchi qo\'shish va bloklash'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.go('/owner/users'),
            ),
          ),
          const SizedBox(height: 12),
        ],
        outboxAsync.when(
          loading: () => const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          ),
          error: (err, _) => Center(child: Text('Xatolik: $err')),
          data: (events) {
            if (events.isEmpty) {
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    children: [
                      Icon(
                        Icons.check_circle_outline_rounded,
                        size: 48,
                        color: Colors.green.shade600,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        AppStringsUz.syncCenterEmpty,
                        style: Theme.of(context).textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              );
            }

            return Column(
              children: events
                  .map((event) {
                    final isFailed = event.status == 'failed';
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: ListTile(
                          onTap:
                              () => _showEventDetails(
                                context,
                                ref,
                                event,
                                isOwner,
                              ),
                          leading: CircleAvatar(
                            backgroundColor:
                                isFailed
                                    ? Colors.red.shade50
                                    : Colors.amber.shade50,
                            child: Icon(
                              isFailed
                                  ? Icons.error_outline_rounded
                                  : Icons.schedule_rounded,
                              color: isFailed ? Colors.red : Colors.amber.shade800,
                            ),
                          ),
                          title: Text(
                            _eventTypeLabel(event.eventType),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            isFailed
                                ? (event.lastErrorMessage ??
                                    event.lastErrorCode ??
                                    AppStringsUz.statusFailed)
                                : '${_formatLocalTime(event.occurredAt)} • Urinish: ${event.retryCount}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Chip(
                            label: Text(
                              isFailed
                                  ? AppStringsUz.statusFailed
                                  : AppStringsUz.statusPending,
                              style: TextStyle(
                                color:
                                    isFailed
                                        ? Colors.red.shade900
                                        : Colors.amber.shade900,
                                fontSize: 12,
                              ),
                            ),
                            backgroundColor:
                                isFailed
                                    ? Colors.red.shade50
                                    : Colors.amber.shade50,
                          ),
                        ),
                      ),
                    );
                  })
                  .toList(growable: false),
            );
          },
        ),
      ],
    );
  }
}
