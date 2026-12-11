import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/dio_client.dart';
import '../../features/auth/domain/user_model.dart';

final authApiProvider = Provider<AuthApi>((ref) {
  return AuthApi(ref.watch(dioProvider));
});

/// Remote authentication and health-check endpoints.
class AuthApi {
  AuthApi(this._dio);

  final Dio _dio;

  Future<TokenResponseModel> login({
    required String username,
    required String password,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/auth/login',
        data: <String, dynamic>{
          'username': username.trim().toLowerCase(),
          'password': password,
        },
        options: Options(
          extra: const <String, dynamic>{
            AuthQueuedInterceptor.skipAuthExtra: true,
          },
        ),
      );
      return TokenResponseModel.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<UserModel> me() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>('/api/v1/auth/me');
      return UserModel.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<bool> checkHealth() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/health',
        options: Options(
          extra: const <String, dynamic>{
            AuthQueuedInterceptor.skipAuthExtra: true,
          },
        ),
      );
      final data = response.data;
      return response.statusCode == 200 &&
          data != null &&
          data['status'] == 'ok';
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
