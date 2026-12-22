import 'package:dio/dio.dart';

import '../constants/app_strings_uz.dart';
import 'api_exception.dart';

/// Maps network, API, and unexpected errors into concise Uzbek user messages.
abstract final class FailureMapper {
  static String toUserMessage(
    Object error, {
    String fallback = AppStringsUz.unknownError,
  }) {
    if (error is ApiException) {
      return error.message.trim().isNotEmpty ? error.message.trim() : fallback;
    }

    if (error is DioException) {
      final inner = error.error;
      if (inner is ApiException && inner.message.trim().isNotEmpty) {
        return inner.message.trim();
      }

      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.transformTimeout:
          return AppStringsUz.timeoutError;
        case DioExceptionType.connectionError:
          return AppStringsUz.networkError;
        case DioExceptionType.badCertificate:
          return 'Server xavfsizlik sertifikati tasdiqlanmadi.';
        case DioExceptionType.cancel:
          return "So'rov bekor qilindi.";
        case DioExceptionType.badResponse:
          final status = error.response?.statusCode ?? 0;
          if (status == 401) return AppStringsUz.sessionExpiredNotice;
          if (status == 403) return AppStringsUz.ownerOnlyActionError;
          if (status == 404) return "So'ralgan ma'lumot topilmadi.";
          if (status == 409) return "Ma'lumotlar ziddiyati aniqlandi. Yangilab qayta urining.";
          if (status == 422) return "Kiritilgan ma'lumotlarni tekshiring.";
          if (status == 429) return AppStringsUz.rateLimitExceeded;
          if (status >= 500) return 'Serverda vaqtinchalik xatolik yuz berdi.';
          return fallback;
        case DioExceptionType.unknown:
          return AppStringsUz.networkError;
      }
    }

    return fallback;
  }
}
