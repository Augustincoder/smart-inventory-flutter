import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_inventory_app/core/utils/dumb_scale_calc.dart';
import 'package:smart_inventory_app/features/scanner/domain/barcode_debouncer.dart';

void main() {
  group('DumbScaleCalc', () {
    test('fromLineTotal derives exact kg quantity with ROUND_HALF_UP', () {
      final qty = DumbScaleCalc.fromLineTotal(
        lineTotal: Decimal.parse('6500'),
        unitPrice: Decimal.parse('14500'),
      );
      expect(qty, Decimal.parse('0.448'));
    });

    test('fromQuantity computes exact UZS line total', () {
      final total = DumbScaleCalc.fromQuantity(
        quantity: Decimal.parse('0.5'),
        unitPrice: Decimal.parse('14500'),
      );
      expect(total, Decimal.parse('7250'));
    });

    test('throws DumbScaleException on zero price or tiny weight', () {
      expect(
        () => DumbScaleCalc.fromLineTotal(
          lineTotal: Decimal.parse('5000'),
          unitPrice: Decimal.zero,
        ),
        throwsA(isA<DumbScaleException>()),
      );

      expect(
        () => DumbScaleCalc.fromLineTotal(
          lineTotal: Decimal.parse('1'),
          unitPrice: Decimal.parse('100000'),
        ),
        throwsA(isA<DumbScaleException>()),
      );

      expect(
        () => DumbScaleCalc.fromQuantity(
          quantity: Decimal.parse('0.0004'),
          unitPrice: Decimal.parse('14500'),
        ),
        throwsA(isA<DumbScaleException>()),
      );
    });
  });

  group('BarcodeDebouncer', () {
    test('enforces 1500ms per-barcode cooldown and allows distinct codes', () {
      var now = DateTime.utc(2026, 12, 11, 12, 0, 0);
      final debouncer = BarcodeDebouncer(
        cooldown: const Duration(milliseconds: 1500),
        clock: () => now,
      );

      expect(debouncer.shouldAccept('4780012345678'), isTrue);
      // Same code within 1500ms -> rejected
      now = now.add(const Duration(milliseconds: 1000));
      expect(debouncer.shouldAccept('4780012345678'), isFalse);

      // Different code immediately -> accepted
      expect(debouncer.shouldAccept('4780099999999'), isTrue);

      // First code after >= 1500ms -> accepted again
      now = now.add(const Duration(milliseconds: 500));
      expect(debouncer.shouldAccept('4780012345678'), isTrue);

      // Empty code -> rejected
      expect(debouncer.shouldAccept('   '), isFalse);
    });

    test('evicts expired entries when cache exceeds 100 distinct barcodes', () {
      var now = DateTime.utc(2026, 12, 11, 12, 0, 0);
      final debouncer = BarcodeDebouncer(
        cooldown: const Duration(milliseconds: 1500),
        clock: () => now,
      );

      for (var i = 0; i < 105; i++) {
        expect(debouncer.shouldAccept('code-$i'), isTrue);
      }

      now = now.add(const Duration(seconds: 2));
      expect(debouncer.shouldAccept('code-0'), isTrue);
    });
  });
}
