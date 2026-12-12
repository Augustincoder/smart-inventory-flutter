import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';
import 'package:smart_inventory_app/data/remote/sales_api.dart';
import 'package:smart_inventory_app/data/remote/sync_api.dart';
import 'package:smart_inventory_app/features/inventory/domain/receipt_models.dart';

void main() {
  group('SyncDao.applyPushResults atomic updatedProducts', () {
    test('updates serverStock from negative -2 to +8 while clearing pending deltas', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final now = DateTime.now().toUtc();
      const prodId = 'prod-neg-1';
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: prodId,
          name: 'Coca-Cola 1.5L',
          unitType: 'pcs',
          packageQty: Decimal.parse('6.000'),
          costPrice: Value(Decimal.parse('10000.00')),
          sellingPrice: Decimal.parse('14000.00'),
          minStock: Decimal.parse('5.000'),
          serverStock: Decimal.parse('-2.000'),
          updatedAt: now,
        ),
      ]);

      const evtId = 'evt-receipt-1';
      await db.syncDao.enqueueEventWithDeltas(
        event: SyncOutboxCompanion.insert(
          eventId: evtId,
          eventType: 'receipt',
          payloadJson: '{}',
          occurredAt: now,
          createdAt: now,
        ),
        deltas: [
          PendingStockDeltasCompanion.insert(
            eventId: evtId,
            productId: prodId,
            delta: Decimal.parse('10.000'),
          ),
        ],
      );

      final optimistic =
          (await db.productDao.watchProductById(prodId).first)!;
      expect(optimistic.effectiveStock, Decimal.parse('8.000'));

      final updatedFromServer = SyncProductDto(
        id: prodId,
        name: 'Coca-Cola 1.5L',
        unitType: 'pcs',
        packageName: 'blok',
        packageQty: Decimal.parse('6.000'),
        sellingPrice: Decimal.parse('14000.00'),
        costPrice: Decimal.parse('11000.00'),
        minStock: Decimal.parse('5.000'),
        currentStock: Decimal.parse('8.000'),
        isQuickPick: false,
        version: 2,
        updatedAt: now.add(const Duration(seconds: 1)),
      );

      await db.syncDao.applyPushResults(
        [
          const SyncEventResultDto(
            eventId: evtId,
            status: 'applied',
            warnings: [],
          ),
        ],
        updatedProducts: [updatedFromServer.toCompanion()],
      );

      final afterSync =
          (await db.productDao.watchProductById(prodId).first)!;
      expect(afterSync.product.serverStock, Decimal.parse('8.000'));
      expect(afterSync.effectiveStock, Decimal.parse('8.000'));
      expect(await db.syncDao.getUnsyncedCount(), 0);
    });
  });

  group('ReceiptLineDraft packageQtyOverride', () {
    test('computes resolvedBaseQty, resolvedUnitCost, and toSyncPayloadJson with override', () {
      final draft = ReceiptLineDraft(
        productId: 'p-1',
        productName: 'Suv 1L',
        unitType: 'pcs',
        packageName: 'blok',
        packageQty: Decimal.parse('6.000'),
        packageQtyOverride: Decimal.parse('12.000'),
        inputMode: ReceiptInputMode.package,
        inputQty: Decimal.parse('5.000'),
        inputCost: Decimal.parse('60000.00'),
      );

      expect(draft.effectivePackageQty, Decimal.parse('12.000'));
      expect(draft.resolvedBaseQty, Decimal.parse('60.000'));
      expect(draft.lineCost, Decimal.parse('300000.00'));
      expect(draft.resolvedUnitCost, Decimal.parse('5000.00'));

      final json = draft.toSyncPayloadJson();
      expect(json['input_mode'], 'package');
      expect(json['input_qty'], '5.000');
      expect(json['input_cost'], '60000.00');
      expect(json['package_qty_override'], '12.000');
    });
  });

  group('RemoteSaleDto RBAC parsing', () {
    test('parses cashier response with null cost fields and owner response with costs', () {
      final cashierSale = RemoteSaleDto.fromJson(<String, dynamic>{
        'id': 'sale-1',
        'cashier_id': 'u-1',
        'cashier_name': 'Ali Sotuvchi',
        'device_id': 'android-01',
        'total_amount': '28000.00',
        'payment_type': 'cash',
        'note': 'Akmal aka',
        'is_returned': false,
        'sold_at': '2026-12-12T10:00:00Z',
        'synced_at': '2026-12-12T10:00:01Z',
        'items': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'si-1',
            'product_id': 'p-1',
            'product_name': 'Coca-Cola 1.5L',
            'unit_type': 'pcs',
            'quantity': '2.000',
            'returned_quantity': '0.000',
            'unit_price': '14000.00',
            'line_total': '28000.00',
          },
        ],
      });

      expect(cashierSale.cashierName, 'Ali Sotuvchi');
      expect(cashierSale.totalCost, isNull);
      expect(cashierSale.items.first.productName, 'Coca-Cola 1.5L');
      expect(cashierSale.items.first.unitCostSnapshot, isNull);

      final ownerSale = RemoteSaleDto.fromJson(<String, dynamic>{
        'id': 'sale-1',
        'cashier_id': 'u-1',
        'cashier_name': 'Ali Sotuvchi',
        'device_id': 'android-01',
        'total_amount': '28000.00',
        'total_cost': '20000.00',
        'payment_type': 'cash',
        'is_returned': false,
        'sold_at': '2026-12-12T10:00:00Z',
        'synced_at': '2026-12-12T10:00:01Z',
        'items': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'si-1',
            'product_id': 'p-1',
            'product_name': 'Coca-Cola 1.5L',
            'unit_type': 'pcs',
            'quantity': '2.000',
            'returned_quantity': '0.000',
            'unit_price': '14000.00',
            'unit_cost_snapshot': '10000.00',
            'line_total': '28000.00',
          },
        ],
      });

      expect(ownerSale.totalCost, Decimal.parse('20000.00'));
      expect(
        ownerSale.items.first.unitCostSnapshot,
        Decimal.parse('10000.00'),
      );
    });
  });
}
