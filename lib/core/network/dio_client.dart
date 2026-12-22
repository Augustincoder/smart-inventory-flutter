import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../data/local/app_database.dart';
import '../../features/auth/domain/user_model.dart';
import '../config/app_config.dart';
import '../security/token_storage.dart';
import 'offline_cache.dart';

/// Callback invoked when refresh token fails or user becomes inactive.
final sessionExpiredCallbackProvider = Provider<VoidCallback>((ref) {
  return () {};
});

final dioProvider = Provider<Dio>((ref) {
  final baseUrl = ref.watch(apiBaseUrlProvider);
  final tokenStorage = ref.watch(tokenStorageProvider);
  final db = ref.watch(appDatabaseProvider);

  final dio = Dio(
    BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: AppConfig.connectTimeout,
      receiveTimeout: AppConfig.receiveTimeout,
      sendTimeout: AppConfig.sendTimeout,
      headers: const <String, String>{
        'Content-Type': 'application/json; charset=utf-8',
        'Accept': 'application/json',
      },
    ),
  );

  final refreshDio = Dio(
    BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: AppConfig.connectTimeout,
      receiveTimeout: AppConfig.receiveTimeout,
      sendTimeout: AppConfig.sendTimeout,
      headers: const <String, String>{
        'Content-Type': 'application/json; charset=utf-8',
        'Accept': 'application/json',
      },
    ),
  );

  // Separate Dio without AuthQueuedInterceptor so replaying a 401 request
  // never re-enters _errorQueue and deadlocks QueuedInterceptor.
  final retryDio = Dio(
    BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: AppConfig.connectTimeout,
      receiveTimeout: AppConfig.receiveTimeout,
      sendTimeout: AppConfig.sendTimeout,
      headers: const <String, String>{
        'Content-Type': 'application/json; charset=utf-8',
        'Accept': 'application/json',
      },
    ),
  );
  retryDio.interceptors.add(OfflineCacheInterceptor.withDatabase(db));

  dio.interceptors.add(
    AuthQueuedInterceptor(
      tokenStorage: tokenStorage,
      retryDio: retryDio,
      refreshDio: refreshDio,
      onSessionExpired: () => ref.read(sessionExpiredCallbackProvider)(),
    ),
  );

  // Offline-first reads: successful GETs are persisted in Drift `http_cache` and
  // replayed only on exact cache match when the network fails.
  dio.interceptors.add(OfflineCacheInterceptor.withDatabase(db));

  ref.onDispose(() {
    dio.close();
    refreshDio.close();
    retryDio.close();
  });

  return dio;
});

/// Attaches `Authorization` + `X-Request-ID` and queues concurrent requests
/// during a single-flight `401` token refresh.
class AuthQueuedInterceptor extends QueuedInterceptor {
  AuthQueuedInterceptor({
    required this._tokenStorage,
    required this._retryDio,
    required this._refreshDio,
    required this._onSessionExpired,
  });

  static const String skipAuthExtra = 'skipAuth';
  static const String retryDataFactoryExtra = 'retryDataFactory';
  static const String _retriedExtra = 'retried';

  final TokenStorage _tokenStorage;
  final Dio _retryDio;
  final Dio _refreshDio;
  final VoidCallback _onSessionExpired;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    options.headers['X-Request-ID'] ??= const Uuid().v4();

    final skipAuth = options.extra[skipAuthExtra] == true;
    if (!skipAuth) {
      final token = await _tokenStorage.getAccessToken();
      if (token != null && token.isNotEmpty) {
        options.headers['Authorization'] = 'Bearer $token';
      }
    }

    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    final statusCode = err.response?.statusCode;
    final skipAuth = options.extra[skipAuthExtra] == true;
    final alreadyRetried = options.extra[_retriedExtra] == true;

    if (statusCode != 401 || skipAuth || alreadyRetried) {
      handler.next(err);
      return;
    }

    final currentToken = await _tokenStorage.getAccessToken();
    final usedHeader = options.headers['Authorization'] as String?;
    final usedToken = usedHeader != null && usedHeader.startsWith('Bearer ')
        ? usedHeader.substring(7)
        : null;

    // Another queued request already refreshed the token: retry with the fresh one.
    if (currentToken != null &&
        currentToken.isNotEmpty &&
        currentToken != usedToken) {
      try {
        final response = await _retryRequest(options, currentToken);
        handler.resolve(response);
        return;
      } on DioException catch (retryErr) {
        handler.next(retryErr);
        return;
      }
    }

    final refreshToken = await _tokenStorage.getRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) {
      await _tokenStorage.clearAll();
      _onSessionExpired();
      handler.next(err);
      return;
    }

    final TokenResponseModel session;
    try {
      final refreshResponse = await _refreshDio.post<Map<String, dynamic>>(
        '/api/v1/auth/refresh',
        data: <String, dynamic>{'refresh_token': refreshToken},
        options: Options(
          headers: <String, String>{'X-Request-ID': const Uuid().v4()},
        ),
      );

      final body = refreshResponse.data;
      if (body == null) {
        await _tokenStorage.clearAll();
        _onSessionExpired();
        handler.next(err);
        return;
      }

      session = TokenResponseModel.fromJson(body);
      await _tokenStorage.saveSession(session);
    } on DioException catch (refreshErr) {
      final refreshStatus = refreshErr.response?.statusCode;
      if (refreshStatus == 401 || refreshStatus == 403) {
        await _tokenStorage.clearAll();
        _onSessionExpired();
      }
      handler.next(err);
      return;
    } catch (_) {
      handler.next(err);
      return;
    }

    try {
      final retriedResponse = await _retryRequest(options, session.accessToken);
      handler.resolve(retriedResponse);
    } on DioException catch (retryErr) {
      handler.next(retryErr);
    } catch (_) {
      handler.next(err);
    }
  }

  Future<Response<dynamic>> _retryRequest(
    RequestOptions options,
    String accessToken,
  ) async {
    final headers = Map<String, dynamic>.from(options.headers)
      ..['Authorization'] = 'Bearer $accessToken';
    final extra = Map<String, dynamic>.from(options.extra)
      ..[_retriedExtra] = true;
    final retryFactory = options.extra[retryDataFactoryExtra];
    final freshData =
        retryFactory is FutureOr<dynamic> Function()
            ? await retryFactory()
            : options.data;

    return _retryDio.fetch<dynamic>(
      options.copyWith(headers: headers, extra: extra, data: freshData),
    );
  }
}
