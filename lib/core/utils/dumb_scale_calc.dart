import 'package:decimal/decimal.dart';

import 'decimal_utils.dart';

class DumbScaleException implements Exception {
  const DumbScaleException(this.message);

  final String message;

  @override
  String toString() => 'DumbScaleException: $message';
}

/// Exact decimal calculator for weighted (`kg`) products in dumb-scale mode.
abstract final class DumbScaleCalc {
  static final Decimal minQty = Decimal.parse('0.001');

  /// Derives `quantity` (scale 3, `ROUND_HALF_UP`) from a customer-entered UZS total.
  static Decimal fromLineTotal({
    required Decimal lineTotal,
    required Decimal unitPrice,
  }) {
    if (unitPrice <= Decimal.zero) {
      throw const DumbScaleException(
        'Sotuv narxi 0 dan katta bo\'lishi kerak',
      );
    }
    if (lineTotal <= Decimal.zero) {
      throw const DumbScaleException('Summa 0 dan katta bo\'lishi kerak');
    }

    final qty = DecimalUtils.divideAndRound(lineTotal, unitPrice, 3);
    if (qty < minQty) {
      throw const DumbScaleException(
        'Hisoblangan og\'irlik kamida 0.001 kg bo\'lishi kerak',
      );
    }
    return qty;
  }

  /// Computes `line_total` (scale 2, `ROUND_HALF_UP`) from weight `quantity` (kg).
  static Decimal fromQuantity({
    required Decimal quantity,
    required Decimal unitPrice,
  }) {
    if (unitPrice <= Decimal.zero) {
      throw const DumbScaleException(
        'Sotuv narxi 0 dan katta bo\'lishi kerak',
      );
    }
    if (quantity < minQty) {
      throw const DumbScaleException(
        'Miqdor kamida 0.001 kg bo\'lishi kerak',
      );
    }
    return DecimalUtils.roundMoney(quantity * unitPrice);
  }
}
