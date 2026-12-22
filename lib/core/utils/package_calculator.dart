import 'package:decimal/decimal.dart';

import 'decimal_utils.dart';

/// Shared exact-Decimal helper for package conversion and stock breakdown labels.
abstract final class PackageCalculator {
  /// Returns trimmed package name or `'qadoq'` when blank/null.
  static String normalizedPackName(String? packageName) {
    final trimmed = packageName?.trim() ?? '';
    return trimmed.isEmpty ? 'qadoq' : trimmed;
  }

  /// Formats `'1 qadoq = 12 dona'` when [packageQty] > 1, otherwise `null`.
  static String? formatPackConversion({
    required Decimal packageQty,
    String? packageName,
    required String unitType,
  }) {
    if (packageQty <= Decimal.one) return null;
    final packName = normalizedPackName(packageName);
    return '1 $packName = ${DecimalUtils.formatQty(packageQty, unitType: unitType)}';
  }

  /// Formats stock into whole packages + remainder (e.g. `'2 qadoq + 3 dona'`).
  /// Returns `null` when [packageQty] <= 1 or [stock] < [packageQty].
  static String? formatPackBreakdown({
    required Decimal stock,
    required Decimal packageQty,
    String? packageName,
    required String unitType,
  }) {
    if (packageQty <= Decimal.one || stock < packageQty) return null;
    final packs = (stock / packageQty).toBigInt();
    final remainder = DecimalUtils.roundQty(
      stock - (Decimal.fromBigInt(packs) * packageQty),
    );
    final packName = normalizedPackName(packageName);
    if (remainder == Decimal.zero) {
      return '$packs $packName';
    }
    return '$packs $packName + ${DecimalUtils.formatQty(remainder, unitType: unitType)}';
  }
}
