import 'package:decimal/decimal.dart';

import 'decimal_input_formatter.dart';
import 'decimal_utils.dart';

/// Single source of truth for unit-type quantity precision & input rules (`POS-08`).
abstract final class QuantityPolicy {
  static final Decimal _minWhole = Decimal.one;
  static final Decimal _minFraction = Decimal.parse('0.001');

  static bool allowsFraction(String unitType) {
    final u = unitType.trim().toLowerCase();
    return u == 'kg' || u == 'l';
  }

  static int decimalRangeFor(String unitType) {
    return allowsFraction(unitType) ? 3 : 0;
  }

  static Decimal minQuantityFor(String unitType) {
    return allowsFraction(unitType) ? _minFraction : _minWhole;
  }

  static DecimalTextInputFormatter formatterForUnit(String unitType) {
    return DecimalTextInputFormatter(decimalRange: decimalRangeFor(unitType));
  }

  static bool isInteger(Decimal value) {
    return value == value.truncate();
  }

  /// Returns an Uzbek validation message if [raw] is invalid for [unitType],
  /// or `null` when valid.
  static String? validate(String unitType, Decimal? value) {
    if (value == null || value <= Decimal.zero) {
      return 'Miqdor 0 dan katta bo\'lsin';
    }
    final rounded = DecimalUtils.roundQty(value);
    if (!allowsFraction(unitType) && !isInteger(rounded)) {
      return 'Dona mahsulot uchun faqat butun son kiriting';
    }
    if (rounded < minQuantityFor(unitType)) {
      return allowsFraction(unitType)
          ? 'Minimal miqdor: 0.001'
          : 'Minimal miqdor: 1';
    }
    return null;
  }
}
