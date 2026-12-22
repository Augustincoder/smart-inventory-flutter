import 'package:drift/drift.dart';

@TableIndex(name: 'ix_http_cache_scope_endpoint', columns: {#scopeId, #endpoint})
@TableIndex(name: 'ix_http_cache_last_access', columns: {#lastAccessAt})
class HttpCache extends Table {
  TextColumn get cacheKey => text()();
  TextColumn get scopeId => text()();
  TextColumn get endpoint => text()();
  TextColumn get payload => text()();
  DateTimeColumn get savedAt => dateTime()();
  DateTimeColumn get expiresAt => dateTime().nullable()();
  IntColumn get sizeBytes => integer()();
  DateTimeColumn get lastAccessAt => dateTime()();
  BoolColumn get isStale => boolean().withDefault(const Constant(false))();
  IntColumn get schemaVersion => integer().withDefault(const Constant(1))();

  @override
  Set<Column> get primaryKey => {cacheKey};
}
