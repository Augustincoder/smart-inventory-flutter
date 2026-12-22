import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_inventory_app/data/local/app_database.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('ProductDao & SyncDao (In-Memory Drift)', () {
    test('preserves exact Decimal precision and null costPrice for cashier', () async {
      final now = DateTime.now().toUtc();
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'prod-1',
          name: 'Olma (Qizil)',
          unitType: 'kg',
          packageQty: Decimal.parse('1.000'),
          costPrice: const Value(null),
          sellingPrice: Decimal.parse('14500.00'),
          minStock: Decimal.parse('5.000'),
          serverStock: Decimal.parse('12.345'),
          updatedAt: now,
        ),
      ]);

      final items = await db.productDao.watchActiveProducts().first;
      expect(items, hasLength(1));
      expect(items.first.product.costPrice, isNull);
      expect(items.first.product.serverStock, Decimal.parse('12.345'));
      expect(items.first.effectiveStock, Decimal.parse('12.345'));
    });

    test('optimistic stock projection combines serverStock + pending_deltas without mutating serverStock', () async {
      final now = DateTime.now().toUtc();
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'prod-1',
          barcode: const Value('4780012345678'),
          name: 'Coca-Cola 1.5L',
          unitType: 'pcs',
          packageQty: Decimal.parse('6.000'),
          costPrice: Value(Decimal.parse('11500.00')),
          sellingPrice: Decimal.parse('14000.00'),
          minStock: Decimal.parse('12.000'),
          serverStock: Decimal.parse('24.000'),
          updatedAt: now,
        ),
      ]);

      await db.syncDao.enqueueEventWithDeltas(
        event: SyncOutboxCompanion.insert(
          eventId: 'evt-1',
          eventType: 'sale',
          payloadJson: '{}',
          occurredAt: now,
          createdAt: now,
        ),
        deltas: [
          PendingStockDeltasCompanion.insert(
            eventId: 'evt-1',
            productId: 'prod-1',
            delta: Decimal.parse('-2.500'),
          ),
        ],
      );

      final beforeSync = await db.productDao.findByCode('4780012345678');
      expect(beforeSync, isNotNull);
      expect(beforeSync!.product.serverStock, Decimal.parse('24.000'));
      expect(beforeSync.effectiveStock, Decimal.parse('21.500'));
      expect(await db.syncDao.getUnsyncedCount(), 1);

      await db.syncDao.markEventSynced('evt-1');
      // SYNC-03: without updatedProducts or pull, delta stays 'awaiting_pull'
      // so effectiveStock never reverts to stale serverStock (24.000).
      final afterAckBeforePull = await db.productDao.findByCode('4780012345678');
      expect(afterAckBeforePull!.effectiveStock, Decimal.parse('21.500'));
      expect(await db.syncDao.getUnsyncedCount(), 0);

      await db.syncDao.applyPullSnapshot(
        categories: const [],
        products: [
          LocalProductsCompanion.insert(
            id: 'prod-1',
            barcode: const Value('4780012345678'),
            name: 'Coca-Cola 1.5L',
            unitType: 'pcs',
            packageQty: Decimal.parse('6.000'),
            costPrice: Value(Decimal.parse('11500.00')),
            sellingPrice: Decimal.parse('14000.00'),
            minStock: Decimal.parse('12.000'),
            serverStock: Decimal.parse('21.500'),
            updatedAt: now.add(const Duration(seconds: 5)),
          ),
        ],
        serverTime: now.add(const Duration(seconds: 5)),
        syncedAt: now.add(const Duration(seconds: 5)),
      );
      final afterPull = await db.productDao.findByCode('4780012345678');
      expect(afterPull!.product.serverStock, Decimal.parse('21.500'));
      expect(afterPull.effectiveStock, Decimal.parse('21.500'));
      expect(await db.select(db.pendingStockDeltas).get(), isEmpty);
    });

    test('markEventFailed keeps outbox row as failed and removes optimistic deltas', () async {
      final now = DateTime.now().toUtc();
      await db.productDao.upsertProducts([
        LocalProductsCompanion.insert(
          id: 'prod-2',
          name: 'Shakar',
          unitType: 'kg',
          packageQty: Decimal.parse('1.000'),
          sellingPrice: Decimal.parse('16000.00'),
          minStock: Decimal.parse('10.000'),
          serverStock: Decimal.parse('50.000'),
          updatedAt: now,
        ),
      ]);

      await db.syncDao.enqueueEventWithDeltas(
        event: SyncOutboxCompanion.insert(
          eventId: 'evt-fail',
          eventType: 'receipt',
          payloadJson: '{}',
          occurredAt: now,
          createdAt: now,
        ),
        deltas: [
          PendingStockDeltasCompanion.insert(
            eventId: 'evt-fail',
            productId: 'prod-2',
            delta: Decimal.parse('10.000'),
          ),
        ],
      );

      await db.syncDao.markEventFailed(
        'evt-fail',
        errorCode: 'FORBIDDEN',
        errorMessage: 'Ruxsat yoq',
      );

      final item = await db.productDao.watchProductById('prod-2').first;
      expect(item!.effectiveStock, Decimal.parse('50.000'));
      expect(await db.syncDao.getUnsyncedCount(), 1);

      final counts = await db.syncDao.watchOutboxCounts().first;
      expect(counts.pending, 0);
      expect(counts.failed, 1);

      await db.clearAllTables();
      expect(await db.syncDao.getUnsyncedCount(), 0);
      expect(await db.productDao.watchActiveProducts().first, isEmpty);
    });
  });
}
