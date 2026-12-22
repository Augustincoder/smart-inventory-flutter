import 'package:decimal/decimal.dart';

import 'decimal_utils.dart';
import 'package_calculator.dart';

/// Shared exact-Decimal stock display formatter combining base quantity and
/// optional package breakdown (`"27 dona (2 blok + 3 dona)"`).
abstract final class StockFormatter {
  static String formatQty(Decimal qty, {required String unitType}) {
    return DecimalUtils.formatQty(qty, unitType: unitType);
  }

  static String formatWithPack({
    required Decimal stock,
    required Decimal packageQty,
    String? packageName,
    required String unitType,
  }) {
    final base = DecimalUtils.formatQty(stock, unitType: unitType);
    final breakdown = PackageCalculator.formatPackBreakdown(
      stock: stock,
      packageQty: packageQty,
      packageName: packageName,
      unitType: unitType,
    );
    if (breakdown == null) return base;
    return '$base ($breakdown)';
  }
}
