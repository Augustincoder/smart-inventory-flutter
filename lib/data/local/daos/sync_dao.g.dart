// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sync_dao.dart';

// ignore_for_file: type=lint
mixin _$SyncDaoMixin on DatabaseAccessor<AppDatabase> {
  $LocalCategoriesTable get localCategories => attachedDatabase.localCategories;
  $LocalProductsTable get localProducts => attachedDatabase.localProducts;
  $SyncOutboxTable get syncOutbox => attachedDatabase.syncOutbox;
  $PendingStockDeltasTable get pendingStockDeltas =>
      attachedDatabase.pendingStockDeltas;
  $LocalSalesTable get localSales => attachedDatabase.localSales;
  $LocalSaleItemsTable get localSaleItems => attachedDatabase.localSaleItems;
  $LocalReturnEventsTable get localReturnEvents =>
      attachedDatabase.localReturnEvents;
  $SyncMetadataTable get syncMetadata => attachedDatabase.syncMetadata;
  SyncDaoManager get managers => SyncDaoManager(this);
}

class SyncDaoManager {
  final _$SyncDaoMixin _db;
  SyncDaoManager(this._db);
  $$LocalCategoriesTableTableManager get localCategories =>
      $$LocalCategoriesTableTableManager(
        _db.attachedDatabase,
        _db.localCategories,
      );
  $$LocalProductsTableTableManager get localProducts =>
      $$LocalProductsTableTableManager(_db.attachedDatabase, _db.localProducts);
  $$SyncOutboxTableTableManager get syncOutbox =>
      $$SyncOutboxTableTableManager(_db.attachedDatabase, _db.syncOutbox);
  $$PendingStockDeltasTableTableManager get pendingStockDeltas =>
      $$PendingStockDeltasTableTableManager(
        _db.attachedDatabase,
        _db.pendingStockDeltas,
      );
  $$LocalSalesTableTableManager get localSales =>
      $$LocalSalesTableTableManager(_db.attachedDatabase, _db.localSales);
  $$LocalSaleItemsTableTableManager get localSaleItems =>
      $$LocalSaleItemsTableTableManager(
        _db.attachedDatabase,
        _db.localSaleItems,
      );
  $$LocalReturnEventsTableTableManager get localReturnEvents =>
      $$LocalReturnEventsTableTableManager(
        _db.attachedDatabase,
        _db.localReturnEvents,
      );
  $$SyncMetadataTableTableManager get syncMetadata =>
      $$SyncMetadataTableTableManager(_db.attachedDatabase, _db.syncMetadata);
}
