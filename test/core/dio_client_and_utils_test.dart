import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/network/dio_client.dart';
import 'package:smart_inventory_app/core/network/offline_cache.dart';
import 'package:smart_inventory_app/core/security/token_storage.dart';
import 'package:smart_inventory_app/core/utils/dumb_scale_calc.dart';
import 'package:smart_inventory_app/core/utils/money_input_formatter.dart';
import 'package:smart_inventory_app/features/auth/domain/user_model.dart';

class _InMemoryTokenStorage implements TokenStorage {
  _InMemoryTokenStorage(this._session);

  TokenResponseModel? _session;

  @override
  Future<void> clearAll() async => _session = null;

  @override
  Future<String?> getAccessToken() async => _session?.accessToken;

  @override
  Future<UserModel?> getCachedUser() async => _session?.user;

  @override
  Future<String?> getRefreshToken() async => _session?.refreshToken;

  @override
  Future<void> saveSession(TokenResponseModel session) async =>
      _session = session;
}

class _SequenceAdapter implements HttpClientAdapter {
  _SequenceAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);
}

void main() {
  test(
    'AuthQueuedInterceptor does not deadlock or expire session when retried 401 returns 403',
    () async {
      final now = DateTime.utc(2026, 1, 1);
      final initialSession = TokenResponseModel(
        accessToken: 'expired-access',
        refreshToken: 'valid-refresh',
        tokenType: 'bearer',
        expiresIn: 1800,
        user: UserModel(
          id: 'u1',
          username: 'cashier',
          fullName: 'Ali',
          role: UserRole.cashier,
          isActive: true,
          createdAt: now,
          updatedAt: now,
        ),
      );
      final refreshedSession = TokenResponseModel(
        accessToken: 'fresh-access',
        refreshToken: 'fresh-refresh',
        tokenType: 'bearer',
        expiresIn: 1800,
        user: initialSession.user,
      );

      final storage = _InMemoryTokenStorage(initialSession);
      var sessionExpiredCalls = 0;

      final mainDio = Dio(BaseOptions(baseUrl: 'https://example.com'));
      final retryDio = Dio(BaseOptions(baseUrl: 'https://example.com'));
      final refreshDio = Dio(BaseOptions(baseUrl: 'https://example.com'));

      mainDio.httpClientAdapter = _SequenceAdapter((options) async {
        return ResponseBody.fromString(
          '{"error":{"code":"UNAUTHORIZED","message":"expired"}}',
          401,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });
      retryDio.httpClientAdapter = _SequenceAdapter((options) async {
        return ResponseBody.fromString(
          '{"error":{"code":"FORBIDDEN","message":"owner only"}}',
          403,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });
      refreshDio.httpClientAdapter = _SequenceAdapter((options) async {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'access_token': refreshedSession.accessToken,
            'refresh_token': refreshedSession.refreshToken,
            'token_type': 'bearer',
            'expires_in': 1800,
            'user': refreshedSession.user.toJson(),
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      mainDio.interceptors.add(
        AuthQueuedInterceptor(
          tokenStorage: storage,
          retryDio: retryDio,
          refreshDio: refreshDio,
          onSessionExpired: () => sessionExpiredCalls++,
        ),
      );

      late DioException capturedError;
      try {
        await mainDio
            .get<Map<String, dynamic>>('/api/v1/reports/summary')
            .timeout(const Duration(seconds: 2));
        fail('Expected DioException(403)');
      } on DioException catch (e) {
        capturedError = e;
      }

      expect(capturedError.response?.statusCode, 403);
      expect(sessionExpiredCalls, 0);
      expect(await storage.getAccessToken(), 'fresh-access');
    },
  );

  test(
    'OfflineCacheInterceptor isolates paginated/search queries from _latestKey fallback and clearAll wipes cache',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();

      var offline = false;
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com'));
      dio.httpClientAdapter = _SequenceAdapter((options) async {
        if (offline) {
          throw DioException.connectionError(
            requestOptions: options,
            reason: 'offline',
          );
        }
        return ResponseBody.fromString(
          '{"items":[1,2]}',
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });
      dio.interceptors.add(OfflineCacheInterceptor(prefs));

      final payload = base64Url
          .encode(utf8.encode('{"sub":"owner-1"}'))
          .replaceAll('=', '');
      final headers = <String, dynamic>{
        'Authorization': 'Bearer h.$payload.s',
      };

      await dio.get<Map<String, dynamic>>(
        '/api/v1/sales',
        queryParameters: const {'limit': 50, 'offset': 0},
        options: Options(headers: headers),
      );

      offline = true;
      await expectLater(
        dio.get<Map<String, dynamic>>(
          '/api/v1/sales',
          queryParameters: const {'limit': 50, 'offset': 50},
          options: Options(headers: headers),
        ),
        throwsA(isA<DioException>()),
      );

      await OfflineCacheInterceptor.clearAll(prefs);
      expect(
        prefs.getKeys().where((k) => k.startsWith('offline_http_cache_v1_')),
        isEmpty,
      );
    },
  );

  test('DumbScaleCalc.fromQuantity blocks zero selling_price', () {
    expect(
      () => DumbScaleCalc.fromQuantity(
        quantity: Decimal.parse('1.000'),
        unitPrice: Decimal.zero,
      ),
      throwsA(isA<DumbScaleException>()),
    );
  });

  test('MoneyInputFormatter keeps cursor after 0. when typing leading dot', () {
    final formatter = MoneyInputFormatter();
    final afterDot = formatter.formatEditUpdate(
      const TextEditingValue(text: ''),
      const TextEditingValue(
        text: '.',
        selection: TextSelection.collapsed(offset: 1),
      ),
    );
    expect(afterDot.text, '0.');
    expect(afterDot.selection.baseOffset, 2);

    final afterFive = formatter.formatEditUpdate(
      afterDot,
      const TextEditingValue(
        text: '0.5',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    expect(afterFive.text, '0.5');
    expect(afterFive.selection.baseOffset, 3);
  });
}
