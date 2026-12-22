import 'package:decimal/decimal.dart';

import '../../../core/utils/decimal_utils.dart';
import '../../../data/local/app_database.dart';

enum PaymentType {
  cash('cash', 'Naqd'),
  card('card', 'Karta'),
  debt('debt', 'Nasiya'),
  mixed('mixed', 'Aralash');

  const PaymentType(this.value, this.labelUz);

  final String value;
  final String labelUz;
}

class CartItem {
  const CartItem({
    required this.lineKey,
    required this.product,
    required this.effectiveStock,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
    required this.enteredByPrice,
  });

  final String lineKey;
  final LocalProduct product;
  final Decimal effectiveStock;
  final Decimal quantity;
  final Decimal unitPrice;
  final Decimal lineTotal;
  final bool enteredByPrice;

  CartItem copyWith({
    LocalProduct? product,
    Decimal? effectiveStock,
    Decimal? quantity,
    Decimal? unitPrice,
    Decimal? lineTotal,
  }) {
    return CartItem(
      lineKey: lineKey,
      product: product ?? this.product,
      effectiveStock: effectiveStock ?? this.effectiveStock,
      quantity: quantity ?? this.quantity,
      unitPrice: unitPrice ?? this.unitPrice,
      lineTotal: lineTotal ?? this.lineTotal,
      enteredByPrice: enteredByPrice,
    );
  }

  /// Serializes to exact backend `SaleItemCreate` payload shape.
  Map<String, dynamic> toSyncPayloadJson() {
    if (enteredByPrice) {
      return <String, dynamic>{
        'product_id': product.id,
        'line_total': DecimalUtils.toApiMoneyString(lineTotal),
        'unit_price': DecimalUtils.toApiMoneyString(unitPrice),
      };
    }
    return <String, dynamic>{
      'product_id': product.id,
      'quantity': DecimalUtils.toApiQtyString(quantity),
      'unit_price': DecimalUtils.toApiMoneyString(unitPrice),
    };
  }
}

class HeldCart {
  const HeldCart({
    required this.id,
    required this.items,
    required this.createdAt,
    this.revision = 1,
    this.label,
  });

  final String id;
  final List<CartItem> items;
  final DateTime createdAt;
  final int revision;
  final String? label;

  int get lineCount => items.length;

  int get uniqueProductCount =>
      items.map((item) => item.product.id).toSet().length;

  Decimal get totalAmount {
    var sum = Decimal.zero;
    for (final item in items) {
      sum += item.lineTotal;
    }
    return DecimalUtils.roundMoney(sum);
  }
}

class CartPriceChange {
  const CartPriceChange({
    required this.lineKey,
    required this.productId,
    required this.productName,
    required this.oldUnitPrice,
    required this.newUnitPrice,
  });

  final String lineKey;
  final String productId;
  final String productName;
  final Decimal oldUnitPrice;
  final Decimal newUnitPrice;
}

class CartRevalidationReport {
  const CartRevalidationReport({
    this.priceChanges = const <CartPriceChange>[],
    this.removedProductNames = const <String>[],
  });

  final List<CartPriceChange> priceChanges;
  final List<String> removedProductNames;

  bool get hasChanges =>
      priceChanges.isNotEmpty || removedProductNames.isNotEmpty;
}

class PosCheckoutResult {
  const PosCheckoutResult({
    required this.saleId,
    required this.totalAmount,
    required this.negativeStockProductNames,
    this.cashReceived,
    this.changeDue,
  });

  final String saleId;
  final Decimal totalAmount;
  final List<String> negativeStockProductNames;
  final Decimal? cashReceived;
  final Decimal? changeDue;
}
