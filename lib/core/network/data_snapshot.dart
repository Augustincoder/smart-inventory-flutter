import 'package:dio/dio.dart';

enum DataSource { remote, localDatabase, cache }

/// Wraps fetched domain data together with its provenance so UI screens can
/// always tell live server responses apart from offline/stale cache (`CACHE-02`).
class DataSnapshot<T> {
  const DataSnapshot({
    required this.data,
    required this.source,
    required this.savedAt,
    this.isStale = false,
  });

  final T data;
  final DataSource source;
  final DateTime savedAt;
  final bool isStale;

  bool get isFromCache => source == DataSource.cache;

  static DataSnapshot<T> fromDioResponse<T>(
    Response<dynamic> response,
    T data,
  ) {
    final fromCache = response.extra['offlineCache'] == true;
    final rawSavedAt = response.extra['offlineCacheSavedAt'];
    final parsedSavedAt = rawSavedAt is String
        ? DateTime.tryParse(rawSavedAt)?.toUtc()
        : null;
    final isStale = response.extra['offlineCacheIsStale'] == true;

    return DataSnapshot<T>(
      data: data,
      source: fromCache ? DataSource.cache : DataSource.remote,
      savedAt: parsedSavedAt ?? DateTime.now().toUtc(),
      isStale: fromCache && isStale,
    );
  }
}
