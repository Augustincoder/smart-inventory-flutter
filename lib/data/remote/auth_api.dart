import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/dio_client.dart';
import '../../features/auth/domain/user_model.dart';

final authApiProvider = Provider<AuthApi>((ref) {
  return AuthApi(ref.watch(dioProvider));
});

class UserUpdateResult {
  const UserUpdateResult({required this.user, this.refreshedSession});

  final UserModel user;
  final TokenResponseModel? refreshedSession;
}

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

  /// Checks `/health` on a candidate [baseUrl] WITHOUT mutating the active
  /// server configuration (`SEC-01`).
  Future<bool> checkHealthAtUrl(String baseUrl) async {
    final probeDio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 8),
        headers: const <String, String>{'Accept': 'application/json'},
      ),
    );
    try {
      final response = await probeDio.get<Map<String, dynamic>>('/health');
      final data = response.data;
      return response.statusCode == 200 &&
          data != null &&
          data['status'] == 'ok';
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    } finally {
      probeDio.close();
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

  Future<UserUpdateResult> updateUser(
    String userId, {
    String? username,
    String? fullName,
    String? password,
    String? currentPassword,
    bool? isActive,
    UserRole? role,
  }) async {
    try {
      final body = <String, dynamic>{};
      if (username != null) body['username'] = username.trim().toLowerCase();
      if (fullName != null) body['full_name'] = fullName.trim();
      if (password != null) body['password'] = password;
      if (currentPassword != null) body['current_password'] = currentPassword;
      if (isActive != null) body['is_active'] = isActive;
      if (role != null) body['role'] = role.value;

      final response = await _dio.patch<Map<String, dynamic>>(
        '/api/v1/users/$userId',
        data: body,
      );
      final data = response.data!;
      final user = UserModel.fromJson(data);
      final accessToken = data['access_token'] as String?;
      final refreshToken = data['refresh_token'] as String?;
      TokenResponseModel? refreshedSession;
      if (accessToken != null &&
          accessToken.isNotEmpty &&
          refreshToken != null &&
          refreshToken.isNotEmpty) {
        refreshedSession = TokenResponseModel(
          accessToken: accessToken,
          refreshToken: refreshToken,
          tokenType: (data['token_type'] as String?) ?? 'bearer',
          expiresIn: (data['expires_in'] as num?)?.toInt() ?? 1800,
          user: user,
        );
      }
      return UserUpdateResult(user: user, refreshedSession: refreshedSession);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
