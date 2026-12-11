import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_inventory_app/core/utils/decimal_input_formatter.dart';
import 'package:smart_inventory_app/core/utils/decimal_utils.dart';

void main() {
  group('DecimalUtils', () {
    test('roundHalfUp matches Python ROUND_HALF_UP edge cases', () {
      expect(
        DecimalUtils.roundHalfUp(Decimal.parse('0.005'), 2),
        Decimal.parse('0.01'),
      );
      expect(
        DecimalUtils.roundHalfUp(Decimal.parse('0.015'), 2),
        Decimal.parse('0.02'),
      );
      expect(
        DecimalUtils.roundHalfUp(Decimal.parse('-0.005'), 2),
        Decimal.parse('-0.01'),
      );
      expect(
        DecimalUtils.roundHalfUp(Decimal.parse('0.4485'), 3),
        Decimal.parse('0.449'),
      );
      expect(
        DecimalUtils.roundHalfUp(Decimal.parse('0.4484'), 3),
        Decimal.parse('0.448'),
      );
    });

    test('divideAndRound computes dumb-scale kg quantity accurately', () {
      final qty = DecimalUtils.divideAndRound(
        Decimal.parse('6500'),
        Decimal.parse('14500'),
        3,
      );
      expect(qty, Decimal.parse('0.448'));
      expect(DecimalUtils.toApiQtyString(qty), '0.448');
    });

    test('toApiMoneyString and toApiQtyString format fixed decimals', () {
      expect(
        DecimalUtils.toApiMoneyString(Decimal.parse('14000')),
        '14000.00',
      );
      expect(
        DecimalUtils.toApiMoneyString(Decimal.parse('14500.5')),
        '14500.50',
      );
      expect(DecimalUtils.toApiQtyString(Decimal.parse('6')), '6.000');
      expect(DecimalUtils.toApiQtyString(Decimal.parse('0.5')), '0.500');
    });

    test('formatUzs formats with spaces and optional fractional tiyin', () {
      expect(DecimalUtils.formatUzs(Decimal.parse('14500')), "14 500 so'm");
      expect(DecimalUtils.formatUzs(Decimal.parse('14500.5')), "14 500.50 so'm");
      expect(DecimalUtils.formatUzs(Decimal.parse('-5000')), "-5 000 so'm");
      expect(
        DecimalUtils.formatUzs(Decimal.parse('1200000'), withSuffix: false),
        '1 200 000',
      );
    });

    test('parse and tryParse normalize commas to dots', () {
      expect(DecimalUtils.parse(' 0,448 '), Decimal.parse('0.448'));
      expect(DecimalUtils.tryParse('12,50'), Decimal.parse('12.50'));
      expect(DecimalUtils.tryParse('  '), isNull);
      expect(DecimalUtils.tryParse('abc'), isNull);
    });

    test('DecimalTextInputFormatter enforces decimal precision', () {
      final formatter2 = DecimalTextInputFormatter(decimalRange: 2);
      const oldVal = TextEditingValue(text: '14500.50');
      expect(
        formatter2
            .formatEditUpdate(
              oldVal,
              const TextEditingValue(text: '14500.501'),
            )
            .text,
        '14500.50',
      );
      expect(
        formatter2
            .formatEditUpdate(
              const TextEditingValue(text: '14'),
              const TextEditingValue(text: '14,25'),
            )
            .text,
        '14,25',
      );
      expect(
        formatter2
            .formatEditUpdate(
              oldVal,
              const TextEditingValue(text: '14.5.0'),
            )
            .text,
        '14500.50',
      );
    });
  });
}
