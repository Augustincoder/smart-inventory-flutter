import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_tokens.dart';
import 'update_controller.dart';

Future<void> showAppUpdateDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _AppUpdateDialog(),
  );
}

class _AppUpdateDialog extends ConsumerWidget {
  const _AppUpdateDialog();

  String _formatSizeMb(int? bytes) {
    if (bytes == null || bytes <= 0) return '';
    final mb = (bytes / (1024 * 1024)).toStringAsFixed(1);
    return '$mb MB';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updateControllerProvider);
    final update = state.availableUpdate;
    if (update == null) {
      return const SizedBox.shrink();
    }

    final isBusy =
        state.stage == UpdateDownloadStage.downloading ||
        state.stage == UpdateDownloadStage.verifying ||
        state.stage == UpdateDownloadStage.installing;
    final sizeText = _formatSizeMb(update.fileSizeBytes);

    return PopScope(
      canPop: !update.forceUpdate && !isBusy,
      child: AlertDialog(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.emeraldBg,
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: const Icon(
                Icons.system_update_rounded,
                color: AppColors.emerald,
                size: 22,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Yangi versiya — v${update.latestVersionName}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (sizeText.isNotEmpty)
                    Text(
                      'Hajmi: $sizeText',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.inkMuted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (update.releaseNotes.trim().isNotEmpty)
              Text(
                update.releaseNotes.trim(),
                style: const TextStyle(
                  fontSize: 13.5,
                  color: AppColors.inkSecondary,
                  height: 1.4,
                ),
              )
            else
              const Text(
                'Ilovaning yangi va barqaror versiyasi tayyor.',
                style: TextStyle(fontSize: 13.5, color: AppColors.inkSecondary),
              ),
            if (isBusy) ...[
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: LinearProgressIndicator(
                  value:
                      state.stage == UpdateDownloadStage.downloading &&
                              state.progress > 0
                          ? state.progress
                          : null,
                  minHeight: 7,
                  color: AppColors.emerald,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                switch (state.stage) {
                  UpdateDownloadStage.downloading =>
                    'Yuklanmoqda... ${(state.progress * 100).round()}%',
                  UpdateDownloadStage.verifying => 'Tekshirilmoqda...',
                  UpdateDownloadStage.installing => 'O\'rnatish ochilmoqda...',
                  _ => '',
                },
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.inkMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (state.needsInstallPermission) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.amberBg,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(color: AppColors.amberBorder),
                ),
                child: const Text(
                  'Android sozlamasida "Smart Ombor" uchun ruxsatni bir marta yoqing, so\'ng "Qayta urinish"ni bosing.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.amberInk,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            if (state.errorMessage != null && !state.needsInstallPermission) ...[
              const SizedBox(height: 12),
              Text(
                state.errorMessage!,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.crimson,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (!update.forceUpdate && !isBusy)
            TextButton(
              onPressed: () {
                ref.read(updateControllerProvider.notifier).dismissForSession();
                Navigator.of(context).pop();
              },
              child: const Text('Keyinroq'),
            ),
          if (state.needsInstallPermission)
            OutlinedButton(
              onPressed:
                  () => unawaited(
                    ref
                        .read(updateControllerProvider.notifier)
                        .openInstallPermissionSettings(),
                  ),
              child: const Text('Sozlamani ochish'),
            ),
          FilledButton(
            onPressed:
                isBusy
                    ? null
                    : () => unawaited(
                      ref
                          .read(updateControllerProvider.notifier)
                          .downloadAndInstall(),
                    ),
            child: Text(
              state.needsInstallPermission
                  ? 'Qayta urinish'
                  : (isBusy ? 'Kuting...' : 'Yangilash'),
            ),
          ),
        ],
      ),
    );
  }
}
