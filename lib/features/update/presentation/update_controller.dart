import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/update/app_updater_channel.dart';
import '../../../data/remote/app_update_api.dart';
import '../../auth/presentation/auth_controller.dart';

enum UpdateDownloadStage {
  idle,
  checking,
  downloading,
  verifying,
  installing,
  error,
}

class UpdateState {
  const UpdateState({
    this.stage = UpdateDownloadStage.idle,
    this.installedVersionName = '1.2.4',
    this.installedVersionCode = 2026121401,
    this.availableUpdate,
    this.progress = 0.0,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.bytesPerSecond = 0.0,
    this.needsInstallPermission = false,
    this.dismissedForSession = false,
    this.promptNonce = 0,
    this.errorMessage,
  });

  final UpdateDownloadStage stage;
  final String installedVersionName;
  final int installedVersionCode;
  final AppUpdateCheckDto? availableUpdate;
  final double progress;
  final int downloadedBytes;
  final int totalBytes;

  /// Smoothed download speed in bytes per second (0 means unknown).
  final double bytesPerSecond;
  final bool needsInstallPermission;
  final bool dismissedForSession;

  /// Incremented whenever the user should be prompted again (startup, resume,
  /// or a manual check) even if the same update is still available.
  final int promptNonce;
  final String? errorMessage;

  bool get hasUpdate =>
      availableUpdate != null && availableUpdate!.updateAvailable;

  UpdateState copyWith({
    UpdateDownloadStage? stage,
    String? installedVersionName,
    int? installedVersionCode,
    AppUpdateCheckDto? availableUpdate,
    bool clearAvailableUpdate = false,
    double? progress,
    int? downloadedBytes,
    int? totalBytes,
    double? bytesPerSecond,
    bool? needsInstallPermission,
    bool? dismissedForSession,
    int? promptNonce,
    String? errorMessage,
    bool clearError = false,
  }) {
    return UpdateState(
      stage: stage ?? this.stage,
      installedVersionName: installedVersionName ?? this.installedVersionName,
      installedVersionCode: installedVersionCode ?? this.installedVersionCode,
      availableUpdate: clearAvailableUpdate
          ? null
          : (availableUpdate ?? this.availableUpdate),
      progress: progress ?? this.progress,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      bytesPerSecond: bytesPerSecond ?? this.bytesPerSecond,
      needsInstallPermission:
          needsInstallPermission ?? this.needsInstallPermission,
      dismissedForSession: dismissedForSession ?? this.dismissedForSession,
      promptNonce: promptNonce ?? this.promptNonce,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final updateControllerProvider =
    NotifierProvider<UpdateController, UpdateState>(UpdateController.new);

class UpdateController extends Notifier<UpdateState> {
  CancelToken? _downloadCancelToken;
  bool _isChecking = false;

  @override
  UpdateState build() {
    ref.onDispose(() {
      _downloadCancelToken?.cancel();
      _downloadCancelToken = null;
    });
    return const UpdateState();
  }

  /// Called after login and every time the app returns to the foreground.
  Future<void> checkOnEntry() async {
    if (ref.read(authControllerProvider).status != AuthStatus.authenticated) {
      return;
    }
    await checkForUpdate(silent: true, forcePrompt: true);
  }

  Future<void> checkOnStartupOnce() async {
    await checkOnEntry();
  }

  Future<AppUpdateCheckDto?> checkForUpdate({
    bool silent = false,
    bool forcePrompt = false,
  }) async {
    if (state.stage == UpdateDownloadStage.downloading) {
      return state.availableUpdate;
    }
    if (_isChecking) return state.availableUpdate;
    _isChecking = true;

    final channel = ref.read(appUpdaterChannelProvider);
    final info = await channel.getAppInfo();

    if (!silent) {
      state = state.copyWith(
        stage: UpdateDownloadStage.checking,
        installedVersionName: info.versionName,
        installedVersionCode: info.versionCode,
        clearError: true,
      );
    } else {
      state = state.copyWith(
        installedVersionName: info.versionName,
        installedVersionCode: info.versionCode,
      );
    }

    try {
      final result = await ref
          .read(appUpdateApiProvider)
          .checkUpdate(
            currentVersionCode: info.versionCode,
            abi: info.primaryAbi,
          );
      final available = result.updateAvailable;
      final resetDismissal = forcePrompt || !silent;
      final shouldPrompt =
          available && (resetDismissal || !state.dismissedForSession);
      state = state.copyWith(
        stage: UpdateDownloadStage.idle,
        availableUpdate: available ? result : null,
        clearAvailableUpdate: !available,
        dismissedForSession: available
            ? (resetDismissal ? false : state.dismissedForSession)
            : false,
        promptNonce: shouldPrompt ? state.promptNonce + 1 : state.promptNonce,
        clearError: true,
      );
      return result;
    } on ApiException catch (e) {
      state = state.copyWith(
        stage: silent ? UpdateDownloadStage.idle : UpdateDownloadStage.error,
        errorMessage: silent ? null : e.message,
        clearError: silent,
      );
      return null;
    } catch (_) {
      state = state.copyWith(
        stage: silent ? UpdateDownloadStage.idle : UpdateDownloadStage.error,
        errorMessage: silent ? null : 'Yangilanishni tekshirib bo\'lmadi',
        clearError: silent,
      );
      return null;
    } finally {
      _isChecking = false;
    }
  }

  void dismissForSession() {
    if (state.availableUpdate?.forceUpdate == true) return;
    state = state.copyWith(dismissedForSession: true);
  }

  Future<void> openInstallPermissionSettings() async {
    await ref.read(appUpdaterChannelProvider).openUnknownSourcesSettings();
  }

  Future<void> downloadAndInstall() async {
    final update = state.availableUpdate;
    if (update == null || update.downloadUrl == null) return;

    final channel = ref.read(appUpdaterChannelProvider);
    final canInstall = await channel.canRequestPackageInstalls();
    if (!canInstall) {
      state = state.copyWith(
        needsInstallPermission: true,
        errorMessage:
            'Ilovani yangilash uchun "Noma\'lum manbalardan o\'rnatish" ruxsatini bir marta yoqing.',
      );
      return;
    }

    state = state.copyWith(
      needsInstallPermission: false,
      stage: UpdateDownloadStage.downloading,
      progress: 0.0,
      downloadedBytes: 0,
      totalBytes: update.fileSizeBytes ?? 0,
      bytesPerSecond: 0.0,
      clearError: true,
    );

    _downloadCancelToken?.cancel();
    final cancelToken = CancelToken();
    _downloadCancelToken = cancelToken;

    try {
      final tempDir = await getTemporaryDirectory();
      final updatesDir = Directory('${tempDir.path}/updates');
      if (!await updatesDir.exists()) {
        await updatesDir.create(recursive: true);
      } else {
        await for (final entity in updatesDir.list()) {
          if (entity is File && entity.path.endsWith('.apk')) {
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      }

      final savePath =
          '${updatesDir.path}/smart_ombor_v${update.latestVersionCode}.apk';

      var lastSampleAt = DateTime.now();
      var lastSampleBytes = 0;
      var lastReceived = 0;
      var lastUiUpdate = DateTime.now().subtract(const Duration(seconds: 1));
      double smoothedSpeed = 0.0;

      await ref
          .read(appUpdateApiProvider)
          .downloadApk(
            url: update.downloadUrl!,
            savePath: savePath,
            cancelToken: cancelToken,
            onProgress: (received, total) {
              if (!ref.mounted) return;
              final expectedTotal = total > 0
                  ? total
                  : (update.fileSizeBytes ?? 0);
              lastReceived = received;

              final now = DateTime.now();
              final sampleMs = now.difference(lastSampleAt).inMilliseconds;
              if (sampleMs >= 350) {
                final delta = received - lastSampleBytes;
                if (delta >= 0) {
                  final instant = delta / (sampleMs / 1000);
                  smoothedSpeed = smoothedSpeed <= 0
                      ? instant
                      : (smoothedSpeed * 0.65) + (instant * 0.35);
                }
                lastSampleAt = now;
                lastSampleBytes = received;
              }

              final isFinal = expectedTotal > 0 && received >= expectedTotal;
              if (!isFinal &&
                  now.difference(lastUiUpdate) <
                      const Duration(milliseconds: 180)) {
                return;
              }
              lastUiUpdate = now;
              state = state.copyWith(
                progress: expectedTotal > 0
                    ? (received / expectedTotal).clamp(0.0, 1.0)
                    : 0.0,
                downloadedBytes: received,
                totalBytes: expectedTotal,
                bytesPerSecond: smoothedSpeed,
              );
            },
          );

      final expectedSha = update.sha256?.trim().toLowerCase();
      if (expectedSha != null && expectedSha.isNotEmpty) {
        state = state.copyWith(
          stage: UpdateDownloadStage.verifying,
          progress: 1.0,
          downloadedBytes: lastReceived,
        );
        final actualSha = await channel.computeFileSha256(savePath);
        if (actualSha != null && actualSha.toLowerCase() != expectedSha) {
          state = state.copyWith(
            stage: UpdateDownloadStage.error,
            bytesPerSecond: 0.0,
            errorMessage:
                'Yuklangan fayl tekshiruvdan o\'tmadi. Qayta urinib ko\'ring.',
          );
          return;
        }
      }

      state = state.copyWith(
        stage: UpdateDownloadStage.installing,
        progress: 1.0,
        downloadedBytes: lastReceived,
      );
      await channel.installApk(savePath);
      state = state.copyWith(stage: UpdateDownloadStage.idle);
    } on ApiException catch (e) {
      state = state.copyWith(
        stage: UpdateDownloadStage.error,
        bytesPerSecond: 0.0,
        errorMessage: e.message,
      );
    } catch (_) {
      state = state.copyWith(
        stage: UpdateDownloadStage.error,
        bytesPerSecond: 0.0,
        errorMessage: 'Yuklab olishda xatolik yuz berdi',
      );
    }
  }
}
