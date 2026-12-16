import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum BackgroundDownloadStage { idle, downloading, completed, failed }

class UpdateDownloadEvent {
  const UpdateDownloadEvent({
    required this.stage,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.versionCode = 0,
    this.path,
    this.sha256,
    this.error,
  });

  const UpdateDownloadEvent.idle() : this(stage: BackgroundDownloadStage.idle);

  final BackgroundDownloadStage stage;
  final int downloadedBytes;
  final int totalBytes;
  final int versionCode;
  final String? path;
  final String? sha256;
  final String? error;

  bool get isCompleted => stage == BackgroundDownloadStage.completed;
  bool get isFailed => stage == BackgroundDownloadStage.failed;

  factory UpdateDownloadEvent.fromMap(Map<dynamic, dynamic> map) {
    final rawStage = map['stage']?.toString();
    final stage = switch (rawStage) {
      'completed' => BackgroundDownloadStage.completed,
      'failed' => BackgroundDownloadStage.failed,
      'downloading' => BackgroundDownloadStage.downloading,
      _ => BackgroundDownloadStage.idle,
    };
    return UpdateDownloadEvent(
      stage: stage,
      downloadedBytes: (map['downloadedBytes'] as num?)?.toInt() ?? 0,
      totalBytes: (map['totalBytes'] as num?)?.toInt() ?? 0,
      versionCode: (map['versionCode'] as num?)?.toInt() ?? 0,
      path: map['path'] as String?,
      sha256: map['sha256'] as String?,
      error: map['error'] as String?,
    );
  }
}

class InstalledAppInfo {
  const InstalledAppInfo({
    required this.versionCode,
    required this.versionName,
    required this.supportedAbis,
  });

  final int versionCode;
  final String versionName;
  final List<String> supportedAbis;

  String get primaryAbi {
    if (supportedAbis.isEmpty) return 'arm64-v8a';
    for (final abi in supportedAbis) {
      if (abi == 'arm64-v8a' || abi == 'armeabi-v7a' || abi == 'x86_64') {
        return abi;
      }
    }
    return supportedAbis.first;
  }
}

final appUpdaterChannelProvider = Provider<AppUpdaterChannel>((ref) {
  return AppUpdaterChannel();
});

class AppUpdaterChannel {
  static const MethodChannel _channel = MethodChannel(
    'uz.smartinventory.app/updater',
  );
  static const EventChannel _events = EventChannel(
    'uz.smartinventory.app/updater_events',
  );

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Native `DownloadManager` progress/completion events. Downloading keeps
  /// running while the screen is off or the user switches apps.
  Stream<UpdateDownloadEvent> get downloadEvents {
    if (!_isAndroid) return const Stream<UpdateDownloadEvent>.empty();
    return _events
        .receiveBroadcastStream()
        .where((event) => event is Map)
        .map((event) => UpdateDownloadEvent.fromMap(event as Map))
        .handleError((Object _) {});
  }

  Future<UpdateDownloadEvent> getDownloadState() async {
    if (!_isAndroid) return const UpdateDownloadEvent.idle();
    try {
      final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
        'getUpdateDownloadState',
      );
      return raw == null
          ? const UpdateDownloadEvent.idle()
          : UpdateDownloadEvent.fromMap(raw);
    } on MissingPluginException {
      return const UpdateDownloadEvent.idle();
    } on PlatformException {
      return const UpdateDownloadEvent.idle();
    }
  }

  Future<UpdateDownloadEvent> startBackgroundDownload({
    required String url,
    required String fileName,
    required int versionCode,
    String? fallbackUrl,
    String? sha256,
  }) async {
    if (!_isAndroid) return const UpdateDownloadEvent.idle();
    final raw = await _channel.invokeMapMethod<dynamic, dynamic>(
      'startUpdateDownload',
      <String, dynamic>{
        'url': url,
        'fallbackUrl': fallbackUrl,
        'fileName': fileName,
        'versionCode': versionCode,
        'sha256': sha256,
      },
    );
    return raw == null
        ? const UpdateDownloadEvent.idle()
        : UpdateDownloadEvent.fromMap(raw);
  }

  Future<void> cancelBackgroundDownload() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('cancelUpdateDownload');
    } on MissingPluginException {
      return;
    }
  }

  Future<InstalledAppInfo> getAppInfo() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const InstalledAppInfo(
        versionCode: 2026121601,
        versionName: '1.2.7',
        supportedAbis: ['arm64-v8a'],
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getAppInfo');
      if (raw == null) {
        return const InstalledAppInfo(
          versionCode: 3,
          versionName: '1.2.0',
          supportedAbis: ['arm64-v8a'],
        );
      }
      final abisRaw = raw['supportedAbis'] as List<dynamic>? ?? const [];
      return InstalledAppInfo(
        versionCode: (raw['versionCode'] as num?)?.toInt() ?? 2026121601,
        versionName: raw['versionName'] as String? ?? '1.2.7',
        supportedAbis: abisRaw.map((e) => e.toString()).toList(growable: false),
      );
    } on MissingPluginException {
      return const InstalledAppInfo(
        versionCode: 2026121601,
        versionName: '1.2.7',
        supportedAbis: ['arm64-v8a'],
      );
    } on PlatformException {
      return const InstalledAppInfo(
        versionCode: 2026121601,
        versionName: '1.2.7',
        supportedAbis: ['arm64-v8a'],
      );
    }
  }

  Future<bool> canRequestPackageInstalls() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('canRequestPackageInstalls') ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> openUnknownSourcesSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<bool>('openUnknownSourcesSettings');
    } on MissingPluginException {
      return;
    }
  }

  Future<String?> computeFileSha256(String path) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      return await _channel.invokeMethod<String>('computeFileSha256', {
        'path': path,
      });
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> installApk(String path) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await _channel.invokeMethod<bool>('installApk', {'path': path});
  }
}
