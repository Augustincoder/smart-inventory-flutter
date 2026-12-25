import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart';

import '../../../core/utils/decimal_utils.dart';
import '../../remote/sync_api.dart';
import '../app_database.dart';
import '../tables/local_categories.dart';
import '../tables/local_products.dart';
import '../tables/local_return_events.dart';
import '../tables/local_sale_items.dart';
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
    LocalSaleItems,
    LocalReturnEvents,
    SyncMetadata,
  ],
)
class SyncDao extends DatabaseAccessor<AppDatabase> with _$SyncDaoMixin {
  SyncDao(super.db);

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

  /// Atomically inserts an outbox event (with immutable delta snapshot) and its
  /// optimistic stock deltas.
  Future<void> enqueueEventWithDeltas({
    required SyncOutboxCompanion event,
    required List<PendingStockDeltasCompanion> deltas,
  }) async {
    final enrichedEvent = _withDeltaSnapshot(event, deltas);
    await transaction(() async {
      await into(syncOutbox).insert(enrichedEvent);
      if (deltas.isNotEmpty) {
        await batch((b) {
          b.insertAll(pendingStockDeltas, deltas);
        });
      }
    });
  }

  /// Fetches up to [limit] pending events ordered FIFO by `createdAt`.
  /// When [respectBackoff] is true, skips events whose `nextRetryAt` is still
  /// in the future (`SYNC-05`).
  Future<List<SyncOutboxData>> getPendingBatch({
    int limit = 100,
    DateTime? nowUtc,
    bool respectBackoff = false,
  }) {
    final cutoff = (nowUtc ?? DateTime.now()).toUtc();
    return (select(syncOutbox)
          ..where((t) {
            final isPending = t.status.equals('pending');
            if (!respectBackoff) return isPending;
            return isPending &
                (t.nextRetryAt.isNull() |
                    t.nextRetryAt.isSmallerOrEqualValue(cutoff));
          })
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)])
          ..limit(limit))
        .get();
  }

  /// Applies validated `/sync/push` results in a single atomic Drift transaction.
  ///
  /// - `applied`/`duplicate`: clears outbox row, removes deltas whose product is
  ///   already covered by [updatedProducts], and marks remaining deltas as
  ///   `'awaiting_pull'` so stock never reverts to stale `serverStock` if pull
  ///   fails (`SYNC-03`).
  /// - `error`: marks outbox failed, removes active stock deltas (immutable
  ///   `deltasJson` remains on `sync_outbox` for `SYNC-01` retry restoration),
  ///   and rolls back `local_sale_items.returnedQuantity` for pending returns
  ///   (`SYNC-02`).
  Future<void> applyPushResults(
    List<SyncEventResultDto> results, {
    List<LocalProductsCompanion> updatedProducts = const [],
  }) async {
    if (results.isEmpty && updatedProducts.isEmpty) return;
    final updatedProductIds = updatedProducts
        .map((p) => p.id.value)
        .toSet();

    await transaction(() async {
      for (final r in results) {
        if (r.status == 'applied' || r.status == 'duplicate') {
          await (delete(syncOutbox)
                ..where((t) => t.eventId.equals(r.eventId)))
              .go();

          if (updatedProductIds.isEmpty) {
            await (update(pendingStockDeltas)
                  ..where((t) => t.eventId.equals(r.eventId)))
                .write(
                  const PendingStockDeltasCompanion(
                    state: Value('awaiting_pull'),
                  ),
                );
          } else {
            await (delete(pendingStockDeltas)..where(
                  (t) =>
                      t.eventId.equals(r.eventId) &
                      t.productId.isIn(updatedProductIds),
                ))
                .go();
            await (update(pendingStockDeltas)
                  ..where((t) => t.eventId.equals(r.eventId)))
                .write(
                  const PendingStockDeltasCompanion(
                    state: Value('awaiting_pull'),
                  ),
                );
          }

          await (update(localSales)..where((t) => t.id.equals(r.eventId))).write(
            LocalSalesCompanion(
              syncStatus: const Value('synced'),
              warningsJson:
                  r.warnings.isEmpty
                      ? const Value.absent()
                      : Value(jsonEncode(r.warnings)),
            ),
          );
          await (update(localReturnEvents)
                ..where((t) => t.eventId.equals(r.eventId)))
              .write(const LocalReturnEventsCompanion(status: Value('synced')));
        } else {
          await (update(syncOutbox)..where((t) => t.eventId.equals(r.eventId)))
              .write(
                SyncOutboxCompanion(
                  status: const Value('failed'),
                  nextRetryAt: const Value(null),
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
          await _rollbackPendingReturnEvents(r.eventId, nextStatus: 'failed');
        }
      }
      if (updatedProducts.isNotEmpty) {
        await batch((b) {
          b.insertAllOnConflictUpdate(localProducts, updatedProducts);
        });
      }
    });
  }

  Future<void> _rollbackPendingReturnEvents(
    String eventId, {
    required String nextStatus,
    bool deleteRows = false,
  }) async {
    final pendingRows = await (select(localReturnEvents)
          ..where((t) => t.eventId.equals(eventId) & t.status.equals('pending')))
        .get();
    for (final ret in pendingRows) {
      final item = await (select(localSaleItems)
            ..where((t) => t.id.equals(ret.saleItemId)))
          .getSingleOrNull();
      if (item != null) {
        final rolledBack = DecimalUtils.roundQty(
          item.returnedQuantity - ret.quantity,
        );
        final safeQty = rolledBack < Decimal.zero ? Decimal.zero : rolledBack;
        await (update(localSaleItems)
              ..where((t) => t.id.equals(item.id)))
            .write(
              LocalSaleItemsCompanion(returnedQuantity: Value(safeQty)),
            );
      }
    }
    if (deleteRows) {
      await (delete(localReturnEvents)
            ..where((t) => t.eventId.equals(eventId)))
          .go();
    } else if (pendingRows.isNotEmpty) {
      await (update(localReturnEvents)
            ..where((t) => t.eventId.equals(eventId) & t.status.equals('pending')))
          .write(LocalReturnEventsCompanion(status: Value(nextStatus)));
    }
  }

  /// Upserts pulled categories/products, clears `'awaiting_pull'` deltas now
  /// reflected in the server snapshot (`SYNC-03`), and updates sync metadata.
  ///
  /// Uses a SQLite `TEMP TABLE` for full-snapshot pruning so large catalogs
  /// never hit SQLite's bind-parameter limit (`SYNC-07`).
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
        await _pruneMissingIds(
          tableName: 'local_categories',
          keepIds: catIds,
        );
        final prodIds = products.map((p) => p.id.value).toList(growable: false);
        await _pruneMissingIds(
          tableName: 'local_products',
          keepIds: prodIds,
        );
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
      await (delete(pendingStockDeltas)
            ..where((t) => t.state.equals('awaiting_pull')))
          .go();
      await setMeta('last_pull_at', serverTime.toUtc().toIso8601String());
      await setMeta('last_sync_success_at', syncedAt.toUtc().toIso8601String());
    });
  }

  Future<void> _pruneMissingIds({
    required String tableName,
    required List<String> keepIds,
  }) async {
    if (keepIds.isEmpty) {
      await customStatement('DELETE FROM $tableName');
      return;
    }
    await customStatement(
      'CREATE TEMP TABLE IF NOT EXISTS _sync_keep_ids (id TEXT PRIMARY KEY)',
    );
    await customStatement('DELETE FROM _sync_keep_ids');

    const chunkSize = 400;
    for (var i = 0; i < keepIds.length; i += chunkSize) {
      final end = (i + chunkSize < keepIds.length)
          ? i + chunkSize
          : keepIds.length;
      final chunk = keepIds.sublist(i, end);
      final placeholders = List.filled(chunk.length, '(?)').join(', ');
      await customStatement(
        'INSERT OR IGNORE INTO _sync_keep_ids (id) VALUES $placeholders',
        chunk,
      );
    }

    await customStatement(
      'DELETE FROM $tableName WHERE NOT EXISTS ('
      'SELECT 1 FROM _sync_keep_ids k WHERE k.id = $tableName.id'
      ')',
    );
    await customStatement('DELETE FROM _sync_keep_ids');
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

  Future<void> incrementRetryCounts(
    List<String> eventIds, {
    DateTime? nextRetryAt,
  }) async {
    if (eventIds.isEmpty) return;
    await transaction(() async {
      for (final id in eventIds) {
        await incrementRetryCount(id);
        if (nextRetryAt != null) {
          await (update(syncOutbox)..where((t) => t.eventId.equals(id))).write(
            SyncOutboxCompanion(nextRetryAt: Value(nextRetryAt.toUtc())),
          );
        }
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

  /// Re-queues a failed outbox event, restoring its immutable stock deltas
  /// (`SYNC-01`) and re-applying any rolled-back return quantities (`SYNC-02`).
  Future<void> retryFailedEvent(String eventId) async {
    await transaction(() async {
      final row = await getOutboxEvent(eventId);
      if (row == null) return;

      if (row.eventType == 'return') {
        final failedReturns = await (select(localReturnEvents)
              ..where(
                (t) => t.eventId.equals(eventId) & t.status.equals('failed'),
              ))
            .get();
        for (final ret in failedReturns) {
          final item = await (select(localSaleItems)
                ..where((t) => t.id.equals(ret.saleItemId)))
              .getSingleOrNull();
          if (item != null) {
            final reapplied = DecimalUtils.roundQty(
              item.returnedQuantity + ret.quantity,
            );
            if (reapplied > item.quantity) {
              throw StateError(
                'Qaytarish miqdori sotilganidan oshib ketdi: ${item.productNameSnapshot}',
              );
            }
            await (update(localSaleItems)
                  ..where((t) => t.id.equals(item.id)))
                .write(
                  LocalSaleItemsCompanion(returnedQuantity: Value(reapplied)),
                );
          }
        }
        if (failedReturns.isNotEmpty) {
          await (update(localReturnEvents)
                ..where(
                  (t) => t.eventId.equals(eventId) & t.status.equals('failed'),
                ))
              .write(
                const LocalReturnEventsCompanion(status: Value('pending')),
              );
        }
      }

      await (update(syncOutbox)..where((t) => t.eventId.equals(eventId))).write(
        const SyncOutboxCompanion(
          status: Value('pending'),
          retryCount: Value(0),
          nextRetryAt: Value(null),
          lastErrorCode: Value(null),
          lastErrorMessage: Value(null),
        ),
      );

      if (row.eventType == 'sale') {
        await (update(localSales)..where((t) => t.id.equals(eventId))).write(
          const LocalSalesCompanion(syncStatus: Value('pending')),
        );
      }

      // Restore optimistic deltas from immutable snapshot (or payload fallback).
      await (delete(pendingStockDeltas)
            ..where((t) => t.eventId.equals(eventId)))
          .go();
      final restored = _restoreDeltasForEvent(row);
      if (restored.isNotEmpty) {
        await batch((b) {
          b.insertAll(pendingStockDeltas, restored);
        });
      }
    });
  }

  /// Re-queues all failed outbox events so they are picked up by the next push.
  Future<int> requeueAllFailedEvents() async {
    final failedRows = await (select(syncOutbox)
          ..where((t) => t.status.equals('failed')))
        .get();
    var count = 0;
    for (final row in failedRows) {
      await retryFailedEvent(row.eventId);
      count++;
    }
    return count;
  }

  List<PendingStockDeltasCompanion> _restoreDeltasForEvent(SyncOutboxData row) {
    final result = <PendingStockDeltasCompanion>[];
    final rawSnapshot = row.deltasJson;
    if (rawSnapshot != null && rawSnapshot.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawSnapshot);
        if (decoded is List) {
          for (final entry in decoded) {
            if (entry is Map<String, dynamic>) {
              final pid = entry['product_id'] as String?;
              final delta = DecimalUtils.tryParse(entry['delta']?.toString());
              if (pid != null && delta != null && delta != Decimal.zero) {
                result.add(
                  PendingStockDeltasCompanion.insert(
                    eventId: row.eventId,
                    productId: pid,
                    delta: DecimalUtils.roundQty(delta),
                    state: const Value('active'),
                  ),
                );
              }
            }
          }
          if (result.isNotEmpty) return result;
        }
      } catch (_) {
        // Fall through to payload derivation for safety.
      }
    }

    // Legacy fallback when retrying events created before schema v4.
    try {
      final payload = jsonDecode(row.payloadJson);
      if (payload is! Map<String, dynamic>) return result;
      if (row.eventType == 'sale' || row.eventType == 'return') {
        final items = payload['items'];
        if (items is List) {
          final sign = row.eventType == 'sale' ? -Decimal.one : Decimal.one;
          for (final item in items) {
            if (item is Map<String, dynamic>) {
              final pid = item['product_id'] as String?;
              final qty = DecimalUtils.tryParse(item['quantity']?.toString());
              if (pid != null && qty != null && qty > Decimal.zero) {
                result.add(
                  PendingStockDeltasCompanion.insert(
                    eventId: row.eventId,
                    productId: pid,
                    delta: DecimalUtils.roundQty(qty * sign),
                    state: const Value('active'),
                  ),
                );
              }
            }
          }
        }
      } else if (row.eventType == 'write_off') {
        final pid = payload['product_id'] as String?;
        final qty = DecimalUtils.tryParse(payload['quantity']?.toString());
        if (pid != null && qty != null && qty > Decimal.zero) {
          result.add(
            PendingStockDeltasCompanion.insert(
              eventId: row.eventId,
              productId: pid,
              delta: -DecimalUtils.roundQty(qty),
              state: const Value('active'),
            ),
          );
        }
      }
    } catch (_) {
      // Malformed payload cannot produce deltas.
    }
    return result;
  }

  Future<void> deleteOutboxEvent(String eventId) async {
    await transaction(() async {
      final row = await getOutboxEvent(eventId);
      if (row != null && row.eventType == 'return') {
        await _rollbackPendingReturnEvents(
          eventId,
          nextStatus: 'deleted',
          deleteRows: true,
        );
      } else {
        await (delete(localReturnEvents)
              ..where((t) => t.eventId.equals(eventId)))
            .go();
      }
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

  /// Aggregates pending & failed outbox counts in SQLite (`GROUP BY status`)
  /// so badges never load full JSON payloads into Dart memory (`MEM-03`).
  Stream<({int pending, int failed})> watchOutboxCounts() {
    return customSelect(
      'SELECT status, COUNT(*) AS cnt FROM sync_outbox '
      "WHERE status IN ('pending', 'failed') GROUP BY status",
      readsFrom: {syncOutbox},
    ).watch().map((rows) {
      var pending = 0;
      var failed = 0;
      for (final row in rows) {
        final status = row.read<String>('status');
        final count = row.read<int>('cnt');
        if (status == 'pending') {
          pending = count;
        } else if (status == 'failed') {
          failed = count;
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
