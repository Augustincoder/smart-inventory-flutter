import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/local_sale_items.dart';
import '../tables/local_sales.dart';
import '../tables/pending_stock_deltas.dart';
import '../tables/sync_outbox.dart';

part 'sales_dao.g.dart';

@DriftAccessor(
  tables: [LocalSales, LocalSaleItems, SyncOutbox, PendingStockDeltas],
)
class SalesDao extends DatabaseAccessor<AppDatabase> with _$SalesDaoMixin {
  SalesDao(super.db);

  /// Atomically records an offline sale into `local_sales`, `local_sale_items`,
  /// `sync_outbox`, and `pending_stock_deltas` in a single Drift transaction.
  Future<void> recordOfflineSale({
    required LocalSalesCompanion sale,
    required List<LocalSaleItemsCompanion> items,
    required SyncOutboxCompanion outboxEvent,
    required List<PendingStockDeltasCompanion> deltas,
  }) async {
    await transaction(() async {
      await into(localSales).insert(sale);
      if (items.isNotEmpty) {
        await batch((b) {
          b.insertAll(localSaleItems, items);
        });
      }
      await into(syncOutbox).insert(outboxEvent);
      if (deltas.isNotEmpty) {
        await batch((b) {
          b.insertAll(pendingStockDeltas, deltas);
        });
      }
    });
  }

  Stream<List<LocalSale>> watchRecentSales({int limit = 100}) {
    return (select(localSales)
          ..orderBy([(t) => OrderingTerm.desc(t.soldAt)])
          ..limit(limit))
        .watch();
  }

  Future<List<LocalSaleItem>> getSaleItems(String saleId) {
    return (select(localSaleItems)
          ..where((t) => t.saleId.equals(saleId)))
        .get();
  }
}
