import '../constants/app_strings_uz.dart';
import 'business_clock.dart';

/// Shared Tashkent (`Asia/Tashkent`, UTC+5) date/time formatting helpers.
abstract final class BusinessDateFormatter {
  static String _two(int n) => n.toString().padLeft(2, '0');

  /// Formats a calendar date as `YYYY-MM-DD`.
  static String formatIsoDate(DateTime date) =>
      BusinessClock.formatIsoDate(date);

  /// Formats any instant as `dd.MM.yyyy` in `Asia/Tashkent` time.
  static String formatUzDate(DateTime utcOrLocal) {
    final t = BusinessClock.toTashkentWallClock(utcOrLocal);
    return '${_two(t.day)}.${_two(t.month)}.${t.year.toString().padLeft(4, '0')}';
  }

  /// Formats any instant as `dd.MM.yyyy HH:mm` in `Asia/Tashkent` time.
  static String formatUzDateTime(DateTime utcOrLocal) {
    final t = BusinessClock.toTashkentWallClock(utcOrLocal);
    return '${formatUzDate(utcOrLocal)} ${_two(t.hour)}:${_two(t.minute)}';
  }

  /// Formats a day heading using Uzbek relative labels (`Bugun` / `Kecha`).
  static String formatUzDayHeading(DateTime utcOrLocal, {DateTime? now}) {
    final t = BusinessClock.toTashkentWallClock(utcOrLocal);
    final dateOnly = DateTime(t.year, t.month, t.day);
    final today = BusinessClock.todayTashkent(clock: now);
    final yesterday = today.subtract(const Duration(days: 1));
    final formatted = formatUzDate(utcOrLocal);

    if (dateOnly == today) {
      return '${AppStringsUz.todayLabel}, $formatted';
    }
    if (dateOnly == yesterday) {
      return '${AppStringsUz.yesterdayLabel}, $formatted';
    }
    return formatted;
  }
}
