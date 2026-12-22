import 'package:decimal/decimal.dart';

import '../../../core/utils/decimal_utils.dart';
import '../../../data/remote/reports_api.dart';
import '../../inventory/domain/receipt_models.dart';

enum ShoppingCopyScope { remaining, picked, all }

/// Pure Dart formatter for Bozorlik clipboard copy with exact subset totals (`SHOP-03`).
abstract final class ShoppingListCopyBuilder {
  static String _recommendationText(ShoppingListItemDto item) {
    if (item.recommendedPackages != null && item.packageQty > Decimal.one) {
      return '${item.recommendedPackages} ${item.packageName ?? 'qadoq'} '
          '(${DecimalUtils.formatQty(item.recommendedQty, unitType: item.unitType)})';
    }
    return DecimalUtils.formatQty(item.recommendedQty, unitType: item.unitType);
  }

  static String buildText({
    required ShoppingListResponseDto response,
    required Map<String, ReceiptLineDraft> pickedItems,
    required ShoppingCopyScope scope,
  }) {
    final buf = StringBuffer();

    if (scope == ShoppingCopyScope.picked) {
      final picked = pickedItems.values.toList(growable: false);
      if (picked.isEmpty) return '';
      var total = Decimal.zero;
      buf.writeln('Bozorlik — olingan tovarlar (${picked.length} xil):');
      buf.writeln('');
      for (var i = 0; i < picked.length; i++) {
        final line = picked[i];
        total += line.lineCost;
        buf.writeln(
          '${i + 1}. ${line.productName} — '
          '${DecimalUtils.formatQty(line.resolvedBaseQty, unitType: line.unitType)} '
          '(${DecimalUtils.formatUzs(line.lineCost)})',
        );
      }
      buf.writeln('');
      buf.writeln(
        'Olinganlar jami: ${DecimalUtils.formatUzs(DecimalUtils.roundMoney(total))}',
      );
      return buf.toString().trimRight();
    }

    final targets =
        scope == ShoppingCopyScope.remaining
            ? response.items
                .where((i) => !pickedItems.containsKey(i.productId))
                .toList(growable: false)
            : response.items;
    if (targets.isEmpty) return '';

    final header =
        scope == ShoppingCopyScope.remaining
            ? 'Bozorlik — qolgan tovarlar (${response.coverageDays} kunlik):'
            : 'Bozorlik ro\'yxati (${response.coverageDays} kunlik):';
    buf.writeln(header);

    final urgent = targets
        .where((i) => i.urgency == 'critical' || i.urgency == 'high')
        .toList(growable: false);
    final normal = targets
        .where((i) => i.urgency != 'critical' && i.urgency != 'high')
        .toList(growable: false);

    if (urgent.isNotEmpty) {
      buf.writeln('');
      buf.writeln('SHOSHILINCH:');
      for (var i = 0; i < urgent.length; i++) {
        final item = urgent[i];
        buf.writeln(
          '${i + 1}. ${item.name} — ${_recommendationText(item)}',
        );
      }
    }

    if (normal.isNotEmpty) {
      buf.writeln('');
      if (urgent.isNotEmpty) buf.writeln('QOLGANLAR:');
      for (var i = 0; i < normal.length; i++) {
        final item = normal[i];
        buf.writeln(
          '${i + 1}. ${item.name} — ${_recommendationText(item)}',
        );
      }
    }

    Decimal total;
    if (scope == ShoppingCopyScope.all) {
      total = DecimalUtils.roundMoney(response.totalPackageBudget);
    } else {
      var sum = Decimal.zero;
      for (final item in targets) {
        sum += item.packageEstimatedCost ?? item.estimatedCost;
      }
      total = DecimalUtils.roundMoney(sum);
    }

    buf.writeln('');
    buf.writeln(
      scope == ShoppingCopyScope.remaining
          ? 'Qolganlar taxminiy summasi: ${DecimalUtils.formatUzs(total)}'
          : 'Taxminiy byudjet: ${DecimalUtils.formatUzs(total)}',
    );
    return buf.toString().trimRight();
  }
}
