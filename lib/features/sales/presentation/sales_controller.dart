import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../data/local/app_database.dart';
import '../../../sync/sync_engine.dart';

class SalesOperationException implements Exception {
  const SalesOperationException(this.message);

  final String message;

  @override
  String toString() => 'SalesOperationException: $message';
}

class ReturnLineInput {
  const ReturnLineInput({
    required this.saleItemId,
    required this.productId,
    required this.quantity,
  });

  final String saleItemId;
  final String productId;
  final Decimal quantity;
}

final recentSalesProvider = StreamProvider<List<LocalSale>>((ref) {
  return ref.watch(appDatabaseProvider).salesDao.watchRecentSales();
});

final saleDetailProvider = StreamProvider.family<LocalSale?, String>((
  ref,
  saleId,
) {
  return ref.watch(appDatabaseProvider).salesDao.watchSaleById(saleId);
});

final saleItemsProvider = StreamProvider.family<List<LocalSaleItem>, String>((
  ref,
  saleId,
) {
  return ref.watch(appDatabaseProvider).salesDao.watchSaleItems(saleId);
});

final salesControllerProvider = Provider<SalesController>(SalesController.new);

class SalesController {
  SalesController(this._ref);

  static const _uuid = Uuid();
  final Ref _ref;

  /// Records a partial or full return offline-first with strict quantity bounds.
  Future<String> submitReturn({
    required String saleId,
    required List<ReturnLineInput> lines,
    String? note,
  }) async {
    if (lines.isEmpty) {
      throw const SalesOperationException(AppStringsUz.returnSelectAtLeastOne);
    }

    final db = _ref.read(appDatabaseProvider);
    final existingItems = await db.salesDao.getSaleItems(saleId);
    final itemsById = <String, LocalSaleItem>{
      for (final item in existingItems) item.id: item,
    };

    final updates = <({String saleItemId, Decimal newReturnedQuantity})>[];
    final payloadItems = <Map<String, dynamic>>[];
    final deltaByProduct = <String, Decimal>{};

    for (final line in lines) {
      final qty = DecimalUtils.roundQty(line.quantity);
      if (qty <= Decimal.zero) {
        throw const SalesOperationException(AppStringsUz.writeOffInvalidQty);
      }

      final existing = itemsById[line.saleItemId];
      if (existing == null) {
        throw const SalesOperationException('Chek satri topilmadi');
      }

      final newReturned = DecimalUtils.roundQty(existing.returnedQuantity + qty);
      if (newReturned > existing.quantity) {
        throw const SalesOperationException(AppStringsUz.returnQuantityExceeded);
      }

      updates.add((
        saleItemId: existing.id,
        newReturnedQuantity: newReturned,
      ));
      payloadItems.add(<String, dynamic>{
        'product_id': existing.productId,
        'quantity': DecimalUtils.toApiQtyString(qty),
      });
      deltaByProduct[existing.productId] =
          (deltaByProduct[existing.productId] ?? Decimal.zero) + qty;
    }

    final eventId = _uuid.v4();
    final nowUtc = DateTime.now().toUtc();
    final cleanedNote = note?.trim();
    final finalNote =
        cleanedNote == null || cleanedNote.isEmpty ? null : cleanedNote;

    final payload = <String, dynamic>{
      'sale_id': saleId,
      'note': finalNote,
      'items': payloadItems,
    };

    final deltas = deltaByProduct.entries
        .map(
          (entry) => PendingStockDeltasCompanion.insert(
            eventId: eventId,
            productId: entry.key,
            delta: DecimalUtils.roundQty(entry.value),
          ),
        )
        .toList(growable: false);

    await db.salesDao.recordOfflineReturn(
      saleId: saleId,
      itemUpdates: updates,
      outboxEvent: SyncOutboxCompanion.insert(
        eventId: eventId,
        eventType: 'return',
        payloadJson: jsonEncode(payload),
        occurredAt: nowUtc,
        createdAt: nowUtc,
      ),
      deltas: deltas,
    );

    unawaited(_ref.read(syncEngineProvider.notifier).syncNow());
    return eventId;
  }

  /// Records an offline write-off (`spisaniya`) with mandatory reason and negative delta.
  Future<String> submitWriteOff({
    required String productId,
    required Decimal quantity,
    required String note,
  }) async {
    final cleanedNote = note.trim();
    if (cleanedNote.isEmpty) {
      throw const SalesOperationException(AppStringsUz.writeOffReasonRequired);
    }

    final qty = DecimalUtils.roundQty(quantity);
    if (qty <= Decimal.zero) {
      throw const SalesOperationException(AppStringsUz.writeOffInvalidQty);
    }

    final db = _ref.read(appDatabaseProvider);
    final eventId = _uuid.v4();
    final nowUtc = DateTime.now().toUtc();

    final payload = <String, dynamic>{
      'product_id': productId,
      'quantity': DecimalUtils.toApiQtyString(qty),
      'note': cleanedNote,
    };

    await db.salesDao.recordOfflineWriteOff(
      outboxEvent: SyncOutboxCompanion.insert(
        eventId: eventId,
        eventType: 'write_off',
        payloadJson: jsonEncode(payload),
        occurredAt: nowUtc,
        createdAt: nowUtc,
      ),
      delta: PendingStockDeltasCompanion.insert(
        eventId: eventId,
        productId: productId,
        delta: -qty,
      ),
    );

    unawaited(_ref.read(syncEngineProvider.notifier).syncNow());
    return eventId;
  }
}
