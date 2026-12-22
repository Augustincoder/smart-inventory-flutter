// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'cart_dao.dart';

// ignore_for_file: type=lint
mixin _$CartDaoMixin on DatabaseAccessor<AppDatabase> {
  $LocalCartsTable get localCarts => attachedDatabase.localCarts;
  $LocalCartItemsTable get localCartItems => attachedDatabase.localCartItems;
  $LocalProductsTable get localProducts => attachedDatabase.localProducts;
  $PendingStockDeltasTable get pendingStockDeltas =>
      attachedDatabase.pendingStockDeltas;
  CartDaoManager get managers => CartDaoManager(this);
}

class CartDaoManager {
  final _$CartDaoMixin _db;
  CartDaoManager(this._db);
  $$LocalCartsTableTableManager get localCarts =>
      $$LocalCartsTableTableManager(_db.attachedDatabase, _db.localCarts);
  $$LocalCartItemsTableTableManager get localCartItems =>
      $$LocalCartItemsTableTableManager(
        _db.attachedDatabase,
        _db.localCartItems,
      );
  $$LocalProductsTableTableManager get localProducts =>
      $$LocalProductsTableTableManager(_db.attachedDatabase, _db.localProducts);
  $$PendingStockDeltasTableTableManager get pendingStockDeltas =>
      $$PendingStockDeltasTableTableManager(
        _db.attachedDatabase,
        _db.pendingStockDeltas,
      );
}
