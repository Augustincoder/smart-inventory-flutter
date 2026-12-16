import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/device_id.dart';
import '../../../data/local/app_database.dart';
import '../../../data/remote/inventory_api.dart';
import '../../../sync/sync_engine.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/receipt_models.dart';

enum ReceiptSubmitStatus { synced, queuedOffline, syncError }

class ReceiptSubmitResult {
  const ReceiptSubmitResult({
    required this.eventId,
    required this.status,
    this.errorMessage,
  });

  final String eventId;
  final ReceiptSubmitStatus status;
  final String? errorMessage;
}

class InventoryOperationException implements Exception {
  const InventoryOperationException(this.message);

  final String message;

  @override
  String toString() => 'InventoryOperationException: $message';
}

final inventoryControllerProvider = Provider<InventoryController>(
  InventoryController.new,
);

class InventoryController {
  InventoryController(this._ref);

  static const _uuid = Uuid();
  final Ref _ref;

  void _requireOwner() {
    final user = _ref.read(authControllerProvider).user;
    if (user?.role != UserRole.owner) {
      throw const InventoryOperationException(
        AppStringsUz.ownerOnlyActionError,
      );
    }
  }

  /// Enqueues an offline-first `receipt` event + positive stock deltas atomically,
  /// then awaits an immediate sync attempt so the caller knows whether it synced.
  Future<ReceiptSubmitResult> submitOfflineReceipt({
    required List<ReceiptLineDraft> lines,
    String? supplierNote,
    String paymentStatus = 'paid',
    Decimal? paidAmount,
  }) async {
    if (lines.isEmpty) {
      throw const InventoryOperationException(
        'Kirim uchun kamida bitta tovar tanlang',
      );
    }

    final isOwner = _ref.read(authControllerProvider).user?.role == UserRole.owner;
    final sanitizedLines = isOwner
        ? lines
        : lines
              .map(
                (l) => ReceiptLineDraft(
                  productId: l.productId,
                  productName: l.productName,
                  unitType: l.unitType,
                  packageName: l.packageName,
                  packageQty: l.packageQty,
                  packageQtyOverride: l.packageQtyOverride,
                  inputMode: l.inputMode,
                  inputQty: l.inputQty,
                  inputCost: l.inputCost,
                  expiryDate: l.expiryDate,
                  newSellingPrice: null,
                ),
              )
              .toList(growable: false);
    final effectivePaymentStatus = isOwner ? paymentStatus : 'paid';
    final effectivePaidAmount = isOwner ? paidAmount : null;

    final deltaByProduct = <String, Decimal>{};
    var totalCost = Decimal.zero;
    for (final line in sanitizedLines) {
      if (DecimalUtils.roundQty(line.inputQty) <= Decimal.zero) {
        throw const InventoryOperationException(
          'Kirim miqdori 0 dan katta bo\'lishi kerak',
        );
      }
      if (line.inputCost < Decimal.zero) {
        throw const InventoryOperationException(
          'Tannarx manfiy bo\'lishi mumkin emas',
        );
      }
      totalCost += line.lineCost;
      deltaByProduct[line.productId] =
          (deltaByProduct[line.productId] ?? Decimal.zero) +
          line.resolvedBaseQty;
    }
    totalCost = DecimalUtils.roundMoney(totalCost);

    if (effectivePaymentStatus == 'partial') {
      final roundedPaid = effectivePaidAmount == null
          ? null
          : DecimalUtils.roundMoney(effectivePaidAmount);
      if (roundedPaid == null ||
          roundedPaid <= Decimal.zero ||
          roundedPaid > totalCost) {
        throw const InventoryOperationException(
          'Qisman to\'lov summasi 0 dan katta va jami summadan oshmasligi kerak',
        );
      }
    }

    final db = _ref.read(appDatabaseProvider);
    final eventId = _uuid.v4();
    final nowUtc = DateTime.now().toUtc();
    final cleanedNote = supplierNote?.trim();
    final finalNote =
        cleanedNote == null || cleanedNote.isEmpty ? null : cleanedNote;

    final payload = <String, dynamic>{
      'supplier_note': finalNote,
      'payment_status': effectivePaymentStatus,
      if (effectivePaymentStatus == 'partial' && effectivePaidAmount != null)
        'paid_amount': DecimalUtils.toApiMoneyString(effectivePaidAmount),
      'items': sanitizedLines
          .map((l) => l.toSyncPayloadJson())
          .toList(growable: false),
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

    await db.syncDao.enqueueEventWithDeltas(
      event: SyncOutboxCompanion.insert(
        eventId: eventId,
        eventType: 'receipt',
        payloadJson: jsonEncode(payload),
        occurredAt: nowUtc,
        createdAt: nowUtc,
      ),
      deltas: deltas,
    );

    try {
      await _ref
          .read(syncEngineProvider.notifier)
          .syncNow()
          .timeout(const Duration(seconds: 12));
    } catch (_) {}

    final outboxRow = await db.syncDao.getOutboxEvent(eventId);
    if (outboxRow == null) {
      return ReceiptSubmitResult(
        eventId: eventId,
        status: ReceiptSubmitStatus.synced,
      );
    }
    if (outboxRow.status == 'failed') {
      return ReceiptSubmitResult(
        eventId: eventId,
        status: ReceiptSubmitStatus.syncError,
        errorMessage: outboxRow.lastErrorMessage,
      );
    }
    return ReceiptSubmitResult(
      eventId: eventId,
      status: ReceiptSubmitStatus.queuedOffline,
    );
  }

  /// Submits an online stocktaking adjustment (`POST /api/v1/inventory/adjustments`)
  /// and triggers `syncNow()` to refresh `serverStock`.
  Future<AdjustmentResponseDto> submitStocktakingAdjustment({
    required String productId,
    required Decimal actualQty,
    required String note,
  }) async {
    _requireOwner();

    final cleanedNote = note.trim();
    if (cleanedNote.isEmpty) {
      throw const InventoryOperationException('Reviziya izohi majburiy');
    }

    final roundedActual = DecimalUtils.roundQty(actualQty);
    if (roundedActual < Decimal.zero) {
      throw const InventoryOperationException(
        'Haqiqiy qoldiq manfiy bo\'lishi mumkin emas',
      );
    }

    // Push any pending offline sales/receipts/write-offs BEFORE stocktaking so
    // server current_stock matches the counted baseline and never double-applies.
    await _ref.read(syncEngineProvider.notifier).syncNow();
    final db = _ref.read(appDatabaseProvider);
    final remainingUnsynced = await db.syncDao.getUnsyncedCount();
    if (remainingUnsynced > 0) {
      throw const InventoryOperationException(
        'Reviziya qilishdan oldin sinxronlanmagan hodisalarni yuboring',
      );
    }

    final api = _ref.read(inventoryApiProvider);
    final deviceId = _ref.read(deviceIdProvider);

    final result = await api.createAdjustment(
      idempotencyKey: 'adj-${_uuid.v4()}',
      productId: productId,
      actualQty: roundedActual,
      note: cleanedNote,
      deviceId: deviceId,
      occurredAt: DateTime.now().toUtc(),
    );

    await _ref.read(syncEngineProvider.notifier).syncNow();
    return result;
  }
}
