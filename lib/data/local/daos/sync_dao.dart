import 'dart:convert';

import 'package:drift/drift.dart';

import '../../remote/sync_api.dart';
import '../app_database.dart';
import '../tables/local_categories.dart';
import '../tables/local_products.dart';
import '../tables/local_sales.dart';
import '../tables/pending_stock_deltas.dart';
import '../tables/sync_metadata.dart';
import '../tables/sync_outbox.dart';

part 'sync_dao.g.dart';

@DriftAccessor(
  tables: [
    LocalCategories,
    LocalProducts,
    SyncOutbox,
    PendingStockDeltas,
    LocalSales,
    SyncMetadata,
  ],
)
class SyncDao extends DatabaseAccessor<AppDatabase> with _$SyncDaoMixin {
  SyncDao(super.db);

  /// Atomically inserts an outbox event and its optimistic stock deltas.
  Future<void> enqueueEventWithDeltas({
    required SyncOutboxCompanion event,
    required List<PendingStockDeltasCompanion> deltas,
  }) async {
    await transaction(() async {
      await into(syncOutbox).insert(event);
      if (deltas.isNotEmpty) {
        await batch((b) {
          b.insertAll(pendingStockDeltas, deltas);
        });
      }
    });
  }

  /// Fetches up to [limit] pending events ordered FIFO by `createdAt`.
  Future<List<SyncOutboxData>> getPendingBatch({int limit = 100}) {
    return (select(syncOutbox)
          ..where((t) => t.status.equals('pending'))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)])
          ..limit(limit))
        .get();
  }

  /// Applies all `/sync/push` results in a single atomic Drift transaction.
  Future<void> applyPushResults(
    List<SyncEventResultDto> results, {
    List<LocalProductsCompanion> updatedProducts = const [],
  }) async {
    if (results.isEmpty && updatedProducts.isEmpty) return;
    await transaction(() async {
      for (final r in results) {
        if (r.status == 'applied' || r.status == 'duplicate') {
          await (delete(syncOutbox)
                ..where((t) => t.eventId.equals(r.eventId)))
              .go();
          await (delete(pendingStockDeltas)
                ..where((t) => t.eventId.equals(r.eventId)))
              .go();
          await (update(localSales)..where((t) => t.id.equals(r.eventId))).write(
            LocalSalesCompanion(
              syncStatus: const Value('synced'),
              warningsJson:
                  r.warnings.isEmpty
                      ? const Value.absent()
                      : Value(jsonEncode(r.warnings)),
            ),
          );
        } else {
          await (update(syncOutbox)..where((t) => t.eventId.equals(r.eventId)))
              .write(
                SyncOutboxCompanion(
                  status: const Value('failed'),
                  lastErrorCode: Value(r.errorCode),
                  lastErrorMessage: Value(r.errorMessage),
                ),
              );
          await (delete(pendingStockDeltas)
                ..where((t) => t.eventId.equals(r.eventId)))
              .go();
          await (update(localSales)..where((t) => t.id.equals(r.eventId))).write(
            const LocalSalesCompanion(syncStatus: Value('failed')),
          );
        }
      }
      if (updatedProducts.isNotEmpty) {
        await batch((b) {
          b.insertAllOnConflictUpdate(localProducts, updatedProducts);
        });
      }
    });
  }

  /// Upserts pulled categories/products and updates sync metadata in one transaction.
  Future<void> applyPullSnapshot({
    required List<LocalCategoriesCompanion> categories,
    required List<LocalProductsCompanion> products,
    required DateTime serverTime,
    required DateTime syncedAt,
    bool isFullSnapshot = false,
  }) async {
    await transaction(() async {
      if (isFullSnapshot) {
        final catIds = categories.map((c) => c.id.value).toList(growable: false);
        if (catIds.isEmpty) {
          await delete(localCategories).go();
        } else {
          await (delete(localCategories)
                ..where((t) => t.id.isNotIn(catIds)))
              .go();
        }
        final prodIds = products.map((p) => p.id.value).toList(growable: false);
        if (prodIds.isEmpty) {
          await delete(localProducts).go();
        } else {
          await (delete(localProducts)
                ..where((t) => t.id.isNotIn(prodIds)))
              .go();
        }
      }
      if (categories.isNotEmpty) {
        await batch((b) {
          b.insertAllOnConflictUpdate(localCategories, categories);
        });
      }
      if (products.isNotEmpty) {
        await batch((b) {
          b.insertAllOnConflictUpdate(localProducts, products);
        });
      }
      await setMeta('last_pull_at', serverTime.toUtc().toIso8601String());
      await setMeta('last_sync_success_at', syncedAt.toUtc().toIso8601String());
    });
  }

  /// Removes a synced/duplicate event, clears its pending deltas, and marks local sale synced.
  Future<void> markEventSynced(String eventId) async {
    await applyPushResults([
      SyncEventResultDto(
        eventId: eventId,
        status: 'applied',
        warnings: const [],
      ),
    ]);
  }

  /// Marks an event as `failed` and removes its optimistic deltas so UI reflects server state.
  Future<void> markEventFailed(
    String eventId, {
    String? errorCode,
    String? errorMessage,
  }) async {
    await applyPushResults([
      SyncEventResultDto(
        eventId: eventId,
        status: 'error',
        warnings: const [],
        errorCode: errorCode,
        errorMessage: errorMessage,
      ),
    ]);
  }

  Future<void> incrementRetryCount(String eventId) async {
    await customUpdate(
      'UPDATE sync_outbox SET retry_count = retry_count + 1 WHERE event_id = ?',
      variables: [Variable.withString(eventId)],
      updates: {syncOutbox},
      updateKind: UpdateKind.update,
    );
  }

  Future<void> incrementRetryCounts(List<String> eventIds) async {
    if (eventIds.isEmpty) return;
    await transaction(() async {
      for (final id in eventIds) {
        await incrementRetryCount(id);
      }
    });
  }

  /// Streams all outbox events ordered with `failed` first, then FIFO `createdAt`.
  Stream<List<SyncOutboxData>> watchOutboxEvents() {
    return (select(syncOutbox)..orderBy([
          (t) => OrderingTerm.asc(t.status),
          (t) => OrderingTerm.asc(t.createdAt),
        ]))
        .watch();
  }

  Future<void> retryFailedEvent(String eventId) async {
    await transaction(() async {
      final row = await getOutboxEvent(eventId);
      await (update(syncOutbox)..where((t) => t.eventId.equals(eventId))).write(
        const SyncOutboxCompanion(
          status: Value('pending'),
          lastErrorCode: Value(null),
          lastErrorMessage: Value(null),
        ),
      );
      if (row != null && row.eventType == 'sale') {
        await (update(localSales)..where((t) => t.id.equals(eventId))).write(
          const LocalSalesCompanion(syncStatus: Value('pending')),
        );
      }
    });
  }

  Future<void> deleteOutboxEvent(String eventId) async {
    await transaction(() async {
      final row = await getOutboxEvent(eventId);
      await (delete(syncOutbox)..where((t) => t.eventId.equals(eventId))).go();
      await (delete(pendingStockDeltas)
            ..where((t) => t.eventId.equals(eventId)))
          .go();
      if (row != null && row.eventType == 'sale') {
        await (delete(attachedDatabase.localSaleItems)
              ..where((t) => t.saleId.equals(eventId)))
            .go();
        await (delete(localSales)..where((t) => t.id.equals(eventId))).go();
      }
    });
  }

  /// Counts all unsynced events (`pending` + `failed`) for the Logout Guard.
  Future<int> getUnsyncedCount() async {
    final rows =
        await (select(syncOutbox)
              ..where((t) => t.status.isIn(const ['pending', 'failed'])))
            .get();
    return rows.length;
  }

  Stream<({int pending, int failed})> watchOutboxCounts() {
    return select(syncOutbox).watch().map((rows) {
      var pending = 0;
      var failed = 0;
      for (final row in rows) {
        if (row.status == 'pending') {
          pending++;
        } else if (row.status == 'failed') {
          failed++;
        }
      }
      return (pending: pending, failed: failed);
    });
  }

  Future<String?> getMeta(String key) async {
    final row =
        await (select(syncMetadata)..where((t) => t.key.equals(key)))
            .getSingleOrNull();
    return row?.value;
  }

  Future<void> setMeta(String key, String value) async {
    await into(syncMetadata).insertOnConflictUpdate(
      SyncMetadataCompanion(
        key: Value(key),
        value: Value(value),
      ),
    );
  }

  Future<void> clearLastPullCursor() async {
    await (delete(syncMetadata)..where((t) => t.key.equals('last_pull_at'))).go();
  }

  Future<SyncOutboxData?> getOutboxEvent(String eventId) {
    return (select(syncOutbox)..where((t) => t.eventId.equals(eventId)))
        .getSingleOrNull();
  }
}
