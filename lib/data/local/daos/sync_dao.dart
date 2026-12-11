import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/local_sales.dart';
import '../tables/pending_stock_deltas.dart';
import '../tables/sync_metadata.dart';
import '../tables/sync_outbox.dart';

part 'sync_dao.g.dart';

@DriftAccessor(
  tables: [SyncOutbox, PendingStockDeltas, LocalSales, SyncMetadata],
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

  /// Removes a synced/duplicate event, clears its pending deltas, and marks local sale synced.
  Future<void> markEventSynced(String eventId) async {
    await transaction(() async {
      await (delete(syncOutbox)..where((t) => t.eventId.equals(eventId))).go();
      await (delete(pendingStockDeltas)
            ..where((t) => t.eventId.equals(eventId)))
          .go();
      await (update(localSales)..where((t) => t.id.equals(eventId))).write(
        const LocalSalesCompanion(syncStatus: Value('synced')),
      );
    });
  }

  /// Marks an event as `failed` and removes its optimistic deltas so UI reflects server state.
  Future<void> markEventFailed(
    String eventId, {
    String? errorCode,
    String? errorMessage,
  }) async {
    await transaction(() async {
      await (update(syncOutbox)..where((t) => t.eventId.equals(eventId)))
          .write(
            SyncOutboxCompanion(
              status: const Value('failed'),
              lastErrorCode: Value(errorCode),
              lastErrorMessage: Value(errorMessage),
            ),
          );
      await (delete(pendingStockDeltas)
            ..where((t) => t.eventId.equals(eventId)))
          .go();
      await (update(localSales)..where((t) => t.id.equals(eventId))).write(
        const LocalSalesCompanion(syncStatus: Value('failed')),
      );
    });
  }

  Future<void> incrementRetryCount(String eventId) async {
    await customStatement(
      'UPDATE sync_outbox SET retry_count = retry_count + 1 WHERE event_id = ?',
      [eventId],
    );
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
}
