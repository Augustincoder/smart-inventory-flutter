import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/network/api_exception.dart';
import '../core/utils/device_id.dart';
import '../data/local/app_database.dart';
import '../data/remote/sync_api.dart';
import '../features/auth/domain/user_model.dart';
import '../features/auth/presentation/auth_controller.dart';
import 'connectivity_watcher.dart';
import 'sync_batch_validator.dart';
import 'sync_retry_policy.dart';
import 'sync_state.dart';

final syncEngineProvider = NotifierProvider<SyncEngine, SyncState>(
  SyncEngine.new,
);

/// Single-flight Push-Before-Pull synchronization engine with proper waiter
/// semantics (`SYNC-04`), backoff + jitter (`SYNC-05`), batch integrity
/// validation (`SYNC-06`), and safe full-snapshot pruning (`SYNC-07`).
class SyncEngine extends Notifier<SyncState> {
  bool _isSyncing = false;
  bool _resyncRequested = false;
  bool _fullSyncRequested = false;
  Completer<SyncResult>? _activeSyncCompleter;
  StreamSubscription<({int pending, int failed})>? _outboxSub;
  StreamSubscription<bool>? _connectivitySub;

  @override
  SyncState build() {
    ref.watch(
      authControllerProvider.select((s) => (s.status, s.user?.id, s.user?.role)),
    );
    final db = ref.watch(appDatabaseProvider);
    final connectivity = ref.watch(connectivityWatcherProvider);

    _outboxSub?.cancel();
    _outboxSub = db.syncDao.watchOutboxCounts().listen((counts) {
      state = state.copyWith(
        pendingCount: counts.pending,
        failedCount: counts.failed,
      );
    });

    _connectivitySub?.cancel();
    _connectivitySub = connectivity.onOnlineChanged.listen((online) {
      state = state.copyWith(
        isOnline: online,
        isConnectionUnstable: online ? state.isConnectionUnstable : false,
        phase: online
            ? (state.phase == SyncPhase.offline ? SyncPhase.idle : state.phase)
            : SyncPhase.offline,
      );
      if (online) {
        unawaited(syncNow());
      }
    });

    unawaited(_loadLastSyncTime());

    ref.onDispose(() {
      _outboxSub?.cancel();
      _connectivitySub?.cancel();
    });

    return const SyncState.initial();
  }

  Future<void> _loadLastSyncTime() async {
    final db = ref.read(appDatabaseProvider);
    final raw = await db.syncDao.getMeta('last_sync_success_at');
    if (!ref.mounted) return;
    if (raw != null && raw.isNotEmpty) {
      final parsed = DateTime.tryParse(raw)?.toUtc();
      if (parsed != null) {
        state = state.copyWith(lastSyncSuccessAt: parsed);
      }
    }
  }

  bool _isStillSameSession(String? userId, UserRole? role) {
    if (!ref.mounted) return false;
    final auth = ref.read(authControllerProvider);
    return auth.status == AuthStatus.authenticated &&
        auth.user?.id == userId &&
        auth.user?.role == role;
  }

  /// Requests a sync pass that guarantees a fresh pass executes even if one is
  /// currently in-flight, and waits until it finishes (`SYNC-04`).
  Future<SyncResult> requestSync() => syncNow(forceFollowUp: true);

  /// Waits until no sync pass is currently running (`SYNC-04`).
  Future<SyncResult> waitUntilIdle({Duration? timeout}) async {
    final active = _activeSyncCompleter;
    if (!_isSyncing || active == null) {
      return const SyncResult(outcome: SyncOutcome.completed);
    }
    Future<SyncResult> waitFuture = active.future;
    if (timeout != null) {
      waitFuture = waitFuture.timeout(
        timeout,
        onTimeout: () => const SyncResult(outcome: SyncOutcome.timeout),
      );
    }
    return waitFuture;
  }

  /// Waits until [eventId] is no longer pending in `sync_outbox` (`SYNC-04`).
  Future<EventSyncResult> waitForEvent(
    String eventId, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final db = ref.read(appDatabaseProvider);
    final deadline = DateTime.now().add(timeout);

    while (true) {
      final row = await db.syncDao.getOutboxEvent(eventId);
      if (row == null) {
        return EventSyncResult(
          eventId: eventId,
          status: EventSyncStatus.synced,
        );
      }
      if (row.status == 'failed') {
        return EventSyncResult(
          eventId: eventId,
          status: EventSyncStatus.failed,
          errorCode: row.lastErrorCode,
          errorMessage: row.lastErrorMessage,
        );
      }
      if (DateTime.now().isAfter(deadline)) {
        return EventSyncResult(
          eventId: eventId,
          status: EventSyncStatus.timeout,
        );
      }
      await waitUntilIdle(timeout: const Duration(milliseconds: 500));
      if (DateTime.now().isAfter(deadline)) {
        final finalRow = await db.syncDao.getOutboxEvent(eventId);
        if (finalRow == null) {
          return EventSyncResult(
            eventId: eventId,
            status: EventSyncStatus.synced,
          );
        }
        if (finalRow.status == 'failed') {
          return EventSyncResult(
            eventId: eventId,
            status: EventSyncStatus.failed,
            errorCode: finalRow.lastErrorCode,
            errorMessage: finalRow.lastErrorMessage,
          );
        }
        return EventSyncResult(
          eventId: eventId,
          status: EventSyncStatus.timeout,
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }

  /// Executes Push-before-Pull guarded by a single-flight mutex.
  ///
  /// When a sync is already running:
  /// - If [forceFollowUp] is `false`, returns the active cycle's future so
  ///   concurrent callers truly await completion without triggering duplicates.
  /// - If [forceFollowUp] is `true`, schedules a follow-up cycle and awaits it.
  Future<SyncResult> syncNow({
    bool forceFollowUp = false,
    bool respectBackoff = false,
  }) async {
    if (_isSyncing) {
      if (forceFollowUp) {
        _resyncRequested = true;
      }
      final active = _activeSyncCompleter;
      if (active != null) {
        return active.future;
      }
      return const SyncResult(outcome: SyncOutcome.completed);
    }

    final auth = ref.read(authControllerProvider);
    if (auth.status != AuthStatus.authenticated || auth.user == null) {
      return const SyncResult(outcome: SyncOutcome.sessionChanged);
    }
    final syncUserId = auth.user!.id;
    final syncRole = auth.user!.role;

    final completer = Completer<SyncResult>();
    _activeSyncCompleter = completer;
    _isSyncing = true;

    SyncResult lastResult = const SyncResult(outcome: SyncOutcome.completed);
    var totalPushed = 0;
    var totalFailed = 0;

    try {
      do {
        _resyncRequested = false;
        lastResult = await _runSingleCycle(
          syncUserId: syncUserId,
          syncRole: syncRole,
          respectBackoff: respectBackoff,
          onCounts: (pushed, failed) {
            totalPushed += pushed;
            totalFailed += failed;
          },
        );
        if (lastResult.outcome == SyncOutcome.sessionChanged) {
          break;
        }
      } while (_resyncRequested && _isStillSameSession(syncUserId, syncRole));

      final finalResult = SyncResult(
        outcome: lastResult.outcome,
        errorMessage: lastResult.errorMessage,
        pushedCount: totalPushed,
        failedCount: totalFailed,
      );
      if (!completer.isCompleted) {
        completer.complete(finalResult);
      }
      return finalResult;
    } catch (_) {
      const errResult = SyncResult(
        outcome: SyncOutcome.failed,
        errorMessage: 'Sinxronizatsiyada kutilmagan xatolik',
      );
      if (_isStillSameSession(syncUserId, syncRole)) {
        state = state.copyWith(
          phase: SyncPhase.error,
          lastErrorMessage: errResult.errorMessage,
        );
      }
      if (!completer.isCompleted) {
        completer.complete(errResult);
      }
      return errResult;
    } finally {
      _resyncRequested = false;
      _isSyncing = false;
      _activeSyncCompleter = null;
    }
  }

  Future<SyncResult> _runSingleCycle({
    required String syncUserId,
    required UserRole syncRole,
    required bool respectBackoff,
    required void Function(int pushed, int failed) onCounts,
  }) async {
    final connectivity = ref.read(connectivityWatcherProvider);
    final online = await connectivity.isOnline();
    if (!_isStillSameSession(syncUserId, syncRole)) {
      return const SyncResult(outcome: SyncOutcome.sessionChanged);
    }
    if (!online) {
      state = state.copyWith(
        phase: SyncPhase.offline,
        isOnline: false,
        isConnectionUnstable: false,
      );
      return const SyncResult(outcome: SyncOutcome.offline);
    }

    state = state.copyWith(
      phase: SyncPhase.syncing,
      isOnline: true,
      clearError: true,
    );

    final db = ref.read(appDatabaseProvider);
    final syncApi = ref.read(syncApiProvider);
    final deviceId = ref.read(deviceIdProvider);

    var partialPush = false;
    String? partialMessage;

    // 1. PUSH PHASE (strictly BEFORE PULL, FIFO batches of max 100)
    while (true) {
      final nowUtc = DateTime.now().toUtc();
      final batch = await db.syncDao.getPendingBatch(
        limit: 100,
        nowUtc: nowUtc,
        respectBackoff: respectBackoff,
      );
      if (!_isStillSameSession(syncUserId, syncRole)) {
        return const SyncResult(outcome: SyncOutcome.sessionChanged);
      }
      if (batch.isEmpty) break;

      final events = <SyncPushEventDto>[];
      final retryCountsById = <String, int>{};
      final corruptIds = <String>[];
      for (final row in batch) {
        try {
          final decoded = jsonDecode(row.payloadJson);
          if (decoded is! Map<String, dynamic>) {
            corruptIds.add(row.eventId);
            continue;
          }
          retryCountsById[row.eventId] = row.retryCount;
          events.add(
            SyncPushEventDto(
              eventId: row.eventId,
              eventType: row.eventType,
              occurredAt: row.occurredAt.toUtc(),
              payload: decoded,
            ),
          );
        } catch (_) {
          corruptIds.add(row.eventId);
        }
      }

      if (corruptIds.isNotEmpty) {
        for (final id in corruptIds) {
          if (!_isStillSameSession(syncUserId, syncRole)) {
            return const SyncResult(outcome: SyncOutcome.sessionChanged);
          }
          await db.syncDao.markEventFailed(
            id,
            errorCode: 'LOCAL_PAYLOAD_ERROR',
            errorMessage: 'Lokal hodisa JSON ma\'lumoti buzilgan',
          );
          onCounts(0, 1);
        }
        if (!_isStillSameSession(syncUserId, syncRole)) {
          return const SyncResult(outcome: SyncOutcome.sessionChanged);
        }
        if (events.isEmpty) continue;
      }

      final batchIds = events.map((e) => e.eventId).toList(growable: false);
      final requestedIds = batchIds.toSet();

      try {
        final pushResp = await syncApi.push(
          deviceId: deviceId,
          events: events,
        );
        if (!_isStillSameSession(syncUserId, syncRole)) {
          return const SyncResult(outcome: SyncOutcome.sessionChanged);
        }

        // Validate server response BEFORE mutating local SQLite state (SYNC-06).
        final validation = SyncBatchValidator.validate(
          requestedEventIds: requestedIds,
          results: pushResp.results,
        );

        if (validation.validResults.isNotEmpty ||
            pushResp.updatedProducts.isNotEmpty) {
          await db.syncDao.applyPushResults(
            validation.validResults,
            updatedProducts: pushResp.updatedProducts
                .map((p) => p.toCompanion())
                .toList(growable: false),
          );
          var pushedHere = 0;
          var failedHere = 0;
          for (final r in validation.validResults) {
            if (r.status == 'applied' || r.status == 'duplicate') {
              pushedHere++;
            } else {
              failedHere++;
            }
          }
          onCounts(pushedHere, failedHere);
        }
        if (!_isStillSameSession(syncUserId, syncRole)) {
          return const SyncResult(outcome: SyncOutcome.sessionChanged);
        }

        if (pushResp.results.isEmpty ||
            validation.missingEventIds.isNotEmpty ||
            validation.unknownStatusIds.isNotEmpty) {
          partialPush = true;
          partialMessage = 'Server ayrim hodisalar javobini qaytarmadi';
          final unresolved = <String>{
            ...validation.missingEventIds,
            ...validation.unknownStatusIds,
          }.toList(growable: false);
          if (unresolved.isNotEmpty) {
            final maxRetry = unresolved.fold<int>(
              0,
              (m, id) =>
                  (retryCountsById[id] ?? 0) > m
                      ? (retryCountsById[id] ?? 0)
                      : m,
            );
            final delay = SyncRetryPolicy.computeDelay(
              nextRetryCount: maxRetry + 1,
            );
            await db.syncDao.incrementRetryCounts(
              unresolved,
              nextRetryAt: DateTime.now().toUtc().add(delay),
            );
          }
          break;
        }
      } on ApiException catch (e) {
        if (!_isStillSameSession(syncUserId, syncRole)) {
          return const SyncResult(outcome: SyncOutcome.sessionChanged);
        }
        final kind = SyncRetryPolicy.classify(e);
        if (kind == SyncErrorKind.validation ||
            kind == SyncErrorKind.conflict ||
            kind == SyncErrorKind.forbidden) {
          final quarantined = await _quarantineTerminalBatchError(
            syncApi: syncApi,
            db: db,
            deviceId: deviceId,
            events: events,
            batchError: e,
            syncUserId: syncUserId,
            syncRole: syncRole,
            onCounts: onCounts,
          );
          if (!_isStillSameSession(syncUserId, syncRole)) {
            return const SyncResult(outcome: SyncOutcome.sessionChanged);
          }
          if (quarantined) continue;
        }
        return _handlePushFailure(
          e,
          batchIds,
          retryCountsById: retryCountsById,
          syncUserId: syncUserId,
          syncRole: syncRole,
        );
      } on DioException catch (e) {
        if (!_isStillSameSession(syncUserId, syncRole)) {
          return const SyncResult(outcome: SyncOutcome.sessionChanged);
        }
        final apiErr = ApiException.fromDioException(e);
        final kind = SyncRetryPolicy.classify(apiErr);
        if (kind == SyncErrorKind.validation ||
            kind == SyncErrorKind.conflict ||
            kind == SyncErrorKind.forbidden) {
          final quarantined = await _quarantineTerminalBatchError(
            syncApi: syncApi,
            db: db,
            deviceId: deviceId,
            events: events,
            batchError: apiErr,
            syncUserId: syncUserId,
            syncRole: syncRole,
            onCounts: onCounts,
          );
          if (!_isStillSameSession(syncUserId, syncRole)) {
            return const SyncResult(outcome: SyncOutcome.sessionChanged);
          }
          if (quarantined) continue;
        }
        return _handlePushFailure(
          apiErr,
          batchIds,
          retryCountsById: retryCountsById,
          syncUserId: syncUserId,
          syncRole: syncRole,
        );
      }
    }

    // 2. PULL PHASE
    try {
      DateTime? since;
      if (_fullSyncRequested) {
        _fullSyncRequested = false;
        await db.syncDao.clearLastPullCursor();
        if (!_isStillSameSession(syncUserId, syncRole)) {
          return const SyncResult(outcome: SyncOutcome.sessionChanged);
        }
        since = null;
      } else {
        final sinceRaw = await db.syncDao.getMeta('last_pull_at');
        if (!_isStillSameSession(syncUserId, syncRole)) {
          return const SyncResult(outcome: SyncOutcome.sessionChanged);
        }
        since = sinceRaw == null || sinceRaw.isEmpty
            ? null
            : DateTime.tryParse(sinceRaw)?.toUtc();
      }

      final pullResp = await syncApi.pull(since: since);
      if (!_isStillSameSession(syncUserId, syncRole)) {
        return const SyncResult(outcome: SyncOutcome.sessionChanged);
      }
      final nowUtc = DateTime.now().toUtc();

      // Only prune local products on a verified complete full snapshot (SYNC-07).
      final canPruneFullSnapshot =
          since == null &&
          pullResp.isComplete &&
          (pullResp.expectedProductCount == null ||
              pullResp.expectedProductCount == pullResp.products.length);

      await db.syncDao.applyPullSnapshot(
        categories: pullResp.categories
            .map((c) => c.toCompanion())
            .toList(growable: false),
        products: pullResp.products
            .map((p) => p.toCompanion())
            .toList(growable: false),
        serverTime: pullResp.serverTime,
        syncedAt: nowUtc,
        isFullSnapshot: canPruneFullSnapshot,
      );
      if (!_isStillSameSession(syncUserId, syncRole)) {
        return const SyncResult(outcome: SyncOutcome.sessionChanged);
      }

      state = state.copyWith(
        phase: partialPush ? SyncPhase.error : SyncPhase.idle,
        isOnline: true,
        isConnectionUnstable: false,
        lastSyncSuccessAt: nowUtc,
        lastErrorMessage: partialMessage,
        clearError: !partialPush,
      );
      return SyncResult(
        outcome: partialPush ? SyncOutcome.partial : SyncOutcome.completed,
        errorMessage: partialMessage,
      );
    } on FormatException {
      if (!_isStillSameSession(syncUserId, syncRole)) {
        return const SyncResult(outcome: SyncOutcome.sessionChanged);
      }
      const msg = "Serverdan noto'g'ri katalog javobi keldi";
      state = state.copyWith(
        phase: SyncPhase.error,
        isOnline: true,
        isConnectionUnstable: false,
        lastErrorMessage: msg,
      );
      return const SyncResult(outcome: SyncOutcome.failed, errorMessage: msg);
    } on ApiException catch (e) {
      if (!_isStillSameSession(syncUserId, syncRole)) {
        return const SyncResult(outcome: SyncOutcome.sessionChanged);
      }
      final stillOnline = await _isDeviceOnline();
      if (!_isStillSameSession(syncUserId, syncRole)) {
        return const SyncResult(outcome: SyncOutcome.sessionChanged);
      }
      final isNetworkish = e.code == 'NETWORK_ERROR' || e.code == 'TIMEOUT';
      state = state.copyWith(
        phase: stillOnline ? SyncPhase.error : SyncPhase.offline,
        isOnline: stillOnline,
        isConnectionUnstable: stillOnline && isNetworkish,
        lastErrorMessage: e.message,
      );
      return SyncResult(
        outcome: stillOnline ? SyncOutcome.partial : SyncOutcome.offline,
        errorMessage: e.message,
      );
    } on DioException catch (e) {
      if (!_isStillSameSession(syncUserId, syncRole)) {
        return const SyncResult(outcome: SyncOutcome.sessionChanged);
      }
      final apiErr = ApiException.fromDioException(e);
      final stillOnline = await _isDeviceOnline();
      if (!_isStillSameSession(syncUserId, syncRole)) {
        return const SyncResult(outcome: SyncOutcome.sessionChanged);
      }
      final isNetworkish =
          apiErr.code == 'NETWORK_ERROR' || apiErr.code == 'TIMEOUT';
      state = state.copyWith(
        phase: stillOnline ? SyncPhase.error : SyncPhase.offline,
        isOnline: stillOnline,
        isConnectionUnstable: stillOnline && isNetworkish,
        lastErrorMessage: apiErr.message,
      );
      return SyncResult(
        outcome: stillOnline ? SyncOutcome.partial : SyncOutcome.offline,
        errorMessage: apiErr.message,
      );
    }
  }

  /// Isolates terminal 400/403/409/422 payload errors so a single bad event
  /// never deadlocks subsequent valid events or catalog pull.
  Future<bool> _quarantineTerminalBatchError({
    required SyncApi syncApi,
    required AppDatabase db,
    required String deviceId,
    required List<SyncPushEventDto> events,
    required ApiException batchError,
    required String syncUserId,
    required UserRole syncRole,
    required void Function(int pushed, int failed) onCounts,
  }) async {
    if (events.length <= 1) {
      if (!_isStillSameSession(syncUserId, syncRole)) return false;
      await db.syncDao.markEventFailed(
        events.first.eventId,
        errorCode: batchError.code,
        errorMessage: batchError.message,
      );
      onCounts(0, 1);
      return true;
    }

    for (final ev in events) {
      if (!_isStillSameSession(syncUserId, syncRole)) return false;
      try {
        final singleResp = await syncApi.push(
          deviceId: deviceId,
          events: [ev],
        );
        if (!_isStillSameSession(syncUserId, syncRole)) return false;
        final validation = SyncBatchValidator.validate(
          requestedEventIds: {ev.eventId},
          results: singleResp.results,
        );
        if (validation.validResults.isEmpty) {
          return false;
        }
        await db.syncDao.applyPushResults(
          validation.validResults,
          updatedProducts: singleResp.updatedProducts
              .map((p) => p.toCompanion())
              .toList(growable: false),
        );
        final status = validation.validResults.first.status;
        if (status == 'applied' || status == 'duplicate') {
          onCounts(1, 0);
        } else {
          onCounts(0, 1);
        }
      } on ApiException catch (singleErr) {
        final kind = SyncRetryPolicy.classify(singleErr);
        if (kind == SyncErrorKind.validation ||
            kind == SyncErrorKind.conflict ||
            kind == SyncErrorKind.forbidden) {
          if (!_isStillSameSession(syncUserId, syncRole)) return false;
          await db.syncDao.markEventFailed(
            ev.eventId,
            errorCode: singleErr.code,
            errorMessage: singleErr.message,
          );
          onCounts(0, 1);
        } else {
          return false;
        }
      } on DioException catch (singleDioErr) {
        final mapped = ApiException.fromDioException(singleDioErr);
        final kind = SyncRetryPolicy.classify(mapped);
        if (kind == SyncErrorKind.validation ||
            kind == SyncErrorKind.conflict ||
            kind == SyncErrorKind.forbidden) {
          if (!_isStillSameSession(syncUserId, syncRole)) return false;
          await db.syncDao.markEventFailed(
            ev.eventId,
            errorCode: mapped.code,
            errorMessage: mapped.message,
          );
          onCounts(0, 1);
        } else {
          return false;
        }
      }
    }
    return true;
  }

  /// Clears incremental cursor and runs a full Push-before-Pull sync.
  Future<SyncResult> forceFullSync() async {
    _fullSyncRequested = true;
    return syncNow(forceFollowUp: true);
  }

  Future<SyncResult> _handlePushFailure(
    ApiException error,
    List<String> batchIds, {
    required Map<String, int> retryCountsById,
    required String syncUserId,
    required UserRole syncRole,
  }) async {
    if (!_isStillSameSession(syncUserId, syncRole)) {
      return const SyncResult(outcome: SyncOutcome.sessionChanged);
    }
    final db = ref.read(appDatabaseProvider);
    final kind = SyncRetryPolicy.classify(error);

    if (kind == SyncErrorKind.unauthorized) {
      state = state.copyWith(
        phase: SyncPhase.error,
        isOnline: true,
        isConnectionUnstable: false,
        lastErrorMessage: error.message,
      );
      return SyncResult(
        outcome: SyncOutcome.failed,
        errorMessage: error.message,
      );
    }

    if (error.isRetryableNetworkError) {
      final maxRetry = batchIds.fold<int>(
        0,
        (m, id) =>
            (retryCountsById[id] ?? 0) > m ? (retryCountsById[id] ?? 0) : m,
      );
      final delay = SyncRetryPolicy.computeDelay(
        nextRetryCount: maxRetry + 1,
        retryAfter: error.retryAfter,
      );
      await db.syncDao.incrementRetryCounts(
        batchIds,
        nextRetryAt: DateTime.now().toUtc().add(delay),
      );
      if (!_isStillSameSession(syncUserId, syncRole)) {
        return const SyncResult(outcome: SyncOutcome.sessionChanged);
      }
    }
    final online = await _isDeviceOnline();
    if (!_isStillSameSession(syncUserId, syncRole)) {
      return const SyncResult(outcome: SyncOutcome.sessionChanged);
    }
    final isNetworkish =
        error.code == 'NETWORK_ERROR' || error.code == 'TIMEOUT';
    state = state.copyWith(
      phase: online ? SyncPhase.error : SyncPhase.offline,
      isOnline: online,
      isConnectionUnstable: online && isNetworkish,
      lastErrorMessage: error.message,
    );
    return SyncResult(
      outcome: online ? SyncOutcome.failed : SyncOutcome.offline,
      errorMessage: error.message,
    );
  }

  Future<bool> _isDeviceOnline() async {
    try {
      return await ref.read(connectivityWatcherProvider).isOnline();
    } catch (_) {
      return true;
    }
  }

  Future<void> retryFailedEvent(String eventId) async {
    final db = ref.read(appDatabaseProvider);
    await db.syncDao.retryFailedEvent(eventId);
    unawaited(syncNow());
  }

  Future<void> retryAllFailedEvents() async {
    final db = ref.read(appDatabaseProvider);
    await db.syncDao.requeueAllFailedEvents();
    unawaited(syncNow(forceFollowUp: true));
  }

  Future<void> deleteFailedEvent(String eventId) async {
    final user = ref.read(authControllerProvider).user;
    if (user?.role != UserRole.owner) return;
    final db = ref.read(appDatabaseProvider);
    await db.syncDao.deleteOutboxEvent(eventId);
  }
}
