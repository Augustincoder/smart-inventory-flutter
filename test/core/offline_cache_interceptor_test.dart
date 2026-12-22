import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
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
  late InMemoryHttpCacheStore store;
  late Dio dio;
  late _FakeAdapter adapter;

  String authToken([String sub = 'user-1']) {
    final payload = base64Url
        .encode(utf8.encode('{"sub":"$sub"}'))
        .replaceAll('=', '');
    return 'header.$payload.signature';
  }

  setUp(() {
    store = InMemoryHttpCacheStore();
    adapter = _FakeAdapter();
    dio = Dio(BaseOptions(baseUrl: 'https://example.com'));
    dio.httpClientAdapter = adapter;
    dio.interceptors.add(OfflineCacheInterceptor(store));
  });

  test('serves exact cached response offline and rejects mismatched date range (CACHE-01)', () async {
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
    // Exact date range succeeds with offline cache metadata.
    final exactOffline = await dio.get<Map<String, dynamic>>(
      '/api/v1/reports/summary',
      queryParameters: const <String, dynamic>{
        'date_from': '2026-01-01',
        'date_to': '2026-01-01',
      },
      options: Options(
        headers: <String, dynamic>{'Authorization': 'Bearer ${authToken()}'},
      ),
    );
    expect(exactOffline.statusCode, 200);
    expect(exactOffline.data, <String, dynamic>{'value': 1});
    expect(exactOffline.extra['offlineCache'], isTrue);
    expect(exactOffline.extra['offlineCacheSavedAt'], isA<String>());

    // Different date range MUST NOT receive another period's report (CACHE-01).
    await expectLater(
      dio.get<Map<String, dynamic>>(
        '/api/v1/reports/summary',
        queryParameters: const <String, dynamic>{
          'date_from': '2026-01-02',
          'date_to': '2026-01-02',
        },
        options: Options(
          headers: <String, dynamic>{'Authorization': 'Bearer ${authToken()}'},
        ),
      ),
      throwsA(isA<DioException>()),
    );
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
    await dio.get<Map<String, dynamic>>(
      '/api/v1/debts/customers',
      options: Options(
        headers: <String, dynamic>{
          'Authorization': 'Bearer ${authToken('user-1')}',
        },
      ),
    );

    adapter.offline = true;
    expect(
      () => dio.get<Map<String, dynamic>>(
        '/api/v1/debts/customers',
        options: Options(
          headers: <String, dynamic>{
            'Authorization': 'Bearer ${authToken('user-2')}',
          },
        ),
      ),
      throwsA(isA<DioException>()),
    );
  });
}
