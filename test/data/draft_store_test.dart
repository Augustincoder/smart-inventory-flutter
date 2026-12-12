import 'package:decimal/decimal.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/local/draft_store.dart';
import 'package:smart_inventory_app/features/inventory/domain/receipt_models.dart';

void main() {
  group('DraftStore (SQLite-backed form drafts)', () {
    late AppDatabase db;
    late DraftStore store;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = DraftStore(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('saves, loads, overwrites and deletes a draft', () async {
      expect(await store.load('product_form:new'), isNull);

      await store.save('product_form:new', {
        'name': 'Olma',
        'sellingPrice': '14 500',
      });
      final loaded = await store.load('product_form:new');
      expect(loaded, isNotNull);
      expect(loaded!['name'], 'Olma');
      expect(loaded['sellingPrice'], '14 500');

      await store.save('product_form:new', {
        'name': 'Nok',
        'sellingPrice': '20 000',
      });
      expect((await store.load('product_form:new'))!['name'], 'Nok');

      await store.delete('product_form:new');
      expect(await store.load('product_form:new'), isNull);
    });

    test('drops corrupt JSON instead of throwing', () async {
      await db
          .into(db.formDrafts)
          .insert(
            FormDraftsCompanion.insert(
              draftKey: 'broken',
              payloadJson: '{not json',
              updatedAt: DateTime.now().toUtc(),
            ),
          );

      expect(await store.load('broken'), isNull);
      expect(await store.load('broken'), isNull);
    });

    test('ReceiptLineDraft JSON round-trip preserves exact decimals', () {
      final original = ReceiptLineDraft(
        productId: 'p1',
        productName: 'Olma',
        unitType: 'kg',
        packageName: 'Qop',
        packageQty: Decimal.parse('25'),
        inputMode: ReceiptInputMode.package,
        inputQty: Decimal.parse('2'),
        inputCost: Decimal.parse('14500.50'),
        expiryDate: DateTime(2027, 1, 31),
        newSellingPrice: Decimal.parse('20000'),
      );

      final restored = ReceiptLineDraft.fromDraftJson(original.toDraftJson());

      expect(restored.productId, 'p1');
      expect(restored.productName, 'Olma');
      expect(restored.unitType, 'kg');
      expect(restored.packageName, 'Qop');
      expect(restored.packageQty, Decimal.parse('25'));
      expect(restored.inputMode, ReceiptInputMode.package);
      expect(restored.inputQty, Decimal.parse('2'));
      expect(restored.inputCost, Decimal.parse('14500.50'));
      expect(restored.expiryDate, DateTime(2027, 1, 31));
      expect(restored.newSellingPrice, Decimal.parse('20000'));
      expect(restored.resolvedBaseQty, Decimal.parse('50'));
    });
  });
}
