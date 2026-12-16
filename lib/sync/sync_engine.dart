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
import 'sync_state.dart';

final syncEngineProvider = NotifierProvider<SyncEngine, SyncState>(
  SyncEngine.new,
);

/// Single-flight Push-Before-Pull synchronization engine.
class SyncEngine extends Notifier<SyncState> {
  bool _isSyncing = false;
  bool _resyncRequested = false;
  bool _fullSyncRequested = false;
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

  /// Executes Push-before-Pull guarded by a single-flight mutex.
  Future<void> syncNow() async {
    if (_isSyncing) {
      _resyncRequested = true;
      return;
    }

    final auth = ref.read(authControllerProvider);
    if (auth.status != AuthStatus.authenticated || auth.user == null) return;
    final syncUserId = auth.user!.id;
    final syncRole = auth.user!.role;

    _isSyncing = true;
    try {
      final connectivity = ref.read(connectivityWatcherProvider);
      final online = await connectivity.isOnline();
      if (!_isStillSameSession(syncUserId, syncRole)) return;
      if (!online) {
        state = state.copyWith(
          phase: SyncPhase.offline,
          isOnline: false,
          isConnectionUnstable: false,
        );
        return;
      }

      state = state.copyWith(
        phase: SyncPhase.syncing,
        isOnline: true,
        clearError: true,
      );

      final db = ref.read(appDatabaseProvider);
      final syncApi = ref.read(syncApiProvider);
      final deviceId = ref.read(deviceIdProvider);

      // 1. PUSH PHASE (strictly BEFORE PULL, FIFO batches of max 100)
      while (true) {
        final batch = await db.syncDao.getPendingBatch(limit: 100);
        if (!_isStillSameSession(syncUserId, syncRole)) return;
        if (batch.isEmpty) break;

        final events = <SyncPushEventDto>[];
        final corruptIds = <String>[];
        for (final row in batch) {
          try {
            final decoded = jsonDecode(row.payloadJson);
            if (decoded is! Map<String, dynamic>) {
              corruptIds.add(row.eventId);
              continue;
            }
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
            if (!_isStillSameSession(syncUserId, syncRole)) return;
            await db.syncDao.markEventFailed(
              id,
              errorCode: 'LOCAL_PAYLOAD_ERROR',
              errorMessage: 'Lokal hodisa JSON ma\'lumoti buzilgan',
            );
          }
          if (!_isStillSameSession(syncUserId, syncRole)) return;
          if (events.isEmpty) continue;
        }

        final batchIds = events.map((e) => e.eventId).toList(growable: false);

        try {
          final pushResp = await syncApi.push(
            deviceId: deviceId,
            events: events,
          );
          if (!_isStillSameSession(syncUserId, syncRole)) return;
          await db.syncDao.applyPushResults(
            pushResp.results,
            updatedProducts: pushResp.updatedProducts
                .map((p) => p.toCompanion())
                .toList(growable: false),
          );
          if (!_isStillSameSession(syncUserId, syncRole)) return;
          final returnedIds = pushResp.results.map((r) => r.eventId).toSet();
          if (pushResp.results.isEmpty || !batchIds.any(returnedIds.contains)) {
            break;
          }
        } on ApiException catch (e) {
          if (!_isStillSameSession(syncUserId, syncRole)) return;
          if (e.statusCode == 400 || e.statusCode == 422) {
            final quarantined = await _quarantineTerminalBatchError(
              syncApi: syncApi,
              db: db,
              deviceId: deviceId,
              events: events,
              batchError: e,
              syncUserId: syncUserId,
              syncRole: syncRole,
            );
            if (!_isStillSameSession(syncUserId, syncRole)) return;
            if (quarantined) continue;
          }
          await _handlePushFailure(
            e,
            batchIds,
            syncUserId: syncUserId,
            syncRole: syncRole,
          );
          return;
        } on DioException catch (e) {
          if (!_isStillSameSession(syncUserId, syncRole)) return;
          final apiErr = ApiException.fromDioException(e);
          if (apiErr.statusCode == 400 || apiErr.statusCode == 422) {
            final quarantined = await _quarantineTerminalBatchError(
              syncApi: syncApi,
              db: db,
              deviceId: deviceId,
              events: events,
              batchError: apiErr,
              syncUserId: syncUserId,
              syncRole: syncRole,
            );
            if (!_isStillSameSession(syncUserId, syncRole)) return;
            if (quarantined) continue;
          }
          await _handlePushFailure(
            apiErr,
            batchIds,
            syncUserId: syncUserId,
            syncRole: syncRole,
          );
          return;
        }
      }

      // 2. PULL PHASE
      try {
        DateTime? since;
        if (_fullSyncRequested) {
          _fullSyncRequested = false;
          await db.syncDao.clearLastPullCursor();
          if (!_isStillSameSession(syncUserId, syncRole)) return;
          since = null;
        } else {
          final sinceRaw = await db.syncDao.getMeta('last_pull_at');
          if (!_isStillSameSession(syncUserId, syncRole)) return;
          since = sinceRaw == null || sinceRaw.isEmpty
              ? null
              : DateTime.tryParse(sinceRaw)?.toUtc();
        }

        final pullResp = await syncApi.pull(since: since);
        if (!_isStillSameSession(syncUserId, syncRole)) return;
        final nowUtc = DateTime.now().toUtc();

        await db.syncDao.applyPullSnapshot(
          categories: pullResp.categories
              .map((c) => c.toCompanion())
              .toList(growable: false),
          products: pullResp.products
              .map((p) => p.toCompanion())
              .toList(growable: false),
          serverTime: pullResp.serverTime,
          syncedAt: nowUtc,
          isFullSnapshot: since == null,
        );
        if (!_isStillSameSession(syncUserId, syncRole)) return;

        state = state.copyWith(
          phase: SyncPhase.idle,
          isOnline: true,
          isConnectionUnstable: false,
          lastSyncSuccessAt: nowUtc,
          clearError: true,
        );
      } on ApiException catch (e) {
        if (!_isStillSameSession(syncUserId, syncRole)) return;
        final online = await _isDeviceOnline();
        if (!_isStillSameSession(syncUserId, syncRole)) return;
        final isNetworkish = e.code == 'NETWORK_ERROR' || e.code == 'TIMEOUT';
        state = state.copyWith(
          phase: online ? SyncPhase.error : SyncPhase.offline,
          isOnline: online,
          isConnectionUnstable: online && isNetworkish,
          lastErrorMessage: e.message,
        );
      } on DioException catch (e) {
        if (!_isStillSameSession(syncUserId, syncRole)) return;
        final apiErr = ApiException.fromDioException(e);
        final online = await _isDeviceOnline();
        if (!_isStillSameSession(syncUserId, syncRole)) return;
        final isNetworkish =
            apiErr.code == 'NETWORK_ERROR' || apiErr.code == 'TIMEOUT';
        state = state.copyWith(
          phase: online ? SyncPhase.error : SyncPhase.offline,
          isOnline: online,
          isConnectionUnstable: online && isNetworkish,
          lastErrorMessage: apiErr.message,
        );
      }
    } catch (_) {
      if (_isStillSameSession(syncUserId, syncRole)) {
        state = state.copyWith(
          phase: SyncPhase.error,
          lastErrorMessage: 'Sinxronizatsiyada kutilmagan xatolik',
        );
      }
    } finally {
      _isSyncing = false;
      if (_resyncRequested && _isStillSameSession(syncUserId, syncRole)) {
        _resyncRequested = false;
        unawaited(syncNow());
      } else {
        _resyncRequested = false;
      }
    }
  }

  /// Isolates terminal 400/422 payload errors so a single bad event never
  /// deadlocks subsequent valid events or catalog pull.
  Future<bool> _quarantineTerminalBatchError({
    required SyncApi syncApi,
    required AppDatabase db,
    required String deviceId,
    required List<SyncPushEventDto> events,
    required ApiException batchError,
    required String syncUserId,
    required UserRole syncRole,
  }) async {
    if (events.length <= 1) {
      if (!_isStillSameSession(syncUserId, syncRole)) return false;
      await db.syncDao.markEventFailed(
        events.first.eventId,
        errorCode: batchError.code,
        errorMessage: batchError.message,
      );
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
        await db.syncDao.applyPushResults(
          singleResp.results,
          updatedProducts: singleResp.updatedProducts
              .map((p) => p.toCompanion())
              .toList(growable: false),
        );
      } on ApiException catch (singleErr) {
        if (singleErr.statusCode == 400 || singleErr.statusCode == 422) {
          if (!_isStillSameSession(syncUserId, syncRole)) return false;
          await db.syncDao.markEventFailed(
            ev.eventId,
            errorCode: singleErr.code,
            errorMessage: singleErr.message,
          );
        } else {
          return false;
        }
      } on DioException catch (singleDioErr) {
        final mapped = ApiException.fromDioException(singleDioErr);
        if (mapped.statusCode == 400 || mapped.statusCode == 422) {
          if (!_isStillSameSession(syncUserId, syncRole)) return false;
          await db.syncDao.markEventFailed(
            ev.eventId,
            errorCode: mapped.code,
            errorMessage: mapped.message,
          );
        } else {
          return false;
        }
      }
    }
    return true;
  }

  /// Clears incremental cursor and runs a full Push-before-Pull sync.
  Future<void> forceFullSync() async {
    _fullSyncRequested = true;
    await syncNow();
  }

  Future<void> _handlePushFailure(
    ApiException error,
    List<String> batchIds, {
    required String syncUserId,
    required UserRole syncRole,
  }) async {
    if (!_isStillSameSession(syncUserId, syncRole)) return;
    final db = ref.read(appDatabaseProvider);
    if (error.isRetryableNetworkError) {
      await db.syncDao.incrementRetryCounts(batchIds);
      if (!_isStillSameSession(syncUserId, syncRole)) return;
    }
    final online = await _isDeviceOnline();
    if (!_isStillSameSession(syncUserId, syncRole)) return;
    final isNetworkish =
        error.code == 'NETWORK_ERROR' || error.code == 'TIMEOUT';
    state = state.copyWith(
      phase: online ? SyncPhase.error : SyncPhase.offline,
      isOnline: online,
      isConnectionUnstable: online && isNetworkish,
      lastErrorMessage: error.message,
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

  Future<void> deleteFailedEvent(String eventId) async {
    final user = ref.read(authControllerProvider).user;
    if (user?.role != UserRole.owner) return;
    final db = ref.read(appDatabaseProvider);
    await db.syncDao.deleteOutboxEvent(eventId);
  }
}
