import 'package:decimal/decimal.dart';

import '../../../core/utils/decimal_utils.dart';
import 'receipt_models.dart';

enum ReceiptCostBasis { perUnit, perPackage, totalLine }

class ReceiptCostBreakdown {
  const ReceiptCostBreakdown({
    required this.baseQty,
    required this.perUnit,
    required this.perPackage,
    required this.lineTotal,
    this.originalLineTotal,
  });

  final Decimal baseQty;
  final Decimal perUnit;
  final Decimal perPackage;
  final Decimal lineTotal;
  final Decimal? originalLineTotal;
}

/// Pure Dart calculator shared by receipt sheet, AI review, and product creation
/// (`INV-01`, `INV-04`, `INV-05`, `CAT-01`).
abstract final class ReceiptCostCalculator {
  /// Resolves package size independently of the active mode so switching
  /// `unit -> package` never falls back to `1` (`INV-01`).
  static Decimal? resolvePackQty({
    required String rawText,
    required Decimal catalogPackageQty,
  }) {
    final parsed = DecimalUtils.tryParse(rawText);
    if (parsed != null && parsed > Decimal.zero) {
      return DecimalUtils.roundQty(parsed);
    }
    if (catalogPackageQty > Decimal.one) {
      return DecimalUtils.roundQty(catalogPackageQty);
    }
    return null;
  }

  /// Computes exact unit/package/total cost breakdown.
  /// Returns `null` when inputs are incomplete or when rounded `baseQty == 0`
  /// to prevent divide-by-zero errors (`INV-05`).
  static ReceiptCostBreakdown? compute({
    required ReceiptInputMode mode,
    required ReceiptCostBasis basis,
    required Decimal? inputQty,
    required Decimal? packQty,
    required Decimal? rawCost,
  }) {
    if (inputQty == null ||
        inputQty <= Decimal.zero ||
        rawCost == null ||
        rawCost < Decimal.zero) {
      return null;
    }

    final qty = DecimalUtils.roundQty(inputQty);
    if (qty <= Decimal.zero) return null;

    if (mode == ReceiptInputMode.unit) {
      if (basis == ReceiptCostBasis.totalLine) {
        final lineTotal = DecimalUtils.roundMoney(rawCost);
        final perUnit = DecimalUtils.divideAndRound(lineTotal, qty, 2);
        return ReceiptCostBreakdown(
          baseQty: qty,
          perUnit: perUnit,
          perPackage: perUnit,
          lineTotal: lineTotal,
          originalLineTotal: lineTotal,
        );
      }
      final perUnit = DecimalUtils.roundMoney(rawCost);
      final lineTotal = DecimalUtils.roundMoney(qty * perUnit);
      return ReceiptCostBreakdown(
        baseQty: qty,
        perUnit: perUnit,
        perPackage: perUnit,
        lineTotal: lineTotal,
      );
    }

    if (packQty == null || packQty <= Decimal.zero) return null;
    final cleanPack = DecimalUtils.roundQty(packQty);
    if (cleanPack <= Decimal.zero) return null;
    final baseQty = DecimalUtils.roundQty(qty * cleanPack);
    if (baseQty <= Decimal.zero) return null;

    switch (basis) {
      case ReceiptCostBasis.perPackage:
        final perPack = DecimalUtils.roundMoney(rawCost);
        final lineTotal = DecimalUtils.roundMoney(qty * perPack);
        final perUnit = DecimalUtils.divideAndRound(perPack, cleanPack, 2);
        return ReceiptCostBreakdown(
          baseQty: baseQty,
          perUnit: perUnit,
          perPackage: perPack,
          lineTotal: lineTotal,
        );
      case ReceiptCostBasis.perUnit:
        final perUnit = DecimalUtils.roundMoney(rawCost);
        final perPack = DecimalUtils.roundMoney(perUnit * cleanPack);
        final lineTotal = DecimalUtils.roundMoney(baseQty * perUnit);
        return ReceiptCostBreakdown(
          baseQty: baseQty,
          perUnit: perUnit,
          perPackage: perPack,
          lineTotal: lineTotal,
        );
      case ReceiptCostBasis.totalLine:
        final lineTotal = DecimalUtils.roundMoney(rawCost);
        final perPack = DecimalUtils.divideAndRound(lineTotal, qty, 2);
        final perUnit = DecimalUtils.divideAndRound(lineTotal, baseQty, 2);
        return ReceiptCostBreakdown(
          baseQty: baseQty,
          perUnit: perUnit,
          perPackage: perPack,
          lineTotal: lineTotal,
          originalLineTotal: lineTotal,
        );
    }
  }

  /// Converts the displayed cost input accurately when switching `unit <-> package`
  /// using the actual package size (`INV-01`).
  static Decimal costForModeSwitch({
    required ReceiptInputMode nextMode,
    required ReceiptCostBasis nextBasis,
    required ReceiptCostBreakdown previous,
    required Decimal? packQty,
  }) {
    return switch (nextBasis) {
      ReceiptCostBasis.perUnit => previous.perUnit,
      ReceiptCostBasis.perPackage =>
        nextMode == ReceiptInputMode.package &&
                packQty != null &&
                packQty > Decimal.zero
            ? DecimalUtils.roundMoney(previous.perUnit * packQty)
            : previous.perPackage,
      ReceiptCostBasis.totalLine =>
        previous.originalLineTotal ?? previous.lineTotal,
    };
  }
}
