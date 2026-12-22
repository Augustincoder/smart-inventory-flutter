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
    this.originalLineTotal,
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
  final Decimal? originalLineTotal;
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

  Decimal get lineCost => originalLineTotal != null
      ? DecimalUtils.roundMoney(originalLineTotal!)
      : DecimalUtils.roundMoney(inputQty * inputCost);

  Decimal get resolvedUnitCost {
    if (inputMode == ReceiptInputMode.package &&
        effectivePackageQty > Decimal.zero) {
      return DecimalUtils.divideAndRound(inputCost, effectivePackageQty, 2);
    }
    return DecimalUtils.roundMoney(inputCost);
  }

  /// JSON round-trip used by the local form-draft store.
  Map<String, dynamic> toDraftJson() => <String, dynamic>{
    'productId': productId,
    'productName': productName,
    'unitType': unitType,
    'packageName': packageName,
    'packageQty': packageQty.toString(),
    'packageQtyOverride': packageQtyOverride?.toString(),
    'inputMode': inputMode.value,
    'inputQty': inputQty.toString(),
    'inputCost': inputCost.toString(),
    'originalLineTotal': originalLineTotal?.toString(),
    'expiryDate': expiryDate?.toIso8601String(),
    'newSellingPrice': newSellingPrice?.toString(),
  };

  factory ReceiptLineDraft.fromDraftJson(Map<String, dynamic> json) {
    final packageQtyOverride = json['packageQtyOverride'] as String?;
    final originalLineTotal = json['originalLineTotal'] as String?;
    final expiry = json['expiryDate'] as String?;
    final newSelling = json['newSellingPrice'] as String?;
    return ReceiptLineDraft(
      productId: json['productId'] as String,
      productName: json['productName'] as String,
      unitType: json['unitType'] as String,
      packageName: json['packageName'] as String?,
      packageQty: Decimal.parse(json['packageQty'] as String),
      packageQtyOverride: packageQtyOverride == null
          ? null
          : Decimal.parse(packageQtyOverride),
      inputMode: ReceiptInputMode.values.firstWhere(
        (m) => m.value == json['inputMode'],
        orElse: () => ReceiptInputMode.unit,
      ),
      inputQty: Decimal.parse(json['inputQty'] as String),
      inputCost: Decimal.parse(json['inputCost'] as String),
      originalLineTotal: originalLineTotal == null
          ? null
          : Decimal.parse(originalLineTotal),
      expiryDate: expiry == null ? null : DateTime.tryParse(expiry),
      newSellingPrice: newSelling == null ? null : Decimal.parse(newSelling),
    );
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
      if (inputMode == ReceiptInputMode.package &&
          packageQtyOverride != null &&
          packageQtyOverride! > Decimal.zero)
        'package_qty_override': DecimalUtils.toApiQtyString(
          packageQtyOverride!,
        ),
      'expiry_date': ?formattedExpiry,
      if (newSellingPrice != null && newSellingPrice! > Decimal.zero)
        'new_selling_price': DecimalUtils.toApiMoneyString(newSellingPrice!),
    };
  }
}
