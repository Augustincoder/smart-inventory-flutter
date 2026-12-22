/// Single source of truth for Uzbekistan (`Asia/Tashkent`, fixed UTC+5)
/// business calendar dates and day boundaries.
abstract final class BusinessClock {
  static const Duration tashkentOffset = Duration(hours: 5);

  /// Returns current wall-clock time shifted to `Asia/Tashkent` (UTC+5).
  static DateTime nowTashkent({DateTime? clock}) {
    return (clock ?? DateTime.now()).toUtc().add(tashkentOffset);
  }

  /// Returns today's calendar date (`year-month-day`, midnight) in `Asia/Tashkent`.
  static DateTime todayTashkent({DateTime? clock}) {
    final t = nowTashkent(clock: clock);
    return DateTime(t.year, t.month, t.day);
  }

  /// Converts any [DateTime] into its equivalent `Asia/Tashkent` wall-clock fields
  /// as a non-UTC [DateTime] suitable for `DateFormat` / UI display.
  static DateTime toTashkentWallClock(DateTime utcOrLocal) {
    final t = utcOrLocal.toUtc().add(tashkentOffset);
    return DateTime(
      t.year,
      t.month,
      t.day,
      t.hour,
      t.minute,
      t.second,
      t.millisecond,
      t.microsecond,
    );
  }

  /// Start of the given `Asia/Tashkent` calendar [date] expressed in UTC.
  static DateTime tashkentDayStartUtc(DateTime date) {
    return DateTime.utc(date.year, date.month, date.day)
        .subtract(tashkentOffset);
  }

  /// End of the given `Asia/Tashkent` calendar [date] (`23:59:59.999`) in UTC.
  static DateTime tashkentDayEndUtc(DateTime date) {
    return DateTime.utc(date.year, date.month, date.day, 23, 59, 59, 999)
        .subtract(tashkentOffset);
  }

  /// Formats a calendar date as `YYYY-MM-DD`.
  static String formatIsoDate(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';
  }

  /// Strictly parses a `YYYY-MM-DD` string into a calendar `DateTime(y, m, d)`.
  /// Returns `null` if [raw] is null, blank, or malformed.
  static DateTime? tryParseIsoDate(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(trimmed);
    if (match == null) return null;
    final y = int.tryParse(match.group(1)!);
    final m = int.tryParse(match.group(2)!);
    final d = int.tryParse(match.group(3)!);
    if (y == null || m == null || d == null) return null;
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final candidate = DateTime(y, m, d);
    if (candidate.year != y || candidate.month != m || candidate.day != d) {
      return null;
    }
    return candidate;
  }
}
