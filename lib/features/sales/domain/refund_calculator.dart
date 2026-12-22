import 'package:decimal/decimal.dart';

import '../../../core/utils/decimal_utils.dart';

class RefundSaleLineInput {
  const RefundSaleLineInput({
    required this.saleItemId,
    required this.quantity,
    required this.returnedQuantity,
    required this.unitPrice,
    required this.lineTotal,
  });

  final String saleItemId;
  final Decimal quantity;
  final Decimal returnedQuantity;
  final Decimal unitPrice;
  final Decimal lineTotal;
}

class RefundLineAllocation {
  const RefundLineAllocation({
    required this.saleItemId,
    required this.grossLineAmount,
    required this.allocatedDiscount,
    required this.netLineAmount,
    required this.alreadyRefundedAmount,
    required this.remainingRefundableAmount,
  });

  final String saleItemId;
  final Decimal grossLineAmount;
  final Decimal allocatedDiscount;
  final Decimal netLineAmount;
  final Decimal alreadyRefundedAmount;
  final Decimal remainingRefundableAmount;
}

class RefundCalculationResult {
  const RefundCalculationResult({
    required this.grossSubtotal,
    required this.effectiveDiscount,
    required this.originalPaidAmount,
    required this.alreadyRefundedTotal,
    required this.remainingRefundableTotal,
    required this.requestedRefundAmount,
    required this.lineAllocations,
    required this.requestedByLineId,
  });

  final Decimal grossSubtotal;
  final Decimal effectiveDiscount;
  final Decimal originalPaidAmount;
  final Decimal alreadyRefundedTotal;
  final Decimal remainingRefundableTotal;
  final Decimal requestedRefundAmount;
  final List<RefundLineAllocation> lineAllocations;
  final Map<String, Decimal> requestedByLineId;
}

/// Pure Dart proportional discount allocator and refund preview calculator.
///
/// Guarantees:
/// - `SUM(allocatedDiscount) == effectiveDiscount`
/// - `SUM(netLineAmount) == originalPaidAmount`
/// - `0 <= alreadyRefundedTotal + requestedRefundAmount <= originalPaidAmount`
abstract final class RefundCalculator {
  static Decimal _clampZero(Decimal v) => v < Decimal.zero ? Decimal.zero : v;

  static Decimal _min(Decimal a, Decimal b) => a <= b ? a : b;

  static Decimal _lineGross(RefundSaleLineInput line) {
    if (line.lineTotal > Decimal.zero) {
      return DecimalUtils.roundMoney(line.lineTotal);
    }
    return DecimalUtils.roundMoney(line.quantity * line.unitPrice);
  }

  static RefundCalculationResult calculate({
    required List<RefundSaleLineInput> lines,
    required Decimal saleTotalAmount,
    Decimal? discountAmount,
    Map<String, Decimal> requestedQuantities = const <String, Decimal>{},
  }) {
    final grossByLine = <Decimal>[
      for (final line in lines) _lineGross(line),
    ];

    var grossSubtotal = Decimal.zero;
    for (final gross in grossByLine) {
      grossSubtotal += gross;
    }
    grossSubtotal = DecimalUtils.roundMoney(grossSubtotal);

    final roundedSaleTotal = _clampZero(DecimalUtils.roundMoney(saleTotalAmount));

    Decimal effectiveDiscount;
    if (discountAmount != null && discountAmount > Decimal.zero) {
      effectiveDiscount = _min(
        grossSubtotal,
        DecimalUtils.roundMoney(discountAmount),
      );
    } else if (grossSubtotal > roundedSaleTotal) {
      effectiveDiscount = DecimalUtils.roundMoney(
        grossSubtotal - roundedSaleTotal,
      );
    } else {
      effectiveDiscount = Decimal.zero;
    }

    var originalPaidAmount = _clampZero(
      DecimalUtils.roundMoney(grossSubtotal - effectiveDiscount),
    );
    if (roundedSaleTotal > Decimal.zero && roundedSaleTotal < originalPaidAmount) {
      originalPaidAmount = roundedSaleTotal;
      effectiveDiscount = _clampZero(
        DecimalUtils.roundMoney(grossSubtotal - originalPaidAmount),
      );
    }

    // Find last positive-gross index so rounding remainder lands there.
    var lastPositiveIndex = -1;
    for (var i = 0; i < grossByLine.length; i++) {
      if (grossByLine[i] > Decimal.zero) {
        lastPositiveIndex = i;
      }
    }

    var allocatedSoFar = Decimal.zero;
    var alreadyRefundedTotal = Decimal.zero;
    var sumRequested = Decimal.zero;
    final allocations = <RefundLineAllocation>[];
    final requestedByLineId = <String, Decimal>{};

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final grossLine = grossByLine[i];

      Decimal allocatedDiscount = Decimal.zero;
      if (effectiveDiscount > Decimal.zero &&
          grossSubtotal > Decimal.zero &&
          grossLine > Decimal.zero) {
        if (i == lastPositiveIndex) {
          allocatedDiscount = _clampZero(
            DecimalUtils.roundMoney(effectiveDiscount - allocatedSoFar),
          );
          if (allocatedDiscount > grossLine) {
            allocatedDiscount = grossLine;
          }
        } else {
          allocatedDiscount = DecimalUtils.divideAndRound(
            effectiveDiscount * grossLine,
            grossSubtotal,
            2,
          );
          final remainingToAllocate = _clampZero(
            DecimalUtils.roundMoney(effectiveDiscount - allocatedSoFar),
          );
          allocatedDiscount = _min(allocatedDiscount, remainingToAllocate);
          allocatedDiscount = _min(allocatedDiscount, grossLine);
        }
        allocatedSoFar = DecimalUtils.roundMoney(
          allocatedSoFar + allocatedDiscount,
        );
      }

      final netLine = _clampZero(
        DecimalUtils.roundMoney(grossLine - allocatedDiscount),
      );

      final qty = DecimalUtils.roundQty(line.quantity);
      final returned = DecimalUtils.roundQty(line.returnedQuantity);

      Decimal alreadyRefunded;
      if (qty <= Decimal.zero || returned <= Decimal.zero) {
        alreadyRefunded = Decimal.zero;
      } else if (returned >= qty) {
        alreadyRefunded = netLine;
      } else {
        alreadyRefunded = _min(
          netLine,
          DecimalUtils.divideAndRound(netLine * returned, qty, 2),
        );
      }

      final remainingRefundable = _clampZero(
        DecimalUtils.roundMoney(netLine - alreadyRefunded),
      );

      final remainingQty = _clampZero(DecimalUtils.roundQty(qty - returned));
      final rawRequested = requestedQuantities[line.saleItemId];
      Decimal lineRequest = Decimal.zero;
      if (rawRequested != null &&
          rawRequested > Decimal.zero &&
          remainingQty > Decimal.zero &&
          qty > Decimal.zero) {
        final reqQty = DecimalUtils.roundQty(rawRequested);
        if (reqQty >= remainingQty) {
          lineRequest = remainingRefundable;
        } else {
          lineRequest = _min(
            remainingRefundable,
            DecimalUtils.divideAndRound(netLine * reqQty, qty, 2),
          );
        }
      }

      alreadyRefundedTotal = DecimalUtils.roundMoney(
        alreadyRefundedTotal + alreadyRefunded,
      );
      sumRequested = DecimalUtils.roundMoney(sumRequested + lineRequest);
      requestedByLineId[line.saleItemId] = lineRequest;

      allocations.add(
        RefundLineAllocation(
          saleItemId: line.saleItemId,
          grossLineAmount: grossLine,
          allocatedDiscount: allocatedDiscount,
          netLineAmount: netLine,
          alreadyRefundedAmount: alreadyRefunded,
          remainingRefundableAmount: remainingRefundable,
        ),
      );
    }

    final remainingRefundableTotal = _clampZero(
      DecimalUtils.roundMoney(originalPaidAmount - alreadyRefundedTotal),
    );
    final requestedRefundAmount = _min(
      remainingRefundableTotal,
      DecimalUtils.roundMoney(sumRequested),
    );

    return RefundCalculationResult(
      grossSubtotal: grossSubtotal,
      effectiveDiscount: effectiveDiscount,
      originalPaidAmount: originalPaidAmount,
      alreadyRefundedTotal: alreadyRefundedTotal,
      remainingRefundableTotal: remainingRefundableTotal,
      requestedRefundAmount: requestedRefundAmount,
      lineAllocations: allocations,
      requestedByLineId: requestedByLineId,
    );
  }
}
