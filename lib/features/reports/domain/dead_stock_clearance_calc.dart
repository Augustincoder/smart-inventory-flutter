import 'package:decimal/decimal.dart';

import '../../../core/utils/decimal_utils.dart';

enum ClearanceOutcome { profit, breakEven, loss }

class ClearanceImpact {
  const ClearanceImpact({
    required this.newSellingPrice,
    required this.unitProfit,
    required this.totalCashReturn,
    required this.totalProfitOrLoss,
    required this.marginPct,
    required this.discountFromCurrentPct,
  });

  final Decimal newSellingPrice;
  final Decimal unitProfit;
  final Decimal totalCashReturn;
  final Decimal totalProfitOrLoss;
  final Decimal? marginPct;
  final Decimal? discountFromCurrentPct;

  ClearanceOutcome get outcome {
    if (unitProfit > Decimal.zero) return ClearanceOutcome.profit;
    if (unitProfit < Decimal.zero) return ClearanceOutcome.loss;
    return ClearanceOutcome.breakEven;
  }
}

/// Pure-Dart exact [Decimal] clearance pricing calculator for slow-moving stock.
abstract final class DeadStockClearanceCalc {
  static final Decimal _hundred = Decimal.fromInt(100);
  static final Decimal _roundingThreshold = Decimal.fromInt(500);

  /// Calculates a discounted selling price rounded to the nearest 100 so'm
  /// (`ROUND_HALF_UP`) when the raw discounted price is >= 500 so'm.
  static Decimal discountedPrice({
    required Decimal sellingPrice,
    required int discountPercent,
  }) {
    if (sellingPrice <= Decimal.zero) return Decimal.zero;
    final clamped = discountPercent.clamp(1, 99);
    final raw = DecimalUtils.divideAndRound(
      sellingPrice * Decimal.fromInt(100 - clamped),
      _hundred,
      2,
    );
    if (raw >= _roundingThreshold) {
      final rounded =
          DecimalUtils.roundHalfUp(
            DecimalUtils.divideAndRound(raw, _hundred, 4),
            0,
          ) *
          _hundred;
      return DecimalUtils.roundMoney(rounded > Decimal.zero ? rounded : raw);
    }
    return DecimalUtils.roundMoney(raw);
  }

  /// Evaluates unit profit/loss, total cash return, margin, and discount pct.
  static ClearanceImpact evaluate({
    required Decimal newSellingPrice,
    required Decimal costPrice,
    required Decimal stock,
    Decimal? currentSellingPrice,
  }) {
    final unitProfit = DecimalUtils.roundMoney(newSellingPrice - costPrice);
    final totalCashReturn = DecimalUtils.roundMoney(newSellingPrice * stock);
    final totalProfitOrLoss = DecimalUtils.roundMoney(unitProfit * stock);
    final marginPct = newSellingPrice > Decimal.zero
        ? DecimalUtils.divideAndRound(
            unitProfit * _hundred,
            newSellingPrice,
            1,
          )
        : null;
    final discountFromCurrentPct =
        currentSellingPrice != null &&
            currentSellingPrice > Decimal.zero &&
            newSellingPrice < currentSellingPrice
        ? DecimalUtils.divideAndRound(
            (currentSellingPrice - newSellingPrice) * _hundred,
            currentSellingPrice,
            1,
          )
        : null;

    return ClearanceImpact(
      newSellingPrice: DecimalUtils.roundMoney(newSellingPrice),
      unitProfit: unitProfit,
      totalCashReturn: totalCashReturn,
      totalProfitOrLoss: totalProfitOrLoss,
      marginPct: marginPct,
      discountFromCurrentPct: discountFromCurrentPct,
    );
  }
}
