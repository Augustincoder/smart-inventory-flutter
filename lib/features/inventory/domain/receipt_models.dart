import 'package:decimal/decimal.dart';

import '../../../core/utils/decimal_utils.dart';

enum ReceiptInputMode {
  unit('unit', 'Dona / kg'),
  package('package', 'Qadoq / Blok');

  const ReceiptInputMode(this.value, this.labelUz);

  final String value;
  final String labelUz;
}

class ReceiptLineDraft {
  const ReceiptLineDraft({
    required this.productId,
    required this.productName,
    required this.unitType,
    this.packageName,
    required this.packageQty,
    this.packageQtyOverride,
    required this.inputMode,
    required this.inputQty,
    required this.inputCost,
    this.expiryDate,
    this.newSellingPrice,
  });

  final String productId;
  final String productName;
  final String unitType;
  final String? packageName;
  final Decimal packageQty;
  final Decimal? packageQtyOverride;
  final ReceiptInputMode inputMode;
  final Decimal inputQty;
  final Decimal inputCost;
  final DateTime? expiryDate;
  final Decimal? newSellingPrice;

  Decimal get effectivePackageQty {
    final override = packageQtyOverride;
    if (override != null && override > Decimal.zero) {
      return override;
    }
    return packageQty > Decimal.zero ? packageQty : Decimal.one;
  }

  /// Resolved base quantity added to `products.current_stock`.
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

  Map<String, dynamic> toSyncPayloadJson() {
    String? formattedExpiry;
    if (expiryDate != null) {
      final d = expiryDate!;
      formattedExpiry =
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    }
    return <String, dynamic>{
      'product_id': productId,
      'input_mode': inputMode.value,
      'input_qty': DecimalUtils.toApiQtyString(inputQty),
      'input_cost': DecimalUtils.toApiMoneyString(inputCost),
      if (inputMode == ReceiptInputMode.package && packageQtyOverride != null)
        'package_qty_override': DecimalUtils.toApiQtyString(packageQtyOverride!),
      'expiry_date': ?formattedExpiry,
      if (newSellingPrice != null && newSellingPrice! > Decimal.zero)
        'new_selling_price': DecimalUtils.toApiMoneyString(newSellingPrice!),
    };
  }
}
