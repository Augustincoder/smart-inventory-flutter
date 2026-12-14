import 'package:flutter_test/flutter_test.dart';
import 'package:smart_inventory_app/features/scanner/domain/barcode_payload.dart';

void main() {
  group('BarcodePayload', () {
    test('accepts standard 1D retail barcodes', () {
      expect(BarcodePayload.isRetailBarcode('4780012345678'), isTrue);
      expect(BarcodePayload.isRetailBarcode('12345670'), isTrue);
      expect(BarcodePayload.isRetailBarcode('SKU-1234'), isTrue);
      expect(BarcodePayload.isRetailBarcode('ABC 123'), isTrue);
    });

    test('rejects QR URLs, bare domains, sentences, JSON, and oversized digits', () {
      expect(BarcodePayload.isRetailBarcode('https://uzum.uz/p/123'), isFalse);
      expect(BarcodePayload.isRetailBarcode('t.me/smart_ombor'), isFalse);
      expect(BarcodePayload.isRetailBarcode('uzum.uz/product/1'), isFalse);
      expect(
        BarcodePayload.isRetailBarcode('Asl mahsulot sifat kafolati'),
        isFalse,
      );
      expect(BarcodePayload.isRetailBarcode('{"id":1}'), isFalse);
      expect(BarcodePayload.isRetailBarcode('1' * 21), isFalse);
      expect(BarcodePayload.isRetailBarcode('A' * 65), isFalse);
    });

    test('selectFromCandidates prioritizes 1D barcode over nearby QR payload', () {
      final decision = BarcodePayload.selectFromCandidates(const [
        BarcodeCandidate(raw: 'https://t.me/promo_link', is1D: false),
        BarcodeCandidate(raw: '4780012345678', is1D: true),
      ]);

      expect(decision.acceptedCode, '4780012345678');
      expect(decision.rejectionHint, isNull);
    });

    test('selectFromCandidates rejects QR-only frame unless allowQr is true', () {
      const candidates = [
        BarcodeCandidate(raw: 'https://t.me/promo_link', is1D: false),
      ];

      final blocked = BarcodePayload.selectFromCandidates(candidates);
      expect(blocked.acceptedCode, isNull);
      expect(blocked.rejectionHint, isNotNull);

      final allowed = BarcodePayload.selectFromCandidates(
        candidates,
        allowQr: true,
      );
      expect(allowed.acceptedCode, 'https://t.me/promo_link');
      expect(allowed.rejectionHint, isNull);
    });
  });
}
