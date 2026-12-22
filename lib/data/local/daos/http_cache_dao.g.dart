// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'http_cache_dao.dart';

// ignore_for_file: type=lint
mixin _$HttpCacheDaoMixin on DatabaseAccessor<AppDatabase> {
  $HttpCacheTable get httpCache => attachedDatabase.httpCache;
  HttpCacheDaoManager get managers => HttpCacheDaoManager(this);
}

class HttpCacheDaoManager {
  final _$HttpCacheDaoMixin _db;
  HttpCacheDaoManager(this._db);
  $$HttpCacheTableTableManager get httpCache =>
      $$HttpCacheTableTableManager(_db.attachedDatabase, _db.httpCache);
}
