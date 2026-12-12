import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/update/app_updater_channel.dart';
import '../../../data/remote/app_update_api.dart';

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
    this.installedVersionName = '1.2.0',
    this.installedVersionCode = 3,
    this.availableUpdate,
    this.progress = 0.0,
    this.needsInstallPermission = false,
    this.dismissedForSession = false,
    this.errorMessage,
  });

  final UpdateDownloadStage stage;
  final String installedVersionName;
  final int installedVersionCode;
  final AppUpdateCheckDto? availableUpdate;
  final double progress;
  final bool needsInstallPermission;
  final bool dismissedForSession;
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
    bool? needsInstallPermission,
    bool? dismissedForSession,
    String? errorMessage,
    bool clearError = false,
  }) {
    return UpdateState(
      stage: stage ?? this.stage,
      installedVersionName: installedVersionName ?? this.installedVersionName,
      installedVersionCode: installedVersionCode ?? this.installedVersionCode,
      availableUpdate:
          clearAvailableUpdate
              ? null
              : (availableUpdate ?? this.availableUpdate),
      progress: progress ?? this.progress,
      needsInstallPermission:
          needsInstallPermission ?? this.needsInstallPermission,
      dismissedForSession: dismissedForSession ?? this.dismissedForSession,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final updateControllerProvider =
    NotifierProvider<UpdateController, UpdateState>(UpdateController.new);

class UpdateController extends Notifier<UpdateState> {
  CancelToken? _downloadCancelToken;
  bool _checkedOnStartup = false;

  @override
  UpdateState build() {
    ref.onDispose(() {
      _downloadCancelToken?.cancel();
      _downloadCancelToken = null;
    });
    return const UpdateState();
  }

  Future<void> checkOnStartupOnce() async {
    if (_checkedOnStartup) return;
    _checkedOnStartup = true;
    await checkForUpdate(silent: true);
  }

  Future<AppUpdateCheckDto?> checkForUpdate({bool silent = false}) async {
    if (state.stage == UpdateDownloadStage.downloading) {
      return state.availableUpdate;
    }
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
      state = state.copyWith(
        stage: UpdateDownloadStage.idle,
        availableUpdate: result.updateAvailable ? result : null,
        clearAvailableUpdate: !result.updateAvailable,
        dismissedForSession: silent ? state.dismissedForSession : false,
        clearError: true,
      );
      return result;
    } on ApiException catch (e) {
      state = state.copyWith(
        stage: silent ? UpdateDownloadStage.idle : UpdateDownloadStage.error,
        errorMessage: silent ? null : e.message,
      );
      return null;
    } catch (_) {
      state = state.copyWith(
        stage: silent ? UpdateDownloadStage.idle : UpdateDownloadStage.error,
        errorMessage: silent ? null : 'Yangilanishni tekshirib bo\'lmadi',
      );
      return null;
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

      await ref
          .read(appUpdateApiProvider)
          .downloadApk(
            url: update.downloadUrl!,
            savePath: savePath,
            cancelToken: cancelToken,
            onProgress: (received, total) {
              final expectedTotal =
                  total > 0 ? total : (update.fileSizeBytes ?? 0);
              if (expectedTotal > 0) {
                state = state.copyWith(
                  progress: (received / expectedTotal).clamp(0.0, 1.0),
                );
              }
            },
          );

      final expectedSha = update.sha256?.trim().toLowerCase();
      if (expectedSha != null && expectedSha.isNotEmpty) {
        state = state.copyWith(stage: UpdateDownloadStage.verifying);
        final actualSha = await channel.computeFileSha256(savePath);
        if (actualSha != null && actualSha.toLowerCase() != expectedSha) {
          state = state.copyWith(
            stage: UpdateDownloadStage.error,
            errorMessage:
                'Yuklangan fayl tekshiruvdan o\'tmadi. Qayta urinib ko\'ring.',
          );
          return;
        }
      }

      state = state.copyWith(
        stage: UpdateDownloadStage.installing,
        progress: 1.0,
      );
      await channel.installApk(savePath);
      state = state.copyWith(stage: UpdateDownloadStage.idle);
    } on ApiException catch (e) {
      state = state.copyWith(
        stage: UpdateDownloadStage.error,
        errorMessage: e.message,
      );
    } catch (_) {
      state = state.copyWith(
        stage: UpdateDownloadStage.error,
        errorMessage: 'Yuklab olishda xatolik yuz berdi',
      );
    }
  }
}
