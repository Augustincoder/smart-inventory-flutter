import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists successful `GET` responses and replays them when the device has no
/// internet connection.
///
/// This keeps dashboards, reports, debt/finance lists and sales history visible
/// (with the data that was last loaded) while offline instead of showing an
/// empty error screen. Fresh data always wins when the network is available.
class OfflineCacheInterceptor extends Interceptor {
  OfflineCacheInterceptor(this._prefs);

  static const String _prefix = 'offline_http_cache_v1_';

  /// Only response JSON is cached; binary/stream responses are skipped.
  static const int _maxEntries = 400;

  final SharedPreferences _prefs;

  /// Clears all cached offline HTTP responses across all accounts.
  static Future<void> clearAll(SharedPreferences prefs) async {
    final keys = prefs
        .getKeys()
        .where((key) => key.startsWith(_prefix))
        .toList(growable: false);
    for (final key in keys) {
      await prefs.remove(key);
    }
  }

  bool _allowsLatestFallback(RequestOptions options) {
    final path = _resolveUri(options)?.path ?? options.path;
    return path == '/api/v1/reports/summary' ||
        path == '/api/v1/reports/shopping-list';
  }

  Future<void> _invalidateScope(RequestOptions options) async {
    final scopePrefix = '$_prefix${_scope(options)}';
    final keys = _prefs
        .getKeys()
        .where((key) => key.startsWith(scopePrefix))
        .toList(growable: false);
    for (final key in keys) {
      await _prefs.remove(key);
    }
  }

  @override
  Future<void> onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) async {
    final method = response.requestOptions.method.toUpperCase();
    final status = response.statusCode ?? 0;
    if (status >= 200 &&
        status < 300 &&
        (method == 'POST' ||
            method == 'PUT' ||
            method == 'PATCH' ||
            method == 'DELETE')) {
      try {
        await _invalidateScope(response.requestOptions);
      } catch (_) {}
    } else if (status == 200 &&
        _isCacheable(response.requestOptions) &&
        response.data != null) {
      try {
        final payload = jsonEncode(<String, dynamic>{
          'saved_at': DateTime.now().toUtc().toIso8601String(),
          'data': response.data,
        });
        await _prefs.setString(_exactKey(response.requestOptions), payload);
        if (_allowsLatestFallback(response.requestOptions)) {
          await _prefs.setString(_latestKey(response.requestOptions), payload);
        }
        await _prune();
      } catch (_) {
        // Caching must never break a successful request.
      }
    }
    handler.next(response);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    if (!_isNetworkFailure(err) || !_isCacheable(err.requestOptions)) {
      handler.next(err);
      return;
    }

    final cached = _readCached(err.requestOptions);
    if (cached == null) {
      handler.next(err);
      return;
    }

    try {
      handler.resolve(
        Response<dynamic>(
          requestOptions: err.requestOptions,
          statusCode: 200,
          statusMessage: 'OK (offline cache)',
          data: cached,
          headers: Headers()..set('x-offline-cache', 'true'),
          extra: <String, dynamic>{
            ...err.requestOptions.extra,
            'offlineCache': true,
          },
        ),
      );
    } catch (_) {
      handler.next(err);
    }
  }

  dynamic _readCached(RequestOptions options) {
    final keys = <String>[
      _exactKey(options),
      if (_allowsLatestFallback(options)) _latestKey(options),
    ];
    for (final key in keys) {
      final raw = _prefs.getString(key);
      if (raw == null || raw.isEmpty) continue;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic> && decoded.containsKey('data')) {
          return decoded['data'];
        }
      } catch (_) {
        // Corrupt entry: ignore and let the original network error surface.
      }
    }
    return null;
  }

  bool _isCacheable(RequestOptions options) {
    if (options.method.toUpperCase() != 'GET') return false;
    if (options.responseType == ResponseType.stream ||
        options.responseType == ResponseType.bytes ||
        options.responseType == ResponseType.plain) {
      return false;
    }
    final path = options.path;
    if (path.contains('/api/v1/auth/') ||
        path.contains('/api/v1/sync/') ||
        path.contains('/api/v1/app/update') ||
        path.contains('/health') ||
        path.contains('/openapi')) {
      return false;
    }
    return path.startsWith('/api/') || path.startsWith('http');
  }

  bool _isNetworkFailure(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.connectionError:
        return true;
      case DioExceptionType.badResponse:
        final status = error.response?.statusCode ?? 0;
        return status == 502 || status == 503 || status == 504;
      case DioExceptionType.unknown:
        return error.response == null;
      case DioExceptionType.cancel:
      case DioExceptionType.badCertificate:
      case DioExceptionType.transformTimeout:
        return false;
    }
  }

  String _exactKey(RequestOptions options) {
    final scope = _scope(options);
    final target = _normalizedTarget(options);
    return '$_prefix$scope:${_encode(target)}';
  }

  String _latestKey(RequestOptions options) {
    final scope = _scope(options);
    final uri = _resolveUri(options);
    final path = uri?.path ?? options.path;
    return '$_prefix${scope}latest:${_encode(path)}';
  }

  /// `sub + baseUrl` keeps entries isolated per user and per backend host, so
  /// a server switch or a token refresh never leaks another account's data.
  String _scope(RequestOptions options) =>
      '${_userScope(options)}@${options.baseUrl}';

  String _normalizedTarget(RequestOptions options) {
    final uri = _resolveUri(options);
    if (uri == null) return options.path;
    final queryKeys = uri.queryParametersAll.keys.toList()..sort();
    final buffer = StringBuffer(uri.path);
    var first = true;
    for (final key in queryKeys) {
      final values = uri.queryParametersAll[key] ?? const <String>[];
      final sortedValues = List<String>.from(values)..sort();
      for (final value in sortedValues) {
        buffer.write(first ? '?' : '&');
        first = false;
        buffer
          ..write(Uri.encodeQueryComponent(key))
          ..write('=')
          ..write(Uri.encodeQueryComponent(value));
      }
    }
    return buffer.toString();
  }

  Uri? _resolveUri(RequestOptions options) {
    try {
      final base = Uri.parse(options.baseUrl);
      final parsed = Uri.parse(options.path);
      final resolved = parsed.hasScheme ? parsed : base.resolveUri(parsed);
      return resolved.replace(
        queryParameters: options.queryParameters.isEmpty
            ? resolved.queryParameters
            : options.queryParameters.map(
                (key, value) => MapEntry(key, value?.toString() ?? ''),
              ),
      );
    } catch (_) {
      return null;
    }
  }

  /// JWT `sub` claim keeps cached owner/cashier data isolated per account,
  /// even when the access token is refreshed (the token string itself rotates).
  String _userScope(RequestOptions options) {
    final header = options.headers['Authorization'];
    if (header is! String || !header.startsWith('Bearer ')) return 'anon';
    final token = header.substring(7);
    final parts = token.split('.');
    if (parts.length < 2) return 'anon';
    try {
      final payload = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic>) {
        final sub = decoded['sub'];
        if (sub is String && sub.isNotEmpty) return sub;
      }
    } catch (_) {}
    return 'anon';
  }

  String _encode(String value) =>
      base64Url.encode(utf8.encode(value)).replaceAll('=', '');

  Future<void> _prune() async {
    final keys = _prefs
        .getKeys()
        .where((key) => key.startsWith(_prefix))
        .toList(growable: false);
    if (keys.length <= _maxEntries) return;

    final entries = <({String key, DateTime savedAt})>[];
    for (final key in keys) {
      final raw = _prefs.getString(key);
      if (raw == null) continue;
      // `saved_at` is the first field of the stored JSON. Reading only the
      // prefix avoids decoding hundreds of potentially large report payloads
      // on the UI isolate just to find the oldest entries.
      final probe = raw.length > 64 ? raw.substring(0, 64) : raw;
      final match = RegExp(r'"saved_at"\s*:\s*"([^"]+)"').firstMatch(probe);
      final savedAt =
          DateTime.tryParse(match?.group(1) ?? '')?.toUtc() ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      entries.add((key: key, savedAt: savedAt));
    }
    entries.sort((a, b) => a.savedAt.compareTo(b.savedAt));
    final removeCount = entries.length - _maxEntries;
    for (var i = 0; i < removeCount; i++) {
      await _prefs.remove(entries[i].key);
    }
  }
}
