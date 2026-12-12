import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'converters/decimal_converter.dart';
import 'daos/product_dao.dart';
import 'daos/sales_dao.dart';
import 'daos/sync_dao.dart';
import 'tables/form_drafts.dart';
import 'tables/local_categories.dart';
import 'tables/local_products.dart';
import 'tables/local_sale_items.dart';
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
    SyncMetadata,
    FormDrafts,
  ],
  daos: [ProductDao, SyncDao, SalesDao],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(formDrafts);
      }
    },
  );

  static QueryExecutor _openConnection() {
    return driftDatabase(name: 'smart_inventory_db');
  }

  /// Wipes all local tables inside a single transaction (used on confirmed logout).
  Future<void> clearAllTables() async {
    await transaction(() async {
      await delete(localSaleItems).go();
      await delete(localSales).go();
      await delete(pendingStockDeltas).go();
      await delete(syncOutbox).go();
      await delete(localProducts).go();
      await delete(localCategories).go();
      await delete(syncMetadata).go();
      await delete(formDrafts).go();
    });
  }
}
