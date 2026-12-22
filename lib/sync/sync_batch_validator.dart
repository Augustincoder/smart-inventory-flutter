import '../data/remote/sync_api.dart';

class SyncBatchValidationResult {
  const SyncBatchValidationResult({
    required this.validResults,
    required this.missingEventIds,
    required this.unexpectedEventIds,
    required this.duplicateResultIds,
    required this.unknownStatusIds,
  });

  final List<SyncEventResultDto> validResults;
  final Set<String> missingEventIds;
  final Set<String> unexpectedEventIds;
  final Set<String> duplicateResultIds;
  final Set<String> unknownStatusIds;

  bool get hasIntegrityIssues =>
      missingEventIds.isNotEmpty ||
      unexpectedEventIds.isNotEmpty ||
      duplicateResultIds.isNotEmpty ||
      unknownStatusIds.isNotEmpty;
}

/// Validates `/api/v1/sync/push` response entries BEFORE mutating local SQLite
/// state (`SYNC-06`).
abstract final class SyncBatchValidator {
  static const Set<String> allowedStatuses = <String>{
    'applied',
    'duplicate',
    'error',
  };

  static SyncBatchValidationResult validate({
    required Set<String> requestedEventIds,
    required List<SyncEventResultDto> results,
  }) {
    final grouped = <String, List<SyncEventResultDto>>{};
    final unexpectedIds = <String>{};
    final duplicateIds = <String>{};
    final unknownStatusIds = <String>{};

    for (final result in results) {
      if (!requestedEventIds.contains(result.eventId)) {
        unexpectedIds.add(result.eventId);
        continue;
      }
      if (!allowedStatuses.contains(result.status)) {
        unknownStatusIds.add(result.eventId);
        continue;
      }
      final list = grouped.putIfAbsent(
        result.eventId,
        () => <SyncEventResultDto>[],
      );
      if (list.isNotEmpty) {
        duplicateIds.add(result.eventId);
      }
      list.add(result);
    }

    final validResults = <SyncEventResultDto>[];
    final resolvedIds = <String>{};

    for (final entry in grouped.entries) {
      final eventId = entry.key;
      final candidates = entry.value;
      final distinctStatuses = candidates.map((c) => c.status).toSet();
      if (distinctStatuses.length == 1) {
        validResults.add(candidates.first);
        resolvedIds.add(eventId);
      }
      // Conflicting duplicate statuses for the same event are left unresolved
      // so the caller keeps the event pending instead of guessing.
    }

    final missingIds = requestedEventIds.difference(resolvedIds);

    return SyncBatchValidationResult(
      validResults: validResults,
      missingEventIds: missingIds,
      unexpectedEventIds: unexpectedIds,
      duplicateResultIds: duplicateIds,
      unknownStatusIds: unknownStatusIds,
    );
  }
}
