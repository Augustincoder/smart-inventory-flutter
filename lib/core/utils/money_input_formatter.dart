import 'package:flutter/services.dart';

/// Formats UZS amounts while typing with space thousands separators
/// (`120000` -> `120 000`) so long Uzbek sums stay readable.
///
/// The comma/dot separator stays accepted and is normalized to `.`.
class MoneyInputFormatter extends TextInputFormatter {
  MoneyInputFormatter({this.decimalRange = 2}) : assert(decimalRange >= 0);

  final int decimalRange;

  static final RegExp _spaces = RegExp('[\\s\\u00A0\\u202F]');

  /// Removes grouping spaces from a formatted amount.
  static String stripGrouping(String text) => text.replaceAll(_spaces, '');

  static String _sanitize(String raw, int decimals) {
    final cleaned = stripGrouping(raw);
    final out = StringBuffer();
    var hasSeparator = false;
    var fractionLength = 0;
    for (var i = 0; i < cleaned.length; i++) {
      final char = cleaned[i];
      final code = char.codeUnitAt(0);
      if (code >= 48 && code <= 57) {
        if (hasSeparator) {
          if (fractionLength >= decimals) continue;
          fractionLength++;
        }
        out.write(char);
      } else if ((char == '.' || char == ',') &&
          !hasSeparator &&
          decimals > 0) {
        hasSeparator = true;
        out.write('.');
      }
    }
    var value = out.toString();
    if (value.startsWith('.')) value = '0$value';
    return value;
  }

  static String _group(String digits) {
    if (digits.length <= 3) return digits;
    final buffer = StringBuffer();
    final first = digits.length % 3;
    var index = 0;
    if (first > 0) {
      buffer.write(digits.substring(0, first));
      index = first;
    }
    while (index < digits.length) {
      if (buffer.isNotEmpty) buffer.write(' ');
      buffer.write(digits.substring(index, index + 3));
      index += 3;
    }
    return buffer.toString();
  }

  /// Formats [raw] for display, preserving up to [decimalRange] decimals.
  static String format(String raw, {int decimalRange = 2}) {
    final plain = _sanitize(raw, decimalRange);
    if (plain.isEmpty) return '';
    final dot = plain.indexOf('.');
    if (dot < 0) return _group(plain);
    return '${_group(plain.substring(0, dot))}${plain.substring(dot)}';
  }

  /// Appends `000` to the amount, the fastest way to enter prices in thousands.
  static String appendZeros(String text, {int count = 3}) {
    final plain = _sanitize(text, 2);
    if (plain.isEmpty) return '';
    final zeros = '0' * count;
    final dot = plain.indexOf('.');
    final next = dot < 0
        ? '$plain$zeros'
        : '${plain.substring(0, dot)}$zeros${plain.substring(dot)}';
    return format(next);
  }

  static int _formatOffset(String raw, int rawOffset, String formatted) {
    var significant = 0;
    final limit = rawOffset.clamp(0, raw.length);
    for (var i = 0; i < limit; i++) {
      if (!_spaces.hasMatch(raw[i])) significant++;
    }
    if (significant <= 0) return 0;
    // `_sanitize` prepends a synthetic '0' when input starts with '.' or ','.
    final trimmedLeft = stripGrouping(raw);
    if ((trimmedLeft.startsWith('.') || trimmedLeft.startsWith(',')) &&
        formatted.startsWith('0.')) {
      significant++;
    }
    var seen = 0;
    for (var i = 0; i < formatted.length; i++) {
      if (!_spaces.hasMatch(formatted[i])) seen++;
      if (seen >= significant) return i + 1;
    }
    return formatted.length;
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final formatted = format(newValue.text, decimalRange: decimalRange);
    if (formatted.isEmpty) {
      return const TextEditingValue(
        selection: TextSelection.collapsed(offset: 0),
      );
    }
    final offset = _formatOffset(
      newValue.text,
      newValue.selection.baseOffset,
      formatted,
    );
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}
