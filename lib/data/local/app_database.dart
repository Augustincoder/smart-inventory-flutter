import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'converters/decimal_converter.dart';
import 'daos/cart_dao.dart';
import 'daos/http_cache_dao.dart';
import 'daos/product_dao.dart';
import 'daos/sales_dao.dart';
import 'daos/sync_dao.dart';
import 'tables/form_drafts.dart';
import 'tables/http_cache.dart';
import 'tables/local_cart_items.dart';
import 'tables/local_carts.dart';
import 'tables/local_categories.dart';
import 'tables/local_products.dart';
import 'tables/local_return_events.dart';
import 'tables/local_sale_items.dart';
import 'tables/local_sale_payments.dart';
import 'tables/local_sales.dart';
import 'tables/pending_stock_deltas.dart';
import 'tables/sync_metadata.dart';
import 'tables/sync_outbox.dart';

part 'app_database.g.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

@DriftDatabase(
  tables: [
    LocalCategories,
    LocalProducts,
    SyncOutbox,
    PendingStockDeltas,
    LocalSales,
    LocalSaleItems,
    LocalSalePayments,
    LocalReturnEvents,
    LocalCarts,
    LocalCartItems,
    SyncMetadata,
    FormDrafts,
    HttpCache,
  ],
  daos: [ProductDao, SyncDao, SalesDao, HttpCacheDao, CartDao],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(formDrafts);
      }
      if (from < 3) {
        await m.addColumn(localSales, localSales.discountAmount);
      }
      if (from < 4) {
        await m.addColumn(syncOutbox, syncOutbox.deltasJson);
        await m.addColumn(syncOutbox, syncOutbox.nextRetryAt);
        await m.addColumn(pendingStockDeltas, pendingStockDeltas.state);
        await m.createTable(localReturnEvents);
      }
      if (from < 5) {
        await m.createTable(httpCache);
      }
      if (from < 6) {
        await m.createTable(localSalePayments);
        await m.createTable(localCarts);
        await m.createTable(localCartItems);
      }
    },
  );

  static QueryExecutor _openConnection() {
    return driftDatabase(name: 'smart_inventory_db');
  }

  /// Wipes all local tables inside a single transaction (used on confirmed logout).
  Future<void> clearAllTables() async {
    await transaction(() async {
      await delete(localReturnEvents).go();
      await delete(localSalePayments).go();
      await delete(localSaleItems).go();
      await delete(localSales).go();
      await delete(localCartItems).go();
      await delete(localCarts).go();
      await delete(pendingStockDeltas).go();
      await delete(syncOutbox).go();
      await delete(localProducts).go();
      await delete(localCategories).go();
      await delete(syncMetadata).go();
      await delete(formDrafts).go();
      await delete(httpCache).go();
    });
  }
}
