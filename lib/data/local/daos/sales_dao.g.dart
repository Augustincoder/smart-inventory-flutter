// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sales_dao.dart';

// ignore_for_file: type=lint
mixin _$SalesDaoMixin on DatabaseAccessor<AppDatabase> {
  $LocalSalesTable get localSales => attachedDatabase.localSales;
  $LocalSaleItemsTable get localSaleItems => attachedDatabase.localSaleItems;
  $SyncOutboxTable get syncOutbox => attachedDatabase.syncOutbox;
  $PendingStockDeltasTable get pendingStockDeltas =>
      attachedDatabase.pendingStockDeltas;
  SalesDaoManager get managers => SalesDaoManager(this);
}

class SalesDaoManager {
  final _$SalesDaoMixin _db;
  SalesDaoManager(this._db);
  $$LocalSalesTableTableManager get localSales =>
      $$LocalSalesTableTableManager(_db.attachedDatabase, _db.localSales);
  $$LocalSaleItemsTableTableManager get localSaleItems =>
      $$LocalSaleItemsTableTableManager(
        _db.attachedDatabase,
        _db.localSaleItems,
      );
  $$SyncOutboxTableTableManager get syncOutbox =>
      $$SyncOutboxTableTableManager(_db.attachedDatabase, _db.syncOutbox);
  $$PendingStockDeltasTableTableManager get pendingStockDeltas =>
      $$PendingStockDeltasTableTableManager(
        _db.attachedDatabase,
        _db.pendingStockDeltas,
      );
}
