import 'package:decimal/decimal.dart';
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

  Future<List<String>> getRecentDebtNotes({int limit = 6}) async {
    final rows =
        await (select(localSales)
              ..where((t) => t.paymentType.equals('debt') & t.note.isNotNull())
              ..orderBy([(t) => OrderingTerm.desc(t.soldAt)])
              ..limit(40))
            .get();
    final seen = <String>{};
    final result = <String>[];
    for (final row in rows) {
      final raw = row.note?.trim();
      if (raw == null || raw.isEmpty) continue;
      final key = raw.toLowerCase();
      if (seen.add(key)) {
        result.add(raw);
        if (result.length >= limit) break;
      }
    }
    return result;
  }

  Future<List<LocalSaleItem>> getSaleItems(String saleId) {
    return (select(localSaleItems)
          ..where((t) => t.saleId.equals(saleId)))
        .get();
  }

  Stream<LocalSale?> watchSaleById(String saleId) {
    return (select(localSales)..where((t) => t.id.equals(saleId)))
        .watchSingleOrNull();
  }

  Stream<List<LocalSaleItem>> watchSaleItems(String saleId) {
    return (select(localSaleItems)..where((t) => t.saleId.equals(saleId)))
        .watch();
  }

  /// Atomically updates `returnedQuantity`, enqueues `'return'` outbox event,
  /// and inserts positive stock deltas.
  Future<void> recordOfflineReturn({
    required String saleId,
    required List<({String saleItemId, Decimal newReturnedQuantity})>
        itemUpdates,
    required SyncOutboxCompanion outboxEvent,
    required List<PendingStockDeltasCompanion> deltas,
  }) async {
    await transaction(() async {
      for (final upd in itemUpdates) {
        await (update(localSaleItems)
              ..where((t) => t.id.equals(upd.saleItemId)))
            .write(
              LocalSaleItemsCompanion(
                returnedQuantity: Value(upd.newReturnedQuantity),
              ),
            );
      }
      await into(syncOutbox).insert(outboxEvent);
      if (deltas.isNotEmpty) {
        await batch((b) {
          b.insertAll(pendingStockDeltas, deltas);
        });
      }
    });
  }

  /// Atomically enqueues a `'write_off'` outbox event and its negative stock delta.
  Future<void> recordOfflineWriteOff({
    required SyncOutboxCompanion outboxEvent,
    required PendingStockDeltasCompanion delta,
  }) async {
    await transaction(() async {
      await into(syncOutbox).insert(outboxEvent);
      await into(pendingStockDeltas).insert(delta);
    });
  }
}
