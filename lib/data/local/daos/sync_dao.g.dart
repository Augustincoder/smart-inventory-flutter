// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sync_dao.dart';

// ignore_for_file: type=lint
mixin _$SyncDaoMixin on DatabaseAccessor<AppDatabase> {
  $SyncOutboxTable get syncOutbox => attachedDatabase.syncOutbox;
  $PendingStockDeltasTable get pendingStockDeltas =>
      attachedDatabase.pendingStockDeltas;
  $LocalSalesTable get localSales => attachedDatabase.localSales;
  $SyncMetadataTable get syncMetadata => attachedDatabase.syncMetadata;
  SyncDaoManager get managers => SyncDaoManager(this);
}

class SyncDaoManager {
  final _$SyncDaoMixin _db;
  SyncDaoManager(this._db);
  $$SyncOutboxTableTableManager get syncOutbox =>
      $$SyncOutboxTableTableManager(_db.attachedDatabase, _db.syncOutbox);
  $$PendingStockDeltasTableTableManager get pendingStockDeltas =>
      $$PendingStockDeltasTableTableManager(
        _db.attachedDatabase,
        _db.pendingStockDeltas,
      );
  $$LocalSalesTableTableManager get localSales =>
      $$LocalSalesTableTableManager(_db.attachedDatabase, _db.localSales);
  $$SyncMetadataTableTableManager get syncMetadata =>
      $$SyncMetadataTableTableManager(_db.attachedDatabase, _db.syncMetadata);
}
