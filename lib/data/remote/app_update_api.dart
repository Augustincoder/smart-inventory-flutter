import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/dio_client.dart';

final appUpdateApiProvider = Provider<AppUpdateApi>((ref) {
  return AppUpdateApi(ref.watch(dioProvider));
});

class AppUpdateCheckDto {
  const AppUpdateCheckDto({
    required this.updateAvailable,
    required this.forceUpdate,
    required this.latestVersionCode,
    required this.latestVersionName,
    required this.minSupportedVersionCode,
    required this.releaseNotes,
    this.downloadUrl,
    this.directDownloadUrl,
    this.sha256,
    this.fileSizeBytes,
  });

  final bool updateAvailable;
  final bool forceUpdate;
  final int latestVersionCode;
  final String latestVersionName;
  final int minSupportedVersionCode;
  final String releaseNotes;
  final String? downloadUrl;
  final String? directDownloadUrl;
  final String? sha256;
  final int? fileSizeBytes;

  factory AppUpdateCheckDto.fromJson(Map<String, dynamic> json) {
    return AppUpdateCheckDto(
      updateAvailable: json['update_available'] as bool? ?? false,
      forceUpdate: json['force_update'] as bool? ?? false,
      latestVersionCode: (json['latest_version_code'] as num?)?.toInt() ?? 1,
      latestVersionName: json['latest_version_name'] as String? ?? '1.0.0',
      minSupportedVersionCode:
          (json['min_supported_version_code'] as num?)?.toInt() ?? 1,
      releaseNotes: json['release_notes'] as String? ?? '',
      downloadUrl: json['download_url'] as String?,
      directDownloadUrl: json['direct_download_url'] as String?,
      sha256: json['sha256'] as String?,
      fileSizeBytes: (json['file_size_bytes'] as num?)?.toInt(),
    );
  }
}

class AppUpdateApi {
  AppUpdateApi(this._dio);

  final Dio _dio;

  Future<AppUpdateCheckDto> checkUpdate({
    required int currentVersionCode,
    required String abi,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/app/update/check',
        queryParameters: <String, dynamic>{
          'current_version_code': currentVersionCode,
          'abi': abi,
        },
      );
      return AppUpdateCheckDto.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> downloadApk({
    required String url,
    required String savePath,
    required void Function(int received, int total) onProgress,
    CancelToken? cancelToken,
  }) async {
    try {
      final resolvedUrl =
          url.startsWith('http://') || url.startsWith('https://')
          ? url
          : '${_dio.options.baseUrl.replaceAll(RegExp(r'/+$'), '')}$url';

      await _dio.download(
        resolvedUrl,
        savePath,
        cancelToken: cancelToken,
        onReceiveProgress: onProgress,
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(minutes: 5),
        ),
      );
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
