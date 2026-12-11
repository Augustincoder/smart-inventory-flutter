import 'package:decimal/decimal.dart';

/// Exact decimal utilities for UZS currency (scale 2) and quantities (scale 3).
///
/// Uses [Decimal] everywhere (never `double`) and Python-compatible
/// `ROUND_HALF_UP` (half away from zero).
abstract final class DecimalUtils {
  static final Decimal _half = Decimal.parse('0.5');

  /// Parses [raw] into a [Decimal], normalizing commas to dots.
  /// Throws [FormatException] if invalid.
  static Decimal parse(String raw) {
    final normalized = raw.trim().replaceAll(',', '.');
    if (normalized.isEmpty) {
      throw const FormatException('Empty decimal string');
    }
    return Decimal.parse(normalized);
  }

  /// Safely parses [raw] into a [Decimal], returning `null` if invalid or empty.
  static Decimal? tryParse(String? raw) {
    if (raw == null) return null;
    final normalized = raw.trim().replaceAll(',', '.');
    if (normalized.isEmpty) return null;
    return Decimal.tryParse(normalized);
  }

  /// Rounds [value] to [scale] decimal places using `ROUND_HALF_UP`
  /// (half away from zero), matching Python `decimal.ROUND_HALF_UP`.
  static Decimal roundHalfUp(Decimal value, int scale) {
    if (scale < 0) {
      throw ArgumentError.value(scale, 'scale', 'Scale must be >= 0');
    }

    final shiftedAbs = value.abs().shift(scale);
    final intPart = shiftedAbs.toBigInt();
    final trunc = Decimal.fromBigInt(intPart);
    final frac = shiftedAbs - trunc;

    final roundedAbs = frac >= _half ? trunc + Decimal.one : trunc;
    final signed =
        value < Decimal.zero && roundedAbs != Decimal.zero
            ? -roundedAbs
            : roundedAbs;
    return signed.shift(-scale);
  }

  /// Rounds a UZS money value to 2 decimal places (`ROUND_HALF_UP`).
  static Decimal roundMoney(Decimal value) => roundHalfUp(value, 2);

  /// Rounds a quantity value to 3 decimal places (`ROUND_HALF_UP`).
  static Decimal roundQty(Decimal value) => roundHalfUp(value, 3);

  /// Divides [numerator] by [denominator] and rounds with `ROUND_HALF_UP`.
  static Decimal divideAndRound(
    Decimal numerator,
    Decimal denominator,
    int scale,
  ) {
    if (denominator == Decimal.zero) {
      throw ArgumentError('Division by zero');
    }
    final rational = numerator / denominator;
    final expanded = rational.toDecimal(scaleOnInfinitePrecision: scale + 6);
    return roundHalfUp(expanded, scale);
  }

  /// Formats a money amount for the FastAPI backend (`"14000.00"`).
  static String toApiMoneyString(Decimal value) {
    return roundMoney(value).toStringAsFixed(2);
  }

  /// Formats a quantity for the FastAPI backend (`"0.448"`, `"6.000"`).
  static String toApiQtyString(Decimal value) {
    return roundQty(value).toStringAsFixed(3);
  }

  /// Formats UZS currency with space thousands separators (e.g. `"14 500 so'm"`).
  static String formatUzs(Decimal value, {bool withSuffix = true}) {
    final rounded = roundMoney(value);
    final isNegative = rounded < Decimal.zero;
    final fixed = rounded.abs().toStringAsFixed(2);
    final parts = fixed.split('.');
    final intGrouped = _groupThousands(parts[0]);
    final fracPart = parts[1];
    final sign = isNegative ? '-' : '';
    final numberText =
        fracPart == '00' ? '$sign$intGrouped' : '$sign$intGrouped.$fracPart';
    return withSuffix ? "$numberText so'm" : numberText;
  }

  /// Formats quantity cleanly by stripping trailing zeros (e.g. `"6"` or `"0.448 kg"`).
  static String formatQty(Decimal value, {String? unitType}) {
    final rounded = roundQty(value);
    var text = rounded.toStringAsFixed(3);
    if (text.contains('.')) {
      text = text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    }
    if (unitType == null || unitType.isEmpty) {
      return text;
    }
    final unitLabel = switch (unitType) {
      'pcs' => 'dona',
      'kg' => 'kg',
      'l' => 'l',
      _ => unitType,
    };
    return '$text $unitLabel';
  }

  static String _groupThousands(String digits) {
    if (digits.length <= 3) return digits;
    final buffer = StringBuffer();
    final firstGroupLen = digits.length % 3;
    var index = 0;
    if (firstGroupLen > 0) {
      buffer.write(digits.substring(0, firstGroupLen));
      index = firstGroupLen;
    }
    while (index < digits.length) {
      if (buffer.isNotEmpty) {
        buffer.write(' ');
      }
      buffer.write(digits.substring(index, index + 3));
      index += 3;
    }
    return buffer.toString();
  }
}
