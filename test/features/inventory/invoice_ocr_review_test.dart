import 'dart:typed_data';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:smart_inventory_app/data/remote/inventory_api.dart';
import 'package:smart_inventory_app/features/inventory/domain/invoice_review_models.dart';
import 'package:smart_inventory_app/features/inventory/domain/receipt_models.dart';

class MockDio extends Mock implements Dio {}

void main() {
  setUpAll(() {
    registerFallbackValue(Options());
  });

  group('ParsedInvoiceDto & InvoiceReviewLine', () {
    test('parses exact Decimal fields and builds InvoiceReviewLine cleanly', () {
      final dto = ParsedInvoiceDto.fromJson(<String, dynamic>{
        'supplier_note': 'Qo\'yliq Ulgurji • № 104',
        'invoice_date': '2026-12-12',
        'extracted_grand_total': '260000.00',
        'computed_grand_total': '260000.00',
        'warnings': <String>['Tekshirish tavsiya etiladi'],
        'items': <Map<String, dynamic>>[
          <String, dynamic>{
            'raw_name': 'Kola 1.5L blok',
            'matched_product_id': 'prod-1',
            'matched_product_name': 'Coca-Cola 1.5L',
            'matched_unit_type': 'pcs',
            'matched_package_name': 'blok',
            'matched_package_qty': '6.000',
            'matched_selling_price': '14000.00',
            'matched_cost_price': '10000.00',
            'input_mode': 'package',
            'input_qty': '2.000',
            'input_cost': '90000.00',
            'line_total': '180000.00',
            'confidence': 'high',
            'warning': null,
          },
          <String, dynamic>{
            'raw_name': 'Noma\'lum pechenye',
            'matched_product_id': null,
            'input_mode': 'unit',
            'input_qty': '10.000',
            'input_cost': '8000.00',
            'line_total': '80000.00',
            'confidence': 'low',
            'warning': 'Bog\'lanmagan',
          },
        ],
      });

      expect(dto.supplierNote, 'Qo\'yliq Ulgurji • № 104');
      expect(dto.computedGrandTotal, Decimal.parse('260000.00'));
      expect(dto.warnings, hasLength(1));
      expect(dto.items, hasLength(2));

      final matchedLine = InvoiceReviewLine.fromDto(dto.items[0], lineKey: 'k1');
      expect(matchedLine.isMatched, isTrue);
      expect(matchedLine.resolvedBaseQty, Decimal.parse('12.000'));
      expect(matchedLine.lineCost, Decimal.parse('180000.00'));
      expect(matchedLine.resolvedUnitCost, Decimal.parse('15000.00'));
      expect(matchedLine.costAboveSelling, isTrue);

      final draft = matchedLine.toReceiptLineDraft();
      expect(draft.productId, 'prod-1');
      expect(draft.inputMode, ReceiptInputMode.package);
      expect(draft.resolvedBaseQty, Decimal.parse('12.000'));

      final unmatchedLine = InvoiceReviewLine.fromDto(
        dto.items[1],
        lineKey: 'k2',
      );
      expect(unmatchedLine.isMatched, isFalse);
      expect(() => unmatchedLine.toReceiptLineDraft(), throwsStateError);
    });
  });

  group('InventoryApi.parseInvoiceImage', () {
    test('uploads multipart image to /api/v1/inventory/receipts/parse-invoice', () async {
      final dio = MockDio();
      when(
        () => dio.post<Map<String, dynamic>>(
          '/api/v1/inventory/receipts/parse-invoice',
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(
            path: '/api/v1/inventory/receipts/parse-invoice',
          ),
          statusCode: 200,
          data: <String, dynamic>{
            'supplier_note': 'Bozor',
            'computed_grand_total': '50000.00',
            'warnings': <String>[],
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'raw_name': 'Choy',
                'matched_product_id': 'p1',
                'matched_product_name': 'Choy 100g',
                'matched_unit_type': 'pcs',
                'matched_package_qty': '1.000',
                'input_mode': 'unit',
                'input_qty': '5.000',
                'input_cost': '10000.00',
                'line_total': '50000.00',
                'confidence': 'high',
              },
            ],
          },
        ),
      );

      final api = InventoryApi(dio);
      final parsed = await api.parseInvoiceImage(
        bytes: Uint8List.fromList([0xff, 0xd8, 0xff]),
        filename: 'invoice.jpg',
        mimeType: 'image/jpeg',
      );

      expect(parsed.supplierNote, 'Bozor');
      expect(parsed.computedGrandTotal, Decimal.parse('50000.00'));
      expect(parsed.items, hasLength(1));
      expect(parsed.items.first.matchedProductId, 'p1');
    });
  });
}
