import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_inventory_app/core/network/offline_cache.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter();

  bool offline = false;
  Map<String, dynamic> body = <String, dynamic>{'value': 1};

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (offline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'no internet',
      );
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }
}

void main() {
  late SharedPreferences prefs;
  late Dio dio;
  late _FakeAdapter adapter;

  String authToken() {
    final payload = base64Url
        .encode(utf8.encode('{"sub":"user-1"}'))
        .replaceAll('=', '');
    return 'header.$payload.signature';
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
    adapter = _FakeAdapter();
    dio = Dio(BaseOptions(baseUrl: 'https://example.com'));
    dio.httpClientAdapter = adapter;
    dio.interceptors.add(OfflineCacheInterceptor(prefs));
  });

  test('serves the last cached response when the network is down', () async {
    final online = await dio.get<Map<String, dynamic>>(
      '/api/v1/reports/summary',
      queryParameters: const <String, dynamic>{
        'date_from': '2026-01-01',
        'date_to': '2026-01-01',
      },
      options: Options(
        headers: <String, dynamic>{'Authorization': 'Bearer ${authToken()}'},
      ),
    );
    expect(online.data, <String, dynamic>{'value': 1});
    expect(online.extra['offlineCache'], isNull);

    adapter.offline = true;
    // A different date range has no exact cache entry; the endpoint's last
    // successful response is used so the screen is not empty.
    final offline = await dio.get<Map<String, dynamic>>(
      '/api/v1/reports/summary',
      queryParameters: const <String, dynamic>{
        'date_from': '2026-01-02',
        'date_to': '2026-01-02',
      },
      options: Options(
        headers: <String, dynamic>{'Authorization': 'Bearer ${authToken()}'},
      ),
    );
    expect(offline.statusCode, 200);
    expect(offline.data, <String, dynamic>{'value': 1});
    expect(offline.extra['offlineCache'], isTrue);
  });

  test('fresh online data replaces the cache', () async {
    await dio.get<Map<String, dynamic>>(
      '/api/v1/reports/summary',
      options: Options(
        headers: <String, dynamic>{'Authorization': 'Bearer ${authToken()}'},
      ),
    );
    adapter.body = <String, dynamic>{'value': 2};
    final newer = await dio.get<Map<String, dynamic>>(
      '/api/v1/reports/summary',
      options: Options(
        headers: <String, dynamic>{'Authorization': 'Bearer ${authToken()}'},
      ),
    );
    expect(newer.data, <String, dynamic>{'value': 2});
  });

  test('auth endpoints are never served from the offline cache', () async {
    await dio.get<Map<String, dynamic>>(
      '/api/v1/reports/summary',
      options: Options(
        headers: <String, dynamic>{'Authorization': 'Bearer ${authToken()}'},
      ),
    );

    adapter.offline = true;
    expect(
      () => dio.post<Map<String, dynamic>>(
        '/api/v1/auth/login',
        data: <String, dynamic>{'username': 'owner', 'password': 'secret'},
      ),
      throwsA(isA<DioException>()),
    );
  });

  test('cache entries are isolated per JWT subject', () async {
    final ownerToken = authToken();
    await dio.get<Map<String, dynamic>>(
      '/api/v1/debts/customers',
      options: Options(
        headers: <String, dynamic>{'Authorization': 'Bearer $ownerToken'},
      ),
    );

    adapter.offline = true;
    final cashierPayload = base64Url
        .encode(utf8.encode('{"sub":"user-2"}'))
        .replaceAll('=', '');
    expect(
      () => dio.get<Map<String, dynamic>>(
        '/api/v1/debts/customers',
        options: Options(
          headers: <String, dynamic>{
            'Authorization': 'Bearer header.$cashierPayload.signature',
          },
        ),
      ),
      throwsA(isA<DioException>()),
    );
  });
}
