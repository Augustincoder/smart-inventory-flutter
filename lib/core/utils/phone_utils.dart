/// Uzbekistan phone number normalization, validation, and display helpers (`DEBT-03`).
abstract final class PhoneUtils {
  static final RegExp _uzPhoneRegex = RegExp(r'^\+998\d{9}$');

  /// Normalizes common Uzbek inputs (`90 123 45 67`, `998901234567`,
  /// `+998 (90) 123-45-67`) to `+998XXXXXXXXX`.
  /// Returns `null` for blank input.
  static String? normalizeUzPhone(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final cleaned = trimmed.replaceAll(RegExp(r'[\s\-\(\)]'), '');
    if (_uzPhoneRegex.hasMatch(cleaned)) {
      return cleaned;
    }

    final digits = cleaned.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 9) {
      return '+998$digits';
    }
    if (digits.length == 12 && digits.startsWith('998')) {
      return '+$digits';
    }
    return cleaned;
  }

  /// Returns an Uzbek validation message if [raw] is non-empty and not a valid
  /// Uzbek mobile number (`+998XXXXXXXXX`), otherwise `null`.
  static String? validateUzPhone(String? raw) {
    final normalized = normalizeUzPhone(raw);
    if (normalized == null) return null;
    if (!_uzPhoneRegex.hasMatch(normalized)) {
      return 'Telefon raqamini to\'g\'ri kiriting (+998 XX XXX XX XX)';
    }
    return null;
  }

  /// Formats a valid `+998XXXXXXXXX` phone number as `+998 90 123 45 67`.
  static String formatDisplay(String? raw) {
    final normalized = normalizeUzPhone(raw);
    if (normalized == null) return '';
    if (!_uzPhoneRegex.hasMatch(normalized)) return raw!.trim();
    return '${normalized.substring(0, 4)} '
        '${normalized.substring(4, 6)} '
        '${normalized.substring(6, 9)} '
        '${normalized.substring(9, 11)} '
        '${normalized.substring(11, 13)}';
  }
}
