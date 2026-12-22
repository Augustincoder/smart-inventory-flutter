enum SyncPhase { idle, syncing, offline, error }

enum SyncOutcome {
  completed,
  offline,
  partial,
  failed,
  sessionChanged,
  timeout,
}

class SyncResult {
  const SyncResult({
    required this.outcome,
    this.errorMessage,
    this.pushedCount = 0,
    this.failedCount = 0,
  });

  final SyncOutcome outcome;
  final String? errorMessage;
  final int pushedCount;
  final int failedCount;

  bool get isCompleted => outcome == SyncOutcome.completed;
}

enum EventSyncStatus { synced, failed, pending, notFound, timeout }

class EventSyncResult {
  const EventSyncResult({
    required this.eventId,
    required this.status,
    this.errorCode,
    this.errorMessage,
  });

  final String eventId;
  final EventSyncStatus status;
  final String? errorCode;
  final String? errorMessage;
}

class SyncState {
  const SyncState({
    required this.phase,
    required this.isOnline,
    this.pendingCount = 0,
    this.failedCount = 0,
    this.isConnectionUnstable = false,
    this.lastSyncSuccessAt,
    this.lastErrorMessage,
  });

  const SyncState.initial() : this(phase: SyncPhase.idle, isOnline: true);

  final SyncPhase phase;
  final bool isOnline;
  final int pendingCount;
  final int failedCount;

  /// The device reports a connection, but requests keep failing with network
  /// errors/timeouts. Shown with the amber "unstable" treatment.
  final bool isConnectionUnstable;
  final DateTime? lastSyncSuccessAt;
  final String? lastErrorMessage;

  int get totalUnsynced => pendingCount + failedCount;

  SyncState copyWith({
    SyncPhase? phase,
    bool? isOnline,
    int? pendingCount,
    int? failedCount,
    bool? isConnectionUnstable,
    DateTime? lastSyncSuccessAt,
    String? lastErrorMessage,
    bool clearError = false,
  }) {
    return SyncState(
      phase: phase ?? this.phase,
      isOnline: isOnline ?? this.isOnline,
      pendingCount: pendingCount ?? this.pendingCount,
      failedCount: failedCount ?? this.failedCount,
      isConnectionUnstable: isConnectionUnstable ?? this.isConnectionUnstable,
      lastSyncSuccessAt: lastSyncSuccessAt ?? this.lastSyncSuccessAt,
      lastErrorMessage: clearError
          ? null
          : (lastErrorMessage ?? this.lastErrorMessage),
    );
  }
}
