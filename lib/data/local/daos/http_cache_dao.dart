import 'dart:convert';

import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/http_cache.dart';

part 'http_cache_dao.g.dart';

@DriftAccessor(tables: [HttpCache])
class HttpCacheDao extends DatabaseAccessor<AppDatabase>
    with _$HttpCacheDaoMixin {
  HttpCacheDao(super.db);

  static const int maxSingleEntryBytes = 2 * 1024 * 1024; // 2 MB
  static const int totalBudgetBytes = 15 * 1024 * 1024; // 15 MB

  Future<void> putEntry({
    required String cacheKey,
    required String scopeId,
    required String endpoint,
    required String payload,
    required DateTime savedAt,
    DateTime? expiresAt,
    int schemaVersion = 1,
    int? maxSingleBytes,
    int? totalBudgetOverride,
  }) async {
    final sizeBytes = utf8.encode(payload).length;
    final singleLimit = maxSingleBytes ?? maxSingleEntryBytes;
    if (sizeBytes > singleLimit) {
      return;
    }
    final budget = totalBudgetOverride ?? totalBudgetBytes;
    final utcSaved = savedAt.toUtc();

    await transaction(() async {
      await into(httpCache).insertOnConflictUpdate(
        HttpCacheCompanion.insert(
          cacheKey: cacheKey,
          scopeId: scopeId,
          endpoint: endpoint,
          payload: payload,
          savedAt: utcSaved,
          expiresAt: Value(expiresAt?.toUtc()),
          sizeBytes: sizeBytes,
          lastAccessAt: utcSaved,
          isStale: const Value(false),
          schemaVersion: Value(schemaVersion),
        ),
      );

      final rows = await customSelect(
        'SELECT COALESCE(SUM(size_bytes), 0) AS total_bytes FROM http_cache',
        readsFrom: {httpCache},
      ).getSingle();
      var totalBytes = rows.read<int>('total_bytes');
      if (totalBytes <= budget) return;

      final candidates =
          await (select(httpCache)
                ..orderBy([(t) => OrderingTerm.asc(t.lastAccessAt)]))
              .get();
      for (final candidate in candidates) {
        if (totalBytes <= budget) break;
        if (candidate.cacheKey == cacheKey) continue;
        await (delete(httpCache)
              ..where((t) => t.cacheKey.equals(candidate.cacheKey)))
            .go();
        totalBytes -= candidate.sizeBytes;
      }
    });
  }

  Future<HttpCacheData?> getEntry(String cacheKey, {DateTime? nowUtc}) async {
    final now = (nowUtc ?? DateTime.now()).toUtc();
    final row = await (select(httpCache)
          ..where((t) => t.cacheKey.equals(cacheKey)))
        .getSingleOrNull();
    if (row == null) return null;

    if (row.expiresAt != null && row.expiresAt!.toUtc().isBefore(now)) {
      await (delete(httpCache)..where((t) => t.cacheKey.equals(cacheKey))).go();
      return null;
    }

    await (update(httpCache)..where((t) => t.cacheKey.equals(cacheKey))).write(
      HttpCacheCompanion(lastAccessAt: Value(now)),
    );
    return row.copyWith(lastAccessAt: now);
  }

  /// Marks cached entries matching any of [endpointPrefixes] inside [scopeId]
  /// as stale without deleting them (`CACHE-04`).
  Future<void> markStaleByEndpoints({
    required String scopeId,
    required List<String> endpointPrefixes,
  }) async {
    if (endpointPrefixes.isEmpty) return;
    await transaction(() async {
      for (final prefix in endpointPrefixes) {
        await customUpdate(
          'UPDATE http_cache SET is_stale = 1 '
          'WHERE scope_id = ? AND (endpoint = ? OR endpoint LIKE ?)',
          variables: [
            Variable.withString(scopeId),
            Variable.withString(prefix),
            Variable.withString('$prefix%'),
          ],
          updates: {httpCache},
          updateKind: UpdateKind.update,
        );
      }
    });
  }

  Future<void> clearScope(String scopeId) async {
    await (delete(httpCache)..where((t) => t.scopeId.equals(scopeId))).go();
  }

  Future<void> clearAll() async {
    await delete(httpCache).go();
  }
}
