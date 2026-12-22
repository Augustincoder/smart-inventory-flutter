import 'package:decimal/decimal.dart';

import '../../../core/utils/decimal_utils.dart';
import '../../../data/local/daos/product_dao.dart';

/// Exact [Decimal] economics computed for a single product + effective stock.
class ProductUnitMetrics {
  const ProductUnitMetrics({
    required this.unitProfit,
    required this.marginPct,
    required this.markupPct,
    required this.stockCostValue,
    required this.stockRetailValue,
    required this.isLossPrice,
  });

  final Decimal? unitProfit;
  final Decimal? marginPct;
  final Decimal? markupPct;
  final Decimal stockCostValue;
  final Decimal stockRetailValue;
  final bool isLossPrice;
}

/// Aggregated warehouse summary metrics computed with exact [Decimal] math.
class CatalogSummaryMetrics {
  const CatalogSummaryMetrics({
    required this.totalCount,
    required this.lowCount,
    required this.negativeCount,
    required this.zeroCount,
    required this.lossPriceCount,
    required this.totalCostValue,
    required this.totalRetailValue,
    required this.potentialProfit,
  });

  final int totalCount;
  final int lowCount;
  final int negativeCount;
  final int zeroCount;
  final int lossPriceCount;
  final Decimal totalCostValue;
  final Decimal totalRetailValue;
  final Decimal potentialProfit;
}

/// Pure-Dart exact [Decimal] inventory economics helper for Owner catalog UI.
abstract final class ProductInventoryMetrics {
  static final Decimal _hundred = Decimal.fromInt(100);
  static final Decimal _roundingThreshold = Decimal.fromInt(500);

  static ProductUnitMetrics forProduct(ProductWithEffectiveStock entry) {
    final p = entry.product;
    final cost = p.costPrice;
    final hasCost = cost != null && cost > Decimal.zero;
    final stock = entry.effectiveStock;
    final selling = p.sellingPrice;

    final unitProfit =
        hasCost ? DecimalUtils.roundMoney(selling - cost) : null;
    final marginPct =
        unitProfit != null && selling > Decimal.zero
            ? DecimalUtils.divideAndRound(unitProfit * _hundred, selling, 1)
            : null;
    final markupPct =
        unitProfit != null && hasCost
            ? DecimalUtils.divideAndRound(unitProfit * _hundred, cost, 1)
            : null;
    final stockCostValue =
        stock > Decimal.zero && hasCost
            ? DecimalUtils.roundMoney(stock * cost)
            : Decimal.zero;
    final stockRetailValue =
        stock > Decimal.zero
            ? DecimalUtils.roundMoney(stock * selling)
            : Decimal.zero;
    final isLossPrice = hasCost && selling < cost;

    return ProductUnitMetrics(
      unitProfit: unitProfit,
      marginPct: marginPct,
      markupPct: markupPct,
      stockCostValue: stockCostValue,
      stockRetailValue: stockRetailValue,
      isLossPrice: isLossPrice,
    );
  }

  static CatalogSummaryMetrics summarize(
    List<ProductWithEffectiveStock> items,
  ) {
    var low = 0;
    var neg = 0;
    var zero = 0;
    var loss = 0;
    var totalCost = Decimal.zero;
    var totalRetail = Decimal.zero;
    var potentialProfit = Decimal.zero;

    for (final entry in items) {
      final p = entry.product;
      final stock = entry.effectiveStock;
      final cost = p.costPrice;
      final hasCost = cost != null && cost > Decimal.zero;

      if (stock <= p.minStock) low++;
      if (stock < Decimal.zero) neg++;
      if (stock == Decimal.zero) zero++;
      if (hasCost && p.sellingPrice < cost) loss++;

      if (stock > Decimal.zero) {
        totalRetail += stock * p.sellingPrice;
        if (hasCost) {
          totalCost += stock * cost;
          potentialProfit += stock * (p.sellingPrice - cost);
        }
      }
    }

    return CatalogSummaryMetrics(
      totalCount: items.length,
      lowCount: low,
      negativeCount: neg,
      zeroCount: zero,
      lossPriceCount: loss,
      totalCostValue: DecimalUtils.roundMoney(totalCost),
      totalRetailValue: DecimalUtils.roundMoney(totalRetail),
      potentialProfit: DecimalUtils.roundMoney(potentialProfit),
    );
  }

  /// Calculates selling price for a percentage markup over [costPrice],
  /// rounded to nearest 100 UZS (`ROUND_HALF_UP`) when >= 500 UZS.
  static Decimal markupPrice({
    required Decimal costPrice,
    required int markupPercent,
  }) {
    if (costPrice <= Decimal.zero) return Decimal.zero;
    final raw = DecimalUtils.divideAndRound(
      costPrice * Decimal.fromInt(100 + markupPercent),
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
}
