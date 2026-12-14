import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  static const MethodChannel _channel = MethodChannel('uz.smartinventory.app/updater');

  Future<InstalledAppInfo> getAppInfo() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const InstalledAppInfo(
        versionCode: 2026121401,
        versionName: '1.2.4',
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
        versionCode: (raw['versionCode'] as num?)?.toInt() ?? 2026121401,
        versionName: raw['versionName'] as String? ?? '1.2.4',
        supportedAbis: abisRaw.map((e) => e.toString()).toList(growable: false),
      );
    } on MissingPluginException {
      return const InstalledAppInfo(
        versionCode: 2026121401,
        versionName: '1.2.4',
        supportedAbis: ['arm64-v8a'],
      );
    }
  }

  Future<bool> canRequestPackageInstalls() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('canRequestPackageInstalls') ?? false;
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
      return await _channel.invokeMethod<String>('computeFileSha256', {'path': path});
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> installApk(String path) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await _channel.invokeMethod<bool>('installApk', {'path': path});
  }
}
