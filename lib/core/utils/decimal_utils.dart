import 'package:decimal/decimal.dart';

import 'business_clock.dart';

/// Exact decimal utilities for UZS currency (scale 2) and quantities (scale 3).
///
/// Uses [Decimal] everywhere (never `double`) and Python-compatible
/// `ROUND_HALF_UP` (half away from zero).
abstract final class DecimalUtils {
  static final Decimal _half = Decimal.parse('0.5');
  static final RegExp _groupingSpaces = RegExp('[\\s\\u00A0\\u202F]');

  /// Parses [raw] into a [Decimal], normalizing commas to dots and ignoring
  /// thousands separators typed or displayed as spaces (`"120 000"`).
  /// Throws [FormatException] if invalid.
  static Decimal parse(String raw) {
    final normalized = _normalizeInput(raw);
    if (normalized.isEmpty) {
      throw const FormatException('Empty decimal string');
    }
    return Decimal.parse(normalized);
  }

  /// Safely parses [raw] into a [Decimal], returning `null` if invalid or empty.
  static Decimal? tryParse(String? raw) {
    if (raw == null) return null;
    final normalized = _normalizeInput(raw);
    if (normalized.isEmpty) return null;
    return Decimal.tryParse(normalized);
  }

  /// Strictly parses a required money field from JSON/API payloads.
  /// Throws [FormatException] when null, empty, or malformed instead of
  /// silently coercing corrupted data to zero.
  static Decimal parseRequiredMoney(Object? raw, String field) {
    if (raw == null) {
      throw FormatException('Missing required money field: $field');
    }
    final parsed = tryParse(raw.toString());
    if (parsed == null) {
      throw FormatException('Invalid money field "$field": $raw');
    }
    return parsed;
  }

  /// Strictly parses a required decimal quantity/metric field from JSON/API.
  static Decimal parseRequiredDecimal(Object? raw, String field) {
    if (raw == null) {
      throw FormatException('Missing required decimal field: $field');
    }
    final parsed = tryParse(raw.toString());
    if (parsed == null) {
      throw FormatException('Invalid decimal field "$field": $raw');
    }
    return parsed;
  }

  /// Parses an optional decimal field: returns `null` only when [raw] is `null`.
  /// Throws [FormatException] when [raw] is present but malformed.
  static Decimal? parseOptionalDecimal(Object? raw, String field) {
    if (raw == null) return null;
    final parsed = tryParse(raw.toString());
    if (parsed == null) {
      throw FormatException('Invalid optional decimal field "$field": $raw');
    }
    return parsed;
  }

  /// Parses a backward-compatible field that defaults to [defaultValue] only
  /// when [raw] is absent (`null`). Throws [FormatException] when present but
  /// malformed.
  static Decimal parseDecimalOrDefault(
    Object? raw,
    String field, {
    String defaultValue = '0',
  }) {
    if (raw == null) return Decimal.parse(defaultValue);
    final parsed = tryParse(raw.toString());
    if (parsed == null) {
      throw FormatException('Invalid decimal field "$field": $raw');
    }
    return parsed;
  }

  static String _normalizeInput(String raw) {
    return raw.replaceAll(_groupingSpaces, '').replaceAll(',', '.').trim();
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
    final signed = value < Decimal.zero && roundedAbs != Decimal.zero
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

  /// Formats a money amount for text input pre-filling (`"50000"` or `"14500.50"`).
  static String toInputMoneyString(Decimal value) {
    final fixed = roundMoney(value).toStringAsFixed(2);
    if (fixed.endsWith('.00')) {
      return fixed.substring(0, fixed.length - 3);
    }
    return fixed;
  }

  /// Builds a clean, customer-safe Uzbek text receipt for Telegram/WhatsApp sharing.
  /// Strictly excludes cost price or profit fields.
  static String formatCustomerReceiptText({
    required String saleId,
    required DateTime soldAt,
    required String paymentLabel,
    required Decimal totalAmount,
    required List<
      ({
        String name,
        Decimal quantity,
        String unitType,
        Decimal unitPrice,
        Decimal lineTotal,
      })
    >
    items,
    Decimal? discountAmount,
    String? note,
  }) {
    final local = BusinessClock.toTashkentWallClock(soldAt);
    String two(int n) => n.toString().padLeft(2, '0');
    final dateStr =
        '${two(local.day)}.${two(local.month)}.${local.year} ${two(local.hour)}:${two(local.minute)}';
    final shortId = saleId.length >= 6
        ? '#${saleId.substring(0, 6).toUpperCase()}'
        : '#$saleId';

    var subtotal = Decimal.zero;
    final buf = StringBuffer()
      ..writeln('Smart Ombor')
      ..writeln('Chek: $shortId • $dateStr')
      ..writeln('---');

    for (final item in items) {
      subtotal += item.lineTotal;
      buf.writeln(
        '${item.name} — ${formatQty(item.quantity, unitType: item.unitType)} × ${formatUzs(item.unitPrice)} = ${formatUzs(item.lineTotal)}',
      );
    }

    subtotal = roundMoney(subtotal);
    final roundedTotal = roundMoney(totalAmount);
    final effectiveDiscount =
        discountAmount != null && discountAmount > Decimal.zero
            ? roundMoney(discountAmount)
            : (subtotal > roundedTotal
                ? roundMoney(subtotal - roundedTotal)
                : Decimal.zero);

    buf.writeln('---');
    if (effectiveDiscount > Decimal.zero) {
      buf
        ..writeln('Mahsulotlar: ${formatUzs(subtotal)}')
        ..writeln('Chegirma: -${formatUzs(effectiveDiscount)}')
        ..writeln('To\'landi: ${formatUzs(roundedTotal)}');
    } else {
      buf.writeln('Jami: ${formatUzs(roundedTotal)}');
    }
    buf.writeln('To\'lov: $paymentLabel');

    final trimmedNote = note?.trim();
    if (trimmedNote != null && trimmedNote.isNotEmpty) {
      buf.writeln('Izoh: $trimmedNote');
    }

    return buf.toString().trimRight();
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
    final numberText = fracPart == '00'
        ? '$sign$intGrouped'
        : '$sign$intGrouped.$fracPart';
    return withSuffix ? "$numberText so'm" : numberText;
  }

  /// Returns the localized Uzbek unit label for a product `unitType`.
  static String unitLabel(String unitType) {
    return switch (unitType) {
      'pcs' => 'dona',
      'kg' => 'kg',
      'l' => 'litr',
      _ => unitType,
    };
  }

  /// Formats quantity cleanly by stripping trailing zeros (e.g. `"6"` or `"0.448 kg"`).
  static String formatQty(Decimal value, {String? unitType}) {
    final rounded = roundQty(value);
    var text = rounded.toStringAsFixed(3);
    if (text.contains('.')) {
      text = text
          .replaceFirst(RegExp(r'0+$'), '')
          .replaceFirst(RegExp(r'\.$'), '');
    }
    if (unitType == null || unitType.isEmpty) {
      return text;
    }
    final shortUnit = switch (unitType) {
      'pcs' => 'dona',
      'kg' => 'kg',
      'l' => 'l',
      _ => unitType,
    };
    return '$text $shortUnit';
  }

  /// Suggests up to 4 realistic UZS cash payment amounts (exact total + next bills).
  static List<Decimal> suggestUzsCashAmounts(Decimal total) {
    final roundedTotal = roundMoney(total);
    if (roundedTotal <= Decimal.zero) {
      return <Decimal>[
        Decimal.fromInt(5000),
        Decimal.fromInt(10000),
        Decimal.fromInt(20000),
        Decimal.fromInt(50000),
      ];
    }

    final suggestions = <Decimal>[roundedTotal];
    final seen = <String>{toApiMoneyString(roundedTotal)};

    void addCandidate(Decimal candidate) {
      if (suggestions.length >= 4) return;
      final rounded = roundMoney(candidate);
      if (rounded <= roundedTotal) return;
      final key = toApiMoneyString(rounded);
      if (seen.add(key)) {
        suggestions.add(rounded);
      }
    }

    if (roundedTotal > Decimal.fromInt(100000)) {
      final step50k = Decimal.fromInt(50000);
      final next50k =
          Decimal.fromBigInt((roundedTotal / step50k).ceil()) * step50k;
      addCandidate(next50k);

      final step100k = Decimal.fromInt(100000);
      final next100k =
          Decimal.fromBigInt((roundedTotal / step100k).ceil()) * step100k;
      addCandidate(next100k);
    }

    const bills = <int>[5000, 10000, 20000, 50000, 100000, 200000, 500000];
    for (final bill in bills) {
      addCandidate(Decimal.fromInt(bill));
    }

    if (suggestions.length < 4 && roundedTotal > Decimal.fromInt(500000)) {
      final step100k = Decimal.fromInt(100000);
      var next =
          Decimal.fromBigInt((roundedTotal / step100k).ceil()) * step100k;
      while (suggestions.length < 4) {
        addCandidate(next);
        next += step100k;
      }
    }

    return suggestions;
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
