import 'package:decimal/decimal.dart';

import '../../../core/utils/decimal_utils.dart';
import '../../../data/remote/inventory_api.dart';
import 'receipt_models.dart';

class InvoiceReviewLine {
  const InvoiceReviewLine({
    required this.lineKey,
    required this.rawName,
    this.matchedProductId,
    this.matchedProductName,
    this.unitType = 'pcs',
    this.packageName,
    required this.packageQty,
    this.packageQtyOverride,
    this.sellingPrice,
    this.matchedCostPrice,
    required this.inputMode,
    required this.inputQty,
    required this.inputCost,
    this.expiryDate,
    this.newSellingPrice,
    this.confidence = 'medium',
    this.warning,
    this.included = true,
    this.hasInvalidQuantity = false,
    this.hasInvalidCost = false,
  });

  final String lineKey;
  final String rawName;
  final String? matchedProductId;
  final String? matchedProductName;
  final String unitType;
  final String? packageName;
  final Decimal packageQty;
  final Decimal? packageQtyOverride;
  final Decimal? sellingPrice;
  final Decimal? matchedCostPrice;
  final ReceiptInputMode inputMode;
  final Decimal inputQty;
  final Decimal inputCost;
  final DateTime? expiryDate;
  final Decimal? newSellingPrice;
  final String confidence;
  final String? warning;
  final bool included;
  final bool hasInvalidQuantity;
  final bool hasInvalidCost;

  bool get isMatched => matchedProductId != null;

  bool get hasValidationError =>
      hasInvalidQuantity ||
      hasInvalidCost ||
      inputQty <= Decimal.zero ||
      inputCost < Decimal.zero;

  Decimal get effectivePackageQty {
    final override = packageQtyOverride;
    if (override != null && override > Decimal.zero) {
      return override;
    }
    return packageQty > Decimal.zero ? packageQty : Decimal.one;
  }

  Decimal get resolvedBaseQty {
    if (inputMode == ReceiptInputMode.package) {
      return DecimalUtils.roundQty(inputQty * effectivePackageQty);
    }
    return DecimalUtils.roundQty(inputQty);
  }

  Decimal get lineCost => DecimalUtils.roundMoney(inputQty * inputCost);

  Decimal get resolvedUnitCost {
    if (inputMode == ReceiptInputMode.package &&
        effectivePackageQty > Decimal.zero) {
      return DecimalUtils.divideAndRound(inputCost, effectivePackageQty, 2);
    }
    return DecimalUtils.roundMoney(inputCost);
  }

  bool get costAboveSelling =>
      sellingPrice != null &&
      resolvedUnitCost > Decimal.zero &&
      resolvedUnitCost > sellingPrice!;

  ReceiptLineDraft toReceiptLineDraft() {
    if (!isMatched) {
      throw StateError('Unmatched line cannot be converted to ReceiptLineDraft');
    }
    return ReceiptLineDraft(
      productId: matchedProductId!,
      productName: matchedProductName ?? rawName,
      unitType: unitType,
      packageName: packageName,
      packageQty: packageQty,
      packageQtyOverride: packageQtyOverride,
      inputMode: inputMode,
      inputQty: inputQty,
      inputCost: inputCost,
      expiryDate: expiryDate,
      newSellingPrice: newSellingPrice,
    );
  }

  InvoiceReviewLine copyWith({
    String? rawName,
    String? matchedProductId,
    String? matchedProductName,
    String? unitType,
    String? packageName,
    Decimal? packageQty,
    Decimal? packageQtyOverride,
    bool clearPackageQtyOverride = false,
    Decimal? sellingPrice,
    Decimal? matchedCostPrice,
    ReceiptInputMode? inputMode,
    Decimal? inputQty,
    Decimal? inputCost,
    DateTime? expiryDate,
    bool clearExpiryDate = false,
    Decimal? newSellingPrice,
    bool clearNewSellingPrice = false,
    String? confidence,
    String? warning,
    bool clearWarning = false,
    bool? included,
    bool? hasInvalidQuantity,
    bool? hasInvalidCost,
  }) {
    return InvoiceReviewLine(
      lineKey: lineKey,
      rawName: rawName ?? this.rawName,
      matchedProductId: matchedProductId ?? this.matchedProductId,
      matchedProductName: matchedProductName ?? this.matchedProductName,
      unitType: unitType ?? this.unitType,
      packageName: packageName ?? this.packageName,
      packageQty: packageQty ?? this.packageQty,
      packageQtyOverride: clearPackageQtyOverride
          ? null
          : (packageQtyOverride ?? this.packageQtyOverride),
      sellingPrice: sellingPrice ?? this.sellingPrice,
      matchedCostPrice: matchedCostPrice ?? this.matchedCostPrice,
      inputMode: inputMode ?? this.inputMode,
      inputQty: inputQty ?? this.inputQty,
      inputCost: inputCost ?? this.inputCost,
      expiryDate: clearExpiryDate ? null : (expiryDate ?? this.expiryDate),
      newSellingPrice: clearNewSellingPrice
          ? null
          : (newSellingPrice ?? this.newSellingPrice),
      confidence: confidence ?? this.confidence,
      warning: clearWarning ? null : (warning ?? this.warning),
      included: included ?? this.included,
      hasInvalidQuantity: hasInvalidQuantity ?? this.hasInvalidQuantity,
      hasInvalidCost: hasInvalidCost ?? this.hasInvalidCost,
    );
  }

  factory InvoiceReviewLine.fromDto(
    ParsedInvoiceLineDto dto, {
    required String lineKey,
  }) {
    final pkgQty = dto.matchedPackageQty ?? Decimal.one;
    final override =
        dto.packageSize != null && dto.packageSize! > Decimal.one
            ? dto.packageSize
            : null;
    final isHighConfidence = dto.confidence.toLowerCase() == 'high';
    final isValidNumbers =
        !dto.hasInvalidQuantity &&
        !dto.hasInvalidCost &&
        dto.inputQty > Decimal.zero &&
        dto.inputCost >= Decimal.zero;
    return InvoiceReviewLine(
      lineKey: lineKey,
      rawName: dto.rawName,
      matchedProductId: dto.matchedProductId,
      matchedProductName: dto.matchedProductName,
      unitType: dto.matchedUnitType ?? 'pcs',
      packageName: dto.matchedPackageName,
      packageQty: pkgQty > Decimal.zero ? pkgQty : Decimal.one,
      packageQtyOverride: override,
      sellingPrice: dto.matchedSellingPrice,
      matchedCostPrice: dto.matchedCostPrice,
      inputMode: dto.inputMode,
      inputQty: dto.inputQty,
      inputCost: dto.inputCost,
      confidence: dto.confidence,
      warning: dto.warning,
      hasInvalidQuantity: dto.hasInvalidQuantity,
      hasInvalidCost: dto.hasInvalidCost,
      included: dto.matchedProductId != null && isHighConfidence && isValidNumbers,
    );
  }
}
