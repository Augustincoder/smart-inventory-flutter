// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sales_dao.dart';

// ignore_for_file: type=lint
mixin _$SalesDaoMixin on DatabaseAccessor<AppDatabase> {
  $LocalSalesTable get localSales => attachedDatabase.localSales;
  $LocalSaleItemsTable get localSaleItems => attachedDatabase.localSaleItems;
  $LocalSalePaymentsTable get localSalePayments =>
      attachedDatabase.localSalePayments;
  $LocalReturnEventsTable get localReturnEvents =>
      attachedDatabase.localReturnEvents;
  $LocalCartsTable get localCarts => attachedDatabase.localCarts;
  $LocalCartItemsTable get localCartItems => attachedDatabase.localCartItems;
  $FormDraftsTable get formDrafts => attachedDatabase.formDrafts;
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
  $$LocalSalePaymentsTableTableManager get localSalePayments =>
      $$LocalSalePaymentsTableTableManager(
        _db.attachedDatabase,
        _db.localSalePayments,
      );
  $$LocalReturnEventsTableTableManager get localReturnEvents =>
      $$LocalReturnEventsTableTableManager(
        _db.attachedDatabase,
        _db.localReturnEvents,
      );
  $$LocalCartsTableTableManager get localCarts =>
      $$LocalCartsTableTableManager(_db.attachedDatabase, _db.localCarts);
  $$LocalCartItemsTableTableManager get localCartItems =>
      $$LocalCartItemsTableTableManager(
        _db.attachedDatabase,
        _db.localCartItems,
      );
  $$FormDraftsTableTableManager get formDrafts =>
      $$FormDraftsTableTableManager(_db.attachedDatabase, _db.formDrafts);
  $$SyncOutboxTableTableManager get syncOutbox =>
      $$SyncOutboxTableTableManager(_db.attachedDatabase, _db.syncOutbox);
  $$PendingStockDeltasTableTableManager get pendingStockDeltas =>
      $$PendingStockDeltasTableTableManager(
        _db.attachedDatabase,
        _db.pendingStockDeltas,
      );
}
