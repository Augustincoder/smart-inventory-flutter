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
    required this.inputMode,
    required this.inputQty,
    required this.inputCost,
  });

  final String productId;
  final String productName;
  final String unitType;
  final String? packageName;
  final Decimal packageQty;
  final ReceiptInputMode inputMode;
  final Decimal inputQty;
  final Decimal inputCost;

  /// Resolved base quantity added to `products.current_stock`.
  Decimal get resolvedBaseQty {
    if (inputMode == ReceiptInputMode.package) {
      return DecimalUtils.roundQty(inputQty * packageQty);
    }
    return DecimalUtils.roundQty(inputQty);
  }

  Decimal get lineCost => DecimalUtils.roundMoney(inputQty * inputCost);

  Map<String, dynamic> toSyncPayloadJson() {
    return <String, dynamic>{
      'product_id': productId,
      'input_mode': inputMode.value,
      'input_qty': DecimalUtils.toApiQtyString(inputQty),
      'input_cost': DecimalUtils.toApiMoneyString(inputCost),
    };
  }
}
