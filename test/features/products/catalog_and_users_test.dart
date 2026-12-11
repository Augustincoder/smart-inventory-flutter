import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_inventory_app/data/remote/catalog_api.dart';
import 'package:smart_inventory_app/data/remote/reports_api.dart';

void main() {
  group('ProductUpsertRequest', () {
    test('serializes exact decimals, trims optionals, and never emits current_stock', () {
      final req = ProductUpsertRequest(
        categoryId: '  ',
        barcode: ' 4780012345678 ',
        shortCode: '',
        name: ' Coca-Cola 1.5L ',
        unitType: 'pcs',
        packageName: ' blok ',
        packageQty: Decimal.parse('6'),
        costPrice: Decimal.parse('11500'),
        sellingPrice: Decimal.parse('14000'),
        minStock: Decimal.parse('12'),
        isQuickPick: true,
      );

      final json = req.toJson();
      expect(json.containsKey('current_stock'), isFalse);
      expect(json['category_id'], isNull);
      expect(json['barcode'], '4780012345678');
      expect(json['short_code'], isNull);
      expect(json['name'], 'Coca-Cola 1.5L');
      expect(json['package_name'], 'blok');
      expect(json['package_qty'], '6.000');
      expect(json['cost_price'], '11500.00');
      expect(json['selling_price'], '14000.00');
      expect(json['min_stock'], '12.000');
      expect(json['is_quick_pick'], isTrue);
    });
  });

  group('SummaryReportResponseDto', () {
    test('parses exact Decimal totals, breakdown, top-10, and negative stock', () {
      final dto = SummaryReportResponseDto.fromJson(<String, dynamic>{
        'date_from': '2026-12-11',
        'date_to': '2026-12-11',
        'total_revenue': '350000.00',
        'total_cost': '280000.00',
        'gross_profit': '70000.00',
        'sales_count': 12,
        'payment_breakdown': <String, dynamic>{
          'cash': '250000.00',
          'card': '100000.00',
        },
        'top_10_products': <Map<String, dynamic>>[
          <String, dynamic>{
            'product_id': 'p1',
            'name': 'Coca-Cola 1.5L',
            'unit_type': 'pcs',
            'total_qty_sold': '20.000',
            'total_revenue': '280000.00',
            'total_cost': '230000.00',
            'gross_profit': '50000.00',
          },
        ],
        'negative_stock_products': <Map<String, dynamic>>[
          <String, dynamic>{
            'product_id': 'p2',
            'name': 'Olma',
            'unit_type': 'kg',
            'current_stock': '-1.250',
          },
        ],
      });

      expect(dto.totalRevenue, Decimal.parse('350000.00'));
      expect(dto.totalCost, Decimal.parse('280000.00'));
      expect(dto.grossProfit, Decimal.parse('70000.00'));
      expect(dto.salesCount, 12);
      expect(dto.paymentBreakdown['cash'], Decimal.parse('250000.00'));
      expect(dto.top10Products.first.grossProfit, Decimal.parse('50000.00'));
      expect(
        dto.negativeStockProducts.first.currentStock,
        Decimal.parse('-1.250'),
      );
    });
  });
}
