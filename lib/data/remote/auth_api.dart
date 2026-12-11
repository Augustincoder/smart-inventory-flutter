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

  Future<List<UserModel>> listUsers() async {
    try {
      final response = await _dio.get<List<dynamic>>('/api/v1/users');
      final raw = response.data ?? const <dynamic>[];
      return raw
          .map((e) => UserModel.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<UserModel> createUser({
    required String username,
    required String fullName,
    required String password,
    UserRole role = UserRole.cashier,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/users',
        data: <String, dynamic>{
          'username': username.trim().toLowerCase(),
          'full_name': fullName.trim(),
          'password': password,
          'role': role.value,
        },
      );
      return UserModel.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<UserModel> updateUser(
    String userId, {
    String? fullName,
    String? password,
    bool? isActive,
    UserRole? role,
  }) async {
    try {
      final body = <String, dynamic>{};
      if (fullName != null) body['full_name'] = fullName.trim();
      if (password != null) body['password'] = password;
      if (isActive != null) body['is_active'] = isActive;
      if (role != null) body['role'] = role.value;

      final response = await _dio.patch<Map<String, dynamic>>(
        '/api/v1/users/$userId',
        data: body,
      );
      return UserModel.fromJson(response.data!);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
