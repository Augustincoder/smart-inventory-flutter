import 'dart:math';

import '../core/network/api_exception.dart';

enum SyncErrorKind {
  networkOrServer,
  rateLimited,
  unauthorized,
  forbidden,
  conflict,
  validation,
}

/// Centralized retry classification and exponential backoff with jitter
/// for `SyncEngine` push attempts (`SYNC-05`).
abstract final class SyncRetryPolicy {
  static const List<Duration> schedule = <Duration>[
    Duration.zero,
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(minutes: 1),
    Duration(minutes: 5),
  ];

  static const Duration maxRetryAfter = Duration(minutes: 10);

  static SyncErrorKind classify(ApiException error) {
    return switch (error.statusCode) {
      429 => SyncErrorKind.rateLimited,
      401 => SyncErrorKind.unauthorized,
      403 => SyncErrorKind.forbidden,
      409 => SyncErrorKind.conflict,
      400 || 422 => SyncErrorKind.validation,
      _ => SyncErrorKind.networkOrServer,
    };
  }

  /// Computes delay before the next automatic retry attempt.
  ///
  /// When the server provides `Retry-After`, it is honored (clamped to
  /// [maxRetryAfter]). Otherwise the base delay is selected from [schedule]
  /// with ±15% jitter to avoid thundering herds.
  static Duration computeDelay({
    required int nextRetryCount,
    Duration? retryAfter,
    Random? random,
  }) {
    if (retryAfter != null && retryAfter > Duration.zero) {
      return retryAfter > maxRetryAfter ? maxRetryAfter : retryAfter;
    }
    final index = nextRetryCount.clamp(0, schedule.length - 1);
    final base = schedule[index];
    if (base <= Duration.zero) return Duration.zero;

    final rng = random ?? Random();
    final jitterFactor = 0.85 + (rng.nextDouble() * 0.30); // [0.85, 1.15)
    final jitteredMs = (base.inMilliseconds * jitterFactor).round();
    return Duration(milliseconds: jitteredMs);
  }
}
