import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart';

import '../../../core/utils/decimal_utils.dart';
import '../app_database.dart';
import '../tables/form_drafts.dart';
import '../tables/local_cart_items.dart';
import '../tables/local_carts.dart';
import '../tables/local_return_events.dart';
import '../tables/local_sale_items.dart';
import '../tables/local_sale_payments.dart';
import '../tables/local_sales.dart';
import '../tables/pending_stock_deltas.dart';
import '../tables/sync_outbox.dart';

part 'sales_dao.g.dart';

class SalesReturnValidationException implements Exception {
  const SalesReturnValidationException(this.message);

  final String message;

  @override
  String toString() => 'SalesReturnValidationException: $message';
}

class LocalSaleWithStatus {
  const LocalSaleWithStatus({
    required this.sale,
    required this.itemCount,
    required this.isReturned,
    required this.hasPartialReturn,
  });

  final LocalSale sale;
  final int itemCount;
  final bool isReturned;
  final bool hasPartialReturn;
}

class PendingDebtSummary {
  const PendingDebtSummary({
    required this.count,
    required this.totalAmount,
    required this.amountByCustomerId,
  });

  static final empty = PendingDebtSummary(
    count: 0,
    totalAmount: Decimal.zero,
    amountByCustomerId: const <String, Decimal>{},
  );

  final int count;
  final Decimal totalAmount;
  final Map<String, Decimal> amountByCustomerId;
}

@DriftAccessor(
  tables: [
    LocalSales,
    LocalSaleItems,
    LocalSalePayments,
    LocalReturnEvents,
    LocalCarts,
    LocalCartItems,
    FormDrafts,
    SyncOutbox,
    PendingStockDeltas,
  ],
)
class SalesDao extends DatabaseAccessor<AppDatabase> with _$SalesDaoMixin {
  SalesDao(super.db);

  SyncOutboxCompanion _withDeltaSnapshot(
    SyncOutboxCompanion event,
    List<PendingStockDeltasCompanion> deltas,
  ) {
    if (event.deltasJson.present || deltas.isEmpty) {
      return event;
    }
    final encoded = jsonEncode(
      deltas
          .map(
            (d) => <String, dynamic>{
              'product_id': d.productId.value,
              'delta': DecimalUtils.toApiQtyString(d.delta.value),
            },
          )
          .toList(growable: false),
    );
    return event.copyWith(deltasJson: Value(encoded));
  }

  /// Atomically records an offline sale into `local_sales`, `local_sale_items`,
  /// optional `local_sale_payments`, `sync_outbox`, and `pending_stock_deltas`
  /// in a single Drift transaction, optionally clearing the completed cart and
  /// checkout draft (`FIN-02`, `POS-01`, `POS-02`).
  Future<void> recordOfflineSale({
    required LocalSalesCompanion sale,
    required List<LocalSaleItemsCompanion> items,
    required SyncOutboxCompanion outboxEvent,
    required List<PendingStockDeltasCompanion> deltas,
    List<LocalSalePaymentsCompanion> payments =
        const <LocalSalePaymentsCompanion>[],
    String? completedCartId,
    String? checkoutDraftKey,
  }) async {
    if (payments.isNotEmpty) {
      var paymentSum = Decimal.zero;
      for (final p in payments) {
        final amt = DecimalUtils.roundMoney(p.amount.value);
        if (amt <= Decimal.zero) {
          throw ArgumentError('Payment amount must be positive');
        }
        paymentSum += amt;
      }
      if (DecimalUtils.roundMoney(paymentSum) !=
          DecimalUtils.roundMoney(sale.totalAmount.value)) {
        throw ArgumentError(
          'Sum of payments must equal sale totalAmount',
        );
      }
    }

    final enrichedEvent = _withDeltaSnapshot(outboxEvent, deltas);
    await transaction(() async {
      await into(localSales).insert(sale);
      if (items.isNotEmpty) {
        await batch((b) {
          b.insertAll(localSaleItems, items);
        });
      }
      if (payments.isNotEmpty) {
        await batch((b) {
          b.insertAll(localSalePayments, payments);
        });
      }
      await into(syncOutbox).insert(enrichedEvent);
      if (deltas.isNotEmpty) {
        await batch((b) {
          b.insertAll(pendingStockDeltas, deltas);
        });
      }
      if (completedCartId != null) {
        await (delete(localCartItems)
              ..where((t) => t.cartId.equals(completedCartId)))
            .go();
        await (delete(localCarts)
              ..where((t) => t.id.equals(completedCartId)))
            .go();
      }
      if (checkoutDraftKey != null) {
        await (delete(formDrafts)
              ..where((t) => t.draftKey.equals(checkoutDraftKey)))
            .go();
      }
    });
  }

  Future<List<LocalSalePayment>> getSalePayments(String saleId) {
    return (select(localSalePayments)
          ..where((t) => t.saleId.equals(saleId))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
  }

  Stream<List<LocalSale>> watchRecentSales({int limit = 100}) {
    return (select(localSales)
          ..orderBy([(t) => OrderingTerm.desc(t.soldAt)])
          ..limit(limit))
        .watch();
  }

  /// Watches recent local sales enriched with return status computed from
  /// `local_sale_items` so offline history mirrors server return flags.
  Stream<List<LocalSaleWithStatus>> watchRecentSalesWithStatus({
    int limit = 200,
  }) {
    final salesQuery = select(localSales)
      ..orderBy([(t) => OrderingTerm.desc(t.soldAt)])
      ..limit(limit);

    return salesQuery.watch().asyncMap((sales) async {
      if (sales.isEmpty) return const <LocalSaleWithStatus>[];
      final saleIds = sales.map((s) => s.id).toList(growable: false);
      final allItems = await (select(localSaleItems)
            ..where((t) => t.saleId.isIn(saleIds)))
          .get();

      final bySale = <String, List<LocalSaleItem>>{};
      for (final item in allItems) {
        bySale.putIfAbsent(item.saleId, () => <LocalSaleItem>[]).add(item);
      }

      return sales.map((sale) {
        final items = bySale[sale.id] ?? const <LocalSaleItem>[];
        final itemCount = items.length;
        final hasAnyReturn = items.any(
          (i) => i.returnedQuantity > Decimal.zero,
        );
        final isReturned =
            itemCount > 0 && items.every((i) => i.returnedQuantity >= i.quantity);
        return LocalSaleWithStatus(
          sale: sale,
          itemCount: itemCount,
          isReturned: isReturned,
          hasPartialReturn: !isReturned && hasAnyReturn,
        );
      }).toList(growable: false);
    });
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

  /// Watches unsynced offline debt sales so DebtLedgerScreen can show pending
  /// amounts that have not yet reached the server balance (`DEBT-07`).
  Stream<PendingDebtSummary> watchPendingDebtSummary() {
    final query = select(syncOutbox)
      ..where(
        (t) => t.eventType.equals('sale') & t.status.equals('synced').not(),
      );
    return query.watch().asyncMap((events) async {
      if (events.isEmpty) return PendingDebtSummary.empty;
      final eventIds = events.map((e) => e.eventId).toList(growable: false);
      final sales = await (select(localSales)
            ..where((t) => t.id.isIn(eventIds)))
          .get();
      final totalById = <String, Decimal>{
        for (final s in sales) s.id: s.totalAmount,
      };

      var count = 0;
      var total = Decimal.zero;
      final byCustomer = <String, Decimal>{};

      for (final evt in events) {
        try {
          final decoded = jsonDecode(evt.payloadJson);
          if (decoded is! Map) continue;
          if (decoded['payment_type'] != 'debt') continue;
          final amount = totalById[evt.eventId];
          if (amount == null || amount <= Decimal.zero) continue;
          count++;
          total += amount;
          final customerId = decoded['debt_customer_id'];
          if (customerId is String && customerId.isNotEmpty) {
            byCustomer[customerId] =
                (byCustomer[customerId] ?? Decimal.zero) + amount;
          }
        } catch (_) {}
      }

      if (count == 0) return PendingDebtSummary.empty;
      return PendingDebtSummary(
        count: count,
        totalAmount: DecimalUtils.roundMoney(total),
        amountByCustomerId: byCustomer,
      );
    });
  }

  Stream<LocalSale?> watchSaleById(String saleId) {
    return (select(localSales)..where((t) => t.id.equals(saleId)))
        .watchSingleOrNull();
  }

  Stream<List<LocalSaleItem>> watchSaleItems(String saleId) {
    return (select(localSaleItems)..where((t) => t.saleId.equals(saleId)))
        .watch();
  }

  /// Atomically updates `returnedQuantity`, records `local_return_events`,
  /// enqueues `'return'` outbox event with delta snapshot, and inserts
  /// positive stock deltas.
  Future<void> recordOfflineReturn({
    required String saleId,
    required List<({String saleItemId, Decimal newReturnedQuantity})>
        itemUpdates,
    required SyncOutboxCompanion outboxEvent,
    required List<PendingStockDeltasCompanion> deltas,
  }) async {
    final enrichedEvent = _withDeltaSnapshot(outboxEvent, deltas);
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
      await into(syncOutbox).insert(enrichedEvent);
      if (deltas.isNotEmpty) {
        await batch((b) {
          b.insertAll(pendingStockDeltas, deltas);
        });
      }
    });
  }

  /// Validates return bounds INSIDE the SQLite transaction to prevent stale
  /// reads / concurrent double-returns (`SYNC-02`), records `local_return_events`
  /// for exact rollback/retry, enqueues `'return'` outbox event with immutable
  /// `deltasJson`, and inserts positive stock deltas.
  Future<void> recordOfflineReturnValidated({
    required String saleId,
    required String eventId,
    required List<({String saleItemId, Decimal quantity})> requestedLines,
    required String? finalNote,
    required DateTime occurredAt,
  }) async {
    await transaction(() async {
      final existingItems = await (select(localSaleItems)
            ..where((t) => t.saleId.equals(saleId)))
          .get();
      final itemsById = <String, LocalSaleItem>{
        for (final item in existingItems) item.id: item,
      };

      final updates = <({String saleItemId, Decimal newReturnedQuantity})>[];
      final returnEventRows = <LocalReturnEventsCompanion>[];
      final payloadItems = <Map<String, dynamic>>[];
      final deltaByProduct = <String, Decimal>{};

      for (final line in requestedLines) {
        final qty = DecimalUtils.roundQty(line.quantity);
        if (qty <= Decimal.zero) {
          throw const SalesReturnValidationException(
            'Miqdor 0 dan katta bo\'lsin',
          );
        }

        final existing = itemsById[line.saleItemId];
        if (existing == null) {
          throw const SalesReturnValidationException('Chek satri topilmadi');
        }

        final newReturned = DecimalUtils.roundQty(
          existing.returnedQuantity + qty,
        );
        if (newReturned > existing.quantity) {
          throw const SalesReturnValidationException(
            'Qaytariladigan miqdor sotilganidan ko\'p',
          );
        }

        // Update map so duplicate saleItemId entries in the same call accumulate safely.
        itemsById[existing.id] = existing.copyWith(
          returnedQuantity: newReturned,
        );

        updates.add((
          saleItemId: existing.id,
          newReturnedQuantity: newReturned,
        ));
        returnEventRows.add(
          LocalReturnEventsCompanion.insert(
            eventId: eventId,
            saleId: saleId,
            saleItemId: existing.id,
            productId: existing.productId,
            quantity: qty,
            status: const Value('pending'),
            createdAt: occurredAt,
          ),
        );
        payloadItems.add(<String, dynamic>{
          'product_id': existing.productId,
          'quantity': DecimalUtils.toApiQtyString(qty),
        });
        deltaByProduct[existing.productId] =
            (deltaByProduct[existing.productId] ?? Decimal.zero) + qty;
      }

      for (final upd in updates) {
        await (update(localSaleItems)
              ..where((t) => t.id.equals(upd.saleItemId)))
            .write(
              LocalSaleItemsCompanion(
                returnedQuantity: Value(upd.newReturnedQuantity),
              ),
            );
      }

      if (returnEventRows.isNotEmpty) {
        await batch((b) {
          b.insertAll(localReturnEvents, returnEventRows);
        });
      }

      final deltas = deltaByProduct.entries
          .map(
            (entry) => PendingStockDeltasCompanion.insert(
              eventId: eventId,
              productId: entry.key,
              delta: DecimalUtils.roundQty(entry.value),
            ),
          )
          .toList(growable: false);

      final payload = <String, dynamic>{
        'sale_id': saleId,
        'note': finalNote,
        'items': payloadItems,
      };

      final outboxEvent = _withDeltaSnapshot(
        SyncOutboxCompanion.insert(
          eventId: eventId,
          eventType: 'return',
          payloadJson: jsonEncode(payload),
          occurredAt: occurredAt,
          createdAt: occurredAt,
        ),
        deltas,
      );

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
    final enrichedEvent = _withDeltaSnapshot(outboxEvent, [delta]);
    await transaction(() async {
      await into(syncOutbox).insert(enrichedEvent);
      await into(pendingStockDeltas).insert(delta);
    });
  }
}
