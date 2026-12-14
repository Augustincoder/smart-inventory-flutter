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

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = <String>['B', 'KB', 'MB', 'GB'];
    var value = bytes.toDouble();
    var index = 0;
    while (value >= 1024 && index < units.length - 1) {
      value /= 1024;
      index++;
    }
    final digits = index == 0 ? 0 : (value >= 100 ? 0 : 1);
    return '${value.toStringAsFixed(digits)} ${units[index]}';
  }

  String _formatSpeed(double bytesPerSecond) {
    if (bytesPerSecond <= 0) return '—';
    return '${_formatBytes(bytesPerSecond.round())}/s';
  }

  String? _formatEta(UpdateState state) {
    if (state.bytesPerSecond <= 0 || state.totalBytes <= 0) return null;
    final remaining = state.totalBytes - state.downloadedBytes;
    if (remaining <= 0) return '0 s';
    final seconds = (remaining / state.bytesPerSecond).ceil();
    if (seconds < 60) return '$seconds s';
    final minutes = seconds ~/ 60;
    final rest = seconds % 60;
    return '$minutes daq ${rest.toString().padLeft(2, '0')} s';
  }

  Widget _buildProgress(UpdateState state) {
    final isDownloading = state.stage == UpdateDownloadStage.downloading;
    final isReady = state.stage == UpdateDownloadStage.downloaded;
    final percent = (state.progress * 100).round().clamp(0, 100);
    final totalKnown = state.totalBytes > 0;
    final downloadedText = totalKnown
        ? '${_formatBytes(state.downloadedBytes)} / ${_formatBytes(state.totalBytes)}'
        : _formatBytes(state.downloadedBytes);
    final eta = isDownloading ? _formatEta(state) : null;

    final (IconData icon, String title) = switch (state.stage) {
      UpdateDownloadStage.downloading => (
        Icons.cloud_download_rounded,
        'Yuklanmoqda',
      ),
      UpdateDownloadStage.verifying => (
        Icons.verified_user_outlined,
        'Fayl tekshirilmoqda',
      ),
      UpdateDownloadStage.downloaded => (
        Icons.check_circle_outline_rounded,
        'Yuklab olindi',
      ),
      UpdateDownloadStage.installing => (
        Icons.install_mobile_rounded,
        'O\'rnatish ochilmoqda',
      ),
      _ => (Icons.system_update_rounded, 'Tayyorlanmoqda'),
    };

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppColors.emerald),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.inkPrimary,
                  ),
                ),
              ),
              if (isDownloading || isReady)
                Text(
                  '$percent%',
                  style: AppTypography.tabular(
                    const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: AppColors.emeraldInk,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: LinearProgressIndicator(
              value: isDownloading
                  ? (state.progress > 0 ? state.progress : null)
                  : (isReady ? 1 : null),
              minHeight: 8,
              color: AppColors.emerald,
              backgroundColor: AppColors.border,
            ),
          ),
          if (isReady) ...[
            const SizedBox(height: 8),
            const Text(
              'Fayl fonda to\'liq yuklandi. O\'rnatish uchun pastdagi tugmani bosing — ilova yangilanadi va qayta ochiladi.',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.emeraldInk,
                height: 1.35,
              ),
            ),
          ] else if (isDownloading) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _ProgressMetric(
                    icon: Icons.data_usage_rounded,
                    label: 'Yuklandi',
                    value: downloadedText,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ProgressMetric(
                    icon: Icons.speed_rounded,
                    label: 'Tezlik',
                    value: _formatSpeed(state.bytesPerSecond),
                  ),
                ),
              ],
            ),
            if (eta != null) ...[
              const SizedBox(height: 6),
              Text(
                'Taxminan $eta qoldi',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkMuted,
                ),
              ),
            ],
          ] else ...[
            const SizedBox(height: 8),
            Text(
              state.stage == UpdateDownloadStage.verifying
                  ? 'Yuklangan fayl xavfsizligi tekshirilmoqda...'
                  : 'Android o\'rnatish oynasi ochilmoqda...',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.inkMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updateControllerProvider);
    final update = state.availableUpdate;
    if (update == null) {
      // The release can disappear while the dialog is open (e.g. the server
      // withdrew it). Never leave an invisible, non-dismissible modal behind.
      return AlertDialog(
        content: const Text('Yangilanish ma\'lumoti o\'zgardi.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Yopish'),
          ),
        ],
      );
    }

    final isActive =
        state.stage == UpdateDownloadStage.downloading ||
        state.stage == UpdateDownloadStage.verifying ||
        state.stage == UpdateDownloadStage.installing;
    final isDownloading = state.stage == UpdateDownloadStage.downloading;
    final isBusy =
        state.stage == UpdateDownloadStage.verifying ||
        state.stage == UpdateDownloadStage.installing;
    final isReady = state.stage == UpdateDownloadStage.downloaded;
    final sizeText = _formatSizeMb(update.fileSizeBytes);

    return PopScope(
      // The dialog must never disappear from a system back gesture or an
      // accidental outside tap. Only its own buttons decide the outcome.
      canPop: false,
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
        content: SingleChildScrollView(
          child: Column(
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
                  style: TextStyle(
                    fontSize: 13.5,
                    color: AppColors.inkSecondary,
                  ),
                ),
              if (isActive || isReady) ...[
                const SizedBox(height: 16),
                _buildProgress(state),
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
              if (state.errorMessage != null &&
                  !state.needsInstallPermission) ...[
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
        ),
        actions: [
          if (!update.forceUpdate && !isBusy && !isDownloading)
            TextButton(
              onPressed: () {
                ref.read(updateControllerProvider.notifier).dismissForSession();
                Navigator.of(context).pop();
              },
              child: const Text('Keyinroq'),
            ),
          if (state.needsInstallPermission)
            OutlinedButton(
              onPressed: () => unawaited(
                ref
                    .read(updateControllerProvider.notifier)
                    .openInstallPermissionSettings(),
              ),
              child: const Text('Sozlamani ochish'),
            ),
          FilledButton(
            onPressed: state.needsInstallPermission
                ? () => unawaited(
                    ref
                        .read(updateControllerProvider.notifier)
                        .downloadAndInstall(),
                  )
                : isReady
                ? () => unawaited(
                    ref
                        .read(updateControllerProvider.notifier)
                        .installDownloaded(),
                  )
                : state.stage == UpdateDownloadStage.downloading
                ? () => Navigator.of(context).pop()
                : isBusy
                ? null
                : () => unawaited(
                    ref
                        .read(updateControllerProvider.notifier)
                        .downloadAndInstall(),
                  ),
            child: Text(
              state.needsInstallPermission
                  ? 'Qayta urinish'
                  : isReady
                  ? 'O\'rnatish va yangilash'
                  : state.stage == UpdateDownloadStage.downloading
                  ? 'Fonda davom etsin'
                  : isBusy
                  ? (state.stage == UpdateDownloadStage.verifying
                        ? 'Tekshirilmoqda...'
                        : 'O\'rnatilmoqda...')
                  : 'Yangilash',
            ),
          ),
        ],
      ),
    );
  }
}

class _ProgressMetric extends StatelessWidget {
  const _ProgressMetric({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 15, color: AppColors.inkMuted),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AppColors.inkMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.tabular(
                    const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.inkPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
