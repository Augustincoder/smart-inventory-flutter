import 'package:dio/dio.dart';

import '../constants/app_strings_uz.dart';

/// Unified application exception mapped from FastAPI `{"error": {code, message, details}}`.
class ApiException implements Exception {
  const ApiException({
    required this.code,
    required this.message,
    this.statusCode,
    this.details,
  });

  final int? statusCode;
  final String code;
  final String message;
  final dynamic details;

  bool get isRetryableNetworkError =>
      code == 'NETWORK_ERROR' ||
      code == 'TIMEOUT' ||
      (statusCode != null && statusCode! >= 500);

  factory ApiException.fromDioException(DioException error) {
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout) {
      return const ApiException(
        code: 'TIMEOUT',
        message: AppStringsUz.timeoutError,
      );
    }

    if (error.type == DioExceptionType.connectionError) {
      return const ApiException(
        code: 'NETWORK_ERROR',
        message: AppStringsUz.networkError,
      );
    }

    final response = error.response;
    if (response == null) {
      return const ApiException(
        code: 'NETWORK_ERROR',
        message: AppStringsUz.networkError,
      );
    }

    final statusCode = response.statusCode;
    final data = response.data;
    String code = 'HTTP_${statusCode ?? 0}';
    String serverMessage = AppStringsUz.unknownError;
    dynamic details;

    if (data is Map<String, dynamic> && data['error'] is Map<String, dynamic>) {
      final errMap = data['error'] as Map<String, dynamic>;
      code = (errMap['code'] as String?) ?? code;
      serverMessage = (errMap['message'] as String?) ?? serverMessage;
      details = errMap['details'];
    }

    final localizedMessage = switch (code) {
      'INVALID_CREDENTIALS' || 'UNAUTHORIZED' when statusCode == 401 =>
        AppStringsUz.invalidCredentials,
      'USER_INACTIVE' => AppStringsUz.userInactive,
      'RATE_LIMIT_EXCEEDED' => AppStringsUz.rateLimitExceeded,
      _ => serverMessage,
    };

    return ApiException(
      statusCode: statusCode,
      code: code,
      message: localizedMessage,
      details: details,
    );
  }

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}
