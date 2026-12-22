import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/local/app_database.dart';
import '../../data/local/daos/http_cache_dao.dart';

class CachedHttpEntry {
  const CachedHttpEntry({
    required this.payload,
    required this.savedAt,
    this.isStale = false,
  });

  final String payload;
  final DateTime savedAt;
  final bool isStale;
}

abstract interface class HttpCacheStore {
  Future<void> put({
    required String cacheKey,
    required String scopeId,
    required String endpoint,
    required String payload,
    required DateTime savedAt,
    DateTime? expiresAt,
    int schemaVersion = 1,
  });

  Future<CachedHttpEntry?> get(String cacheKey, {DateTime? nowUtc});

  Future<void> markStaleByEndpoints({
    required String scopeId,
    required List<String> endpointPrefixes,
  });

  Future<void> clearScope(String scopeId);

  Future<void> clearAll();
}

/// Drift SQLite-backed HTTP cache store (`CACHE-03`).
class DriftHttpCacheStore implements HttpCacheStore {
  DriftHttpCacheStore(this._db);

  final AppDatabase _db;

  @override
  Future<void> put({
    required String cacheKey,
    required String scopeId,
    required String endpoint,
    required String payload,
    required DateTime savedAt,
    DateTime? expiresAt,
    int schemaVersion = 1,
  }) {
    return _db.httpCacheDao.putEntry(
      cacheKey: cacheKey,
      scopeId: scopeId,
      endpoint: endpoint,
      payload: payload,
      savedAt: savedAt,
      expiresAt: expiresAt,
      schemaVersion: schemaVersion,
    );
  }

  @override
  Future<CachedHttpEntry?> get(String cacheKey, {DateTime? nowUtc}) async {
    final row = await _db.httpCacheDao.getEntry(cacheKey, nowUtc: nowUtc);
    if (row == null) return null;
    return CachedHttpEntry(
      payload: row.payload,
      savedAt: row.savedAt.toUtc(),
      isStale: row.isStale,
    );
  }

  @override
  Future<void> markStaleByEndpoints({
    required String scopeId,
    required List<String> endpointPrefixes,
  }) {
    return _db.httpCacheDao.markStaleByEndpoints(
      scopeId: scopeId,
      endpointPrefixes: endpointPrefixes,
    );
  }

  @override
  Future<void> clearScope(String scopeId) =>
      _db.httpCacheDao.clearScope(scopeId);

  @override
  Future<void> clearAll() => _db.httpCacheDao.clearAll();
}

/// Lightweight in-memory LRU cache store for isolated unit tests.
class InMemoryHttpCacheStore implements HttpCacheStore {
  InMemoryHttpCacheStore({
    this.maxSingleBytes = HttpCacheDao.maxSingleEntryBytes,
    this.totalBudgetBytes = HttpCacheDao.totalBudgetBytes,
  });

  final int maxSingleBytes;
  final int totalBudgetBytes;
  final Map<
    String,
    ({
      String scopeId,
      String endpoint,
      String payload,
      DateTime savedAt,
      DateTime? expiresAt,
      int sizeBytes,
      DateTime lastAccessAt,
      bool isStale,
    })
  >
  _entries = {};

  @override
  Future<void> put({
    required String cacheKey,
    required String scopeId,
    required String endpoint,
    required String payload,
    required DateTime savedAt,
    DateTime? expiresAt,
    int schemaVersion = 1,
  }) async {
    final sizeBytes = utf8.encode(payload).length;
    if (sizeBytes > maxSingleBytes) return;
    final utcSaved = savedAt.toUtc();
    _entries[cacheKey] = (
      scopeId: scopeId,
      endpoint: endpoint,
      payload: payload,
      savedAt: utcSaved,
      expiresAt: expiresAt?.toUtc(),
      sizeBytes: sizeBytes,
      lastAccessAt: utcSaved,
      isStale: false,
    );

    var totalBytes = _entries.values.fold<int>(0, (s, e) => s + e.sizeBytes);
    if (totalBytes <= totalBudgetBytes) return;
    final sorted = _entries.entries.toList()
      ..sort((a, b) => a.value.lastAccessAt.compareTo(b.value.lastAccessAt));
    for (final entry in sorted) {
      if (totalBytes <= totalBudgetBytes) break;
      if (entry.key == cacheKey) continue;
      totalBytes -= entry.value.sizeBytes;
      _entries.remove(entry.key);
    }
  }

  @override
  Future<CachedHttpEntry?> get(String cacheKey, {DateTime? nowUtc}) async {
    final now = (nowUtc ?? DateTime.now()).toUtc();
    final entry = _entries[cacheKey];
    if (entry == null) return null;
    if (entry.expiresAt != null && entry.expiresAt!.isBefore(now)) {
      _entries.remove(cacheKey);
      return null;
    }
    _entries[cacheKey] = (
      scopeId: entry.scopeId,
      endpoint: entry.endpoint,
      payload: entry.payload,
      savedAt: entry.savedAt,
      expiresAt: entry.expiresAt,
      sizeBytes: entry.sizeBytes,
      lastAccessAt: now,
      isStale: entry.isStale,
    );
    return CachedHttpEntry(
      payload: entry.payload,
      savedAt: entry.savedAt,
      isStale: entry.isStale,
    );
  }

  @override
  Future<void> markStaleByEndpoints({
    required String scopeId,
    required List<String> endpointPrefixes,
  }) async {
    for (final key in _entries.keys.toList(growable: false)) {
      final entry = _entries[key]!;
      if (entry.scopeId != scopeId) continue;
      final matches = endpointPrefixes.any(
        (prefix) =>
            entry.endpoint == prefix || entry.endpoint.startsWith(prefix),
      );
      if (matches) {
        _entries[key] = (
          scopeId: entry.scopeId,
          endpoint: entry.endpoint,
          payload: entry.payload,
          savedAt: entry.savedAt,
          expiresAt: entry.expiresAt,
          sizeBytes: entry.sizeBytes,
          lastAccessAt: entry.lastAccessAt,
          isStale: true,
        );
      }
    }
  }

  @override
  Future<void> clearScope(String scopeId) async {
    _entries.removeWhere((_, v) => v.scopeId == scopeId);
  }

  @override
  Future<void> clearAll() async => _entries.clear();
}

/// Persists successful `GET` responses in SQLite (`http_cache`) and replays
/// **exact** cache matches when the network is unavailable.
///
/// Phase 3 invariants:
/// - `CACHE-01`: No cross-period/cross-filter `_latestKey` fallback.
/// - `CACHE-02`: Stamps `offlineCache`, `offlineCacheSavedAt`, and
///   `offlineCacheIsStale` on replayed responses.
/// - `CACHE-03`: Stored in Drift `http_cache` (bounded LRU), not SharedPreferences.
/// - `CACHE-04`: Mutations mark only affected endpoints stale instead of wiping
///   the entire account cache.
class OfflineCacheInterceptor extends Interceptor {
  OfflineCacheInterceptor(this._store);

  factory OfflineCacheInterceptor.withDatabase(AppDatabase db) =>
      OfflineCacheInterceptor(DriftHttpCacheStore(db));

  static const String legacyPrefix = 'offline_http_cache_v1_';

  final HttpCacheStore _store;

  /// Clears legacy SharedPreferences HTTP cache entries left over from older versions.
  static Future<void> clearLegacyPrefs(SharedPreferences prefs) async {
    final keys = prefs
        .getKeys()
        .where((key) => key.startsWith(legacyPrefix))
        .toList(growable: false);
    for (final key in keys) {
      await prefs.remove(key);
    }
  }

  /// Alias retained for callers that wipe legacy SharedPreferences cache.
  static Future<void> clearAll(SharedPreferences prefs) =>
      clearLegacyPrefs(prefs);

  /// Maps a mutating endpoint path to the cached GET endpoint prefixes that
  /// should be marked stale (`CACHE-04`).
  static List<String> affectedEndpointsForMutation(String path) {
    if (path.startsWith('/api/v1/sync/push') ||
        path.startsWith('/api/v1/sales')) {
      return const <String>[
        '/api/v1/sales',
        '/api/v1/reports/summary',
        '/api/v1/reports/shopping-list',
        '/api/v1/debts',
        '/api/v1/inventory',
        '/api/v1/finance/closures',
      ];
    }
    if (path.startsWith('/api/v1/finance')) {
      return const <String>[
        '/api/v1/finance',
        '/api/v1/reports/summary',
      ];
    }
    if (path.startsWith('/api/v1/debts')) {
      return const <String>[
        '/api/v1/debts',
        '/api/v1/reports/summary',
        '/api/v1/finance/closures',
      ];
    }
    if (path.startsWith('/api/v1/inventory') ||
        path.startsWith('/api/v1/products') ||
        path.startsWith('/api/v1/categories')) {
      return const <String>[
        '/api/v1/inventory',
        '/api/v1/reports/summary',
        '/api/v1/reports/shopping-list',
      ];
    }
    if (path.startsWith('/api/v1/users')) {
      return const <String>['/api/v1/users'];
    }
    return const <String>['/api/v1/reports/summary'];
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
        final path = _resolveUri(response.requestOptions)?.path ??
            response.requestOptions.path;
        final prefixes = affectedEndpointsForMutation(path);
        await _store.markStaleByEndpoints(
          scopeId: _scope(response.requestOptions),
          endpointPrefixes: prefixes,
        );
      } catch (_) {}
    } else if (status == 200 &&
        _isCacheable(response.requestOptions) &&
        response.data != null) {
      try {
        final nowUtc = DateTime.now().toUtc();
        final encoded = jsonEncode(response.data);
        final uri = _resolveUri(response.requestOptions);
        final endpoint = uri?.path ?? response.requestOptions.path;
        await _store.put(
          cacheKey: _exactKey(response.requestOptions),
          scopeId: _scope(response.requestOptions),
          endpoint: endpoint,
          payload: encoded,
          savedAt: nowUtc,
        );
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

    final entry = await _store.get(_exactKey(err.requestOptions));
    if (entry == null) {
      handler.next(err);
      return;
    }

    try {
      final decoded = jsonDecode(entry.payload);
      final savedAtIso = entry.savedAt.toUtc().toIso8601String();
      handler.resolve(
        Response<dynamic>(
          requestOptions: err.requestOptions,
          statusCode: 200,
          statusMessage: 'OK (offline cache)',
          data: decoded,
          headers: Headers()
            ..set('x-offline-cache', 'true')
            ..set('x-offline-cache-saved-at', savedAtIso)
            ..set('x-offline-cache-stale', entry.isStale.toString()),
          extra: <String, dynamic>{
            ...err.requestOptions.extra,
            'offlineCache': true,
            'offlineCacheSavedAt': savedAtIso,
            'offlineCacheIsStale': entry.isStale,
          },
        ),
      );
    } catch (_) {
      handler.next(err);
    }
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
    return '$scope:${_encode(target)}';
  }

  /// `sub + baseUrl` keeps entries isolated per user and per backend host.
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
}
