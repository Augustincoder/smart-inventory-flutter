import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/update/app_updater_channel.dart';
import '../../../data/remote/app_update_api.dart';
import '../../auth/presentation/auth_controller.dart';

enum UpdateDownloadStage {
  idle,
  checking,
  downloading,
  verifying,
  downloaded,
  installing,
  error,
}

class UpdateState {
  const UpdateState({
    this.stage = UpdateDownloadStage.idle,
    this.installedVersionName = '',
    this.installedVersionCode = 0,
    this.availableUpdate,
    this.progress = 0.0,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.bytesPerSecond = 0.0,
    this.downloadPath,
    this.downloadedVersionCode,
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

  /// Absolute path of a fully downloaded APK that is ready to install.
  final String? downloadPath;
  final int? downloadedVersionCode;
  final bool needsInstallPermission;
  final bool dismissedForSession;

  /// Incremented whenever the user should be prompted again (startup, resume,
  /// download completion, or a manual check) even if the same update is still
  /// available.
  final int promptNonce;
  final String? errorMessage;

  bool get hasUpdate =>
      availableUpdate != null && availableUpdate!.updateAvailable;

  bool get isDownloadedReady =>
      stage == UpdateDownloadStage.downloaded &&
      downloadPath != null &&
      downloadPath!.isNotEmpty;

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
    String? downloadPath,
    int? downloadedVersionCode,
    bool clearDownload = false,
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
      downloadPath: clearDownload ? null : (downloadPath ?? this.downloadPath),
      downloadedVersionCode: clearDownload
          ? null
          : (downloadedVersionCode ?? this.downloadedVersionCode),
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
  StreamSubscription<UpdateDownloadEvent>? _downloadSub;
  bool _isChecking = false;
  bool _verifyingDownload = false;
  String? _verifiedPath;
  DateTime? _lastSampleAt;
  int _lastSampleBytes = 0;
  double _smoothedSpeed = 0.0;

  @override
  UpdateState build() {
    final channel = ref.read(appUpdaterChannelProvider);
    _downloadSub = channel.downloadEvents.listen(_onDownloadEvent);
    ref.onDispose(() {
      _downloadSub?.cancel();
      _downloadSub = null;
    });
    unawaited(_restoreDownloadState());
    unawaited(_loadInstalledAppInfo());
    return const UpdateState();
  }

  Future<void> _loadInstalledAppInfo() async {
    try {
      final info = await ref.read(appUpdaterChannelProvider).getAppInfo();
      if (!ref.mounted) return;
      state = state.copyWith(
        installedVersionName: info.versionName,
        installedVersionCode: info.versionCode,
      );
    } catch (_) {}
  }

  /// Called after login and every time the app returns to the foreground.
  /// Respects `dismissedForSession` so cashiers are never nagged mid-shift (`UPD-01`).
  Future<void> checkOnEntry() async {
    if (ref.read(authControllerProvider).status != AuthStatus.authenticated) {
      return;
    }
    await _restoreDownloadState();
    await checkForUpdate(silent: true, forcePrompt: false);
  }

  Future<void> checkOnStartupOnce() async {
    await checkOnEntry();
  }

  /// Restores a background `DownloadManager` download after app restart or
  /// after the user comes back from another app.
  Future<void> _restoreDownloadState() async {
    final stateEvent = await ref
        .read(appUpdaterChannelProvider)
        .getDownloadState();
    if (!ref.mounted) return;
    await _applyNativeState(stateEvent, prompt: true);
  }

  void _onDownloadEvent(UpdateDownloadEvent event) {
    unawaited(_applyNativeState(event, prompt: true));
  }

  Future<void> _applyNativeState(
    UpdateDownloadEvent event, {
    required bool prompt,
  }) async {
    if (!ref.mounted) return;

    switch (event.stage) {
      case BackgroundDownloadStage.idle:
        if (state.stage == UpdateDownloadStage.downloading ||
            state.stage == UpdateDownloadStage.verifying ||
            state.stage == UpdateDownloadStage.installing) {
          state = state.copyWith(
            stage: UpdateDownloadStage.idle,
            progress: 0,
            downloadedBytes: 0,
            totalBytes: 0,
            bytesPerSecond: 0,
            clearDownload: true,
          );
        }
        return;

      case BackgroundDownloadStage.downloading:
        if (state.stage == UpdateDownloadStage.verifying ||
            state.stage == UpdateDownloadStage.downloaded ||
            state.stage == UpdateDownloadStage.installing) {
          return;
        }
        final now = DateTime.now();
        final previousSampleAt = _lastSampleAt;
        final delta = event.downloadedBytes - _lastSampleBytes;
        if (previousSampleAt != null && delta >= 0) {
          final milliseconds = now.difference(previousSampleAt).inMilliseconds;
          if (milliseconds >= 250) {
            final instant = delta / (milliseconds / 1000);
            _smoothedSpeed = _smoothedSpeed <= 0
                ? instant
                : (_smoothedSpeed * 0.65) + (instant * 0.35);
            _lastSampleAt = now;
            _lastSampleBytes = event.downloadedBytes;
          }
        } else {
          _lastSampleAt = now;
          _lastSampleBytes = event.downloadedBytes;
        }

        final total = event.totalBytes > 0
            ? event.totalBytes
            : (state.availableUpdate?.fileSizeBytes ?? 0);
        state = state.copyWith(
          stage: UpdateDownloadStage.downloading,
          progress: total > 0
              ? (event.downloadedBytes / total).clamp(0.0, 1.0)
              : 0.0,
          downloadedBytes: event.downloadedBytes,
          totalBytes: total,
          bytesPerSecond: _smoothedSpeed,
          clearDownload: true,
          clearError: true,
        );
        return;

      case BackgroundDownloadStage.completed:
        final path = event.path;
        if (path == null || path.isEmpty) {
          state = state.copyWith(
            stage: UpdateDownloadStage.error,
            bytesPerSecond: 0,
            errorMessage:
                'Yuklangan fayl topilmadi. Iltimos, qayta yuklab oling.',
          );
          return;
        }

        // Stale APKs of the already-installed version are removed natively
        // (MainActivity compares the APK version with the running package),
        // so no extra check is needed here.

        final expectedSha = event.sha256?.trim().toLowerCase();
        if (expectedSha != null &&
            expectedSha.isNotEmpty &&
            _verifiedPath != path) {
          if (_verifyingDownload) {
            return;
          }
          _verifyingDownload = true;
          state = state.copyWith(
            stage: UpdateDownloadStage.verifying,
            progress: 1,
            downloadedBytes: event.downloadedBytes,
            totalBytes: event.totalBytes,
            bytesPerSecond: 0,
            clearError: true,
          );
          try {
            final actualSha = await ref
                .read(appUpdaterChannelProvider)
                .computeFileSha256(path);
            if (!ref.mounted) return;
            if (actualSha == null ||
                actualSha.isEmpty ||
                actualSha.toLowerCase() != expectedSha) {
              await ref
                  .read(appUpdaterChannelProvider)
                  .cancelBackgroundDownload();
              if (!ref.mounted) return;
              _verifiedPath = null;
              state = state.copyWith(
                stage: UpdateDownloadStage.error,
                bytesPerSecond: 0,
                clearDownload: true,
                errorMessage:
                    'Yuklangan fayl tekshiruvdan o\'tmadi. Qayta urinib ko\'ring.',
              );
              return;
            }
            _verifiedPath = path;
          } catch (_) {
            try {
              await ref
                  .read(appUpdaterChannelProvider)
                  .cancelBackgroundDownload();
            } catch (_) {}
            if (!ref.mounted) return;
            _verifiedPath = null;
            state = state.copyWith(
              stage: UpdateDownloadStage.error,
              bytesPerSecond: 0,
              clearDownload: true,
              errorMessage:
                  'Yuklangan faylni tekshirib bo\'lmadi. Qayta urinib ko\'ring.',
            );
            return;
          } finally {
            _verifyingDownload = false;
          }
        }

        if (!ref.mounted) return;
        final update = state.availableUpdate;
        final placeholder = update == null && event.versionCode > 0
            ? AppUpdateCheckDto(
                updateAvailable: true,
                forceUpdate: false,
                latestVersionCode: event.versionCode,
                latestVersionName: event.versionCode.toString(),
                minSupportedVersionCode: 1,
                releaseNotes:
                    'Yangi versiya fonda muvaffaqiyatli yuklab olindi. O\'rnatish uchun pastdagi tugmani bosing.',
                sha256: event.sha256,
                fileSizeBytes: event.totalBytes > 0 ? event.totalBytes : null,
              )
            : null;

        state = state.copyWith(
          stage: UpdateDownloadStage.downloaded,
          availableUpdate: placeholder,
          progress: 1,
          downloadedBytes: event.downloadedBytes > 0
              ? event.downloadedBytes
              : event.totalBytes,
          totalBytes: event.totalBytes,
          bytesPerSecond: 0,
          downloadPath: path,
          downloadedVersionCode: event.versionCode,
          promptNonce: prompt && (update != null || placeholder != null)
              ? state.promptNonce + 1
              : state.promptNonce,
          clearError: true,
        );
        return;

      case BackgroundDownloadStage.failed:
        state = state.copyWith(
          stage: UpdateDownloadStage.error,
          bytesPerSecond: 0,
          errorMessage: event.error ?? 'Yuklab olishda xatolik yuz berdi',
          // Re-open the dialog if the user sent the download to the background
          // and it then failed, so the failure is never silent.
          promptNonce: prompt ? state.promptNonce + 1 : state.promptNonce,
        );
        return;
    }
  }

  Future<AppUpdateCheckDto?> checkForUpdate({
    bool silent = false,
    bool forcePrompt = false,
  }) async {
    // While a download is running we still want to refresh the update metadata
    // after a cold restart (the restored state only knows the version code),
    // but only when the dialog has no details yet.
    if ((state.stage == UpdateDownloadStage.downloading &&
            state.availableUpdate != null) ||
        state.stage == UpdateDownloadStage.verifying ||
        state.stage == UpdateDownloadStage.installing) {
      return state.availableUpdate;
    }
    if (_isChecking) return state.availableUpdate;
    _isChecking = true;
    final wasDownloading = state.stage == UpdateDownloadStage.downloading;

    try {
      final channel = ref.read(appUpdaterChannelProvider);
      final info = await channel.getAppInfo();
      if (!ref.mounted) return null;

      if (!silent) {
        state = state.copyWith(
          stage: wasDownloading
              ? UpdateDownloadStage.downloading
              : UpdateDownloadStage.checking,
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

      final result = await ref
          .read(appUpdateApiProvider)
          .checkUpdate(
            currentVersionCode: info.versionCode,
            abi: info.primaryAbi,
          );
      if (!ref.mounted) return null;
      final available = result.updateAvailable;
      // Keep the "downloaded" state when the APK we already have on disk is
      // exactly the version the server is offering. Without this, a silent
      // check on resume would reset the dialog to "Yangilash" and force the
      // user to download the same file twice.
      final downloadedCode = state.downloadedVersionCode;
      final downloadedMatches =
          state.downloadPath != null &&
          downloadedCode != null &&
          downloadedCode == result.latestVersionCode &&
          result.latestVersionCode > info.versionCode;
      final resetDismissal = forcePrompt || !silent;
      final shouldPrompt =
          (available || downloadedMatches) &&
          (resetDismissal || !state.dismissedForSession);
      final keepDownload = available || downloadedMatches;
      state = state.copyWith(
        stage: wasDownloading
            ? UpdateDownloadStage.downloading
            : (downloadedMatches
                  ? UpdateDownloadStage.downloaded
                  : UpdateDownloadStage.idle),
        availableUpdate: available ? result : state.availableUpdate,
        clearAvailableUpdate: !available && !downloadedMatches,
        clearDownload: !keepDownload,
        dismissedForSession: keepDownload
            ? (resetDismissal ? false : state.dismissedForSession)
            : false,
        promptNonce: shouldPrompt ? state.promptNonce + 1 : state.promptNonce,
        clearError: true,
      );
      return result;
    } on ApiException catch (e) {
      if (!ref.mounted) return null;
      state = state.copyWith(
        stage: silent ? UpdateDownloadStage.idle : UpdateDownloadStage.error,
        errorMessage: silent ? null : e.message,
        clearError: silent,
      );
      return null;
    } catch (_) {
      if (!ref.mounted) return null;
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

  String? _resolveDownloadUrl(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final parsed = Uri.tryParse(trimmed);
    if (parsed != null && parsed.hasScheme) return trimmed;
    try {
      final baseUrl = ref.read(apiBaseUrlProvider).trim();
      if (baseUrl.isEmpty) return trimmed;
      return Uri.parse(baseUrl).resolve(trimmed).toString();
    } catch (_) {
      return trimmed;
    }
  }

  /// Starts (or resumes) the native background download. The `DownloadManager`
  /// keeps downloading when the screen turns off or the app is backgrounded.
  Future<void> downloadAndInstall() async {
    final update = state.availableUpdate;
    if (update == null) return;

    if (state.isDownloadedReady) {
      await installDownloaded();
      return;
    }
    final resolvedDirect = _resolveDownloadUrl(update.directDownloadUrl);
    final resolvedProxy = _resolveDownloadUrl(update.downloadUrl);
    final primaryUrl = resolvedDirect ?? resolvedProxy;
    if (primaryUrl == null) return;
    final fallbackUrl = primaryUrl == resolvedProxy ? null : resolvedProxy;

    final channel = ref.read(appUpdaterChannelProvider);
    final canInstall = await channel.canRequestPackageInstalls();
    if (!ref.mounted) return;
    if (!canInstall) {
      state = state.copyWith(
        needsInstallPermission: true,
        errorMessage:
            'Ilovani yangilash uchun "Noma\'lum manbalardan o\'rnatish" ruxsatini bir marta yoqing.',
      );
      return;
    }

    _lastSampleAt = DateTime.now();
    _lastSampleBytes = 0;
    _smoothedSpeed = 0.0;
    _verifiedPath = null;

    state = state.copyWith(
      needsInstallPermission: false,
      stage: UpdateDownloadStage.downloading,
      progress: 0.0,
      downloadedBytes: 0,
      totalBytes: update.fileSizeBytes ?? 0,
      bytesPerSecond: 0.0,
      clearDownload: true,
      clearError: true,
    );

    try {
      final fileName = 'smart_ombor_v${update.latestVersionCode}.apk';

      final initial = await channel.startBackgroundDownload(
        url: primaryUrl,
        fallbackUrl: fallbackUrl,
        fileName: fileName,
        versionCode: update.latestVersionCode,
        sha256: update.sha256,
      );
      if (!ref.mounted) return;
      await _applyNativeState(initial, prompt: false);
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(
        stage: UpdateDownloadStage.error,
        bytesPerSecond: 0.0,
        errorMessage: 'Yuklab olishni boshlab bo\'lmadi',
      );
    }
  }

  /// Opens the Android installer for the already downloaded APK.
  Future<void> installDownloaded() async {
    final path = state.downloadPath;
    final update = state.availableUpdate;
    if (path == null || path.isEmpty || update == null) return;

    final channel = ref.read(appUpdaterChannelProvider);
    final canInstall = await channel.canRequestPackageInstalls();
    if (!ref.mounted) return;
    if (!canInstall) {
      state = state.copyWith(
        needsInstallPermission: true,
        errorMessage:
            'Ilovani yangilash uchun "Noma\'lum manbalardan o\'rnatish" ruxsatini bir marta yoqing.',
      );
      return;
    }

    state = state.copyWith(stage: UpdateDownloadStage.installing);
    try {
      await channel.installApk(path);
      if (!ref.mounted) return;
      // If the user cancels the system installer, keep the downloaded file so
      // they can retry later without downloading it again.
      state = state.copyWith(stage: UpdateDownloadStage.downloaded);
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(
        stage: UpdateDownloadStage.downloaded,
        errorMessage:
            'O\'rnatish oynasini ochib bo\'lmadi. Qayta urinib ko\'ring.',
      );
    }
  }

  Future<void> cancelDownload() async {
    await ref.read(appUpdaterChannelProvider).cancelBackgroundDownload();
    if (!ref.mounted) return;
    _verifiedPath = null;
    _lastSampleAt = null;
    _lastSampleBytes = 0;
    _smoothedSpeed = 0;
    state = state.copyWith(
      stage: UpdateDownloadStage.idle,
      progress: 0,
      downloadedBytes: 0,
      totalBytes: 0,
      bytesPerSecond: 0,
      clearDownload: true,
      clearError: true,
    );
  }
}
