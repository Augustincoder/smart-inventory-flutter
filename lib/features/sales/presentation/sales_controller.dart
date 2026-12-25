import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_strings_uz.dart';
import '../../../core/utils/business_clock.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/device_id.dart';
import '../../../core/utils/quantity_policy.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/daos/sales_dao.dart';
import '../../../data/remote/sales_api.dart';
import '../../../sync/sync_engine.dart';
import '../../auth/presentation/auth_controller.dart';

enum SalesPeriod {
  today('Bugun'),
  yesterday('Kecha'),
  days7('7 kun'),
  days30('30 kun'),
  custom('Ixtiyoriy');

  const SalesPeriod(this.label);
  final String label;

  static SalesPeriod parse(String? raw) {
    for (final p in SalesPeriod.values) {
      if (p.name == raw) return p;
    }
    return SalesPeriod.today;
  }
}

class SalesHistoryFilterState {
  const SalesHistoryFilterState({
    this.period = SalesPeriod.today,
    this.customFrom,
    this.customTo,
    this.paymentFilter,
    this.searchQuery = '',
  });

  final SalesPeriod period;
  final DateTime? customFrom;
  final DateTime? customTo;
  final String? paymentFilter;
  final String searchQuery;

  SalesHistoryFilterState copyWith({
    SalesPeriod? period,
    DateTime? customFrom,
    DateTime? customTo,
    bool clearCustomRange = false,
    String? paymentFilter,
    bool clearPaymentFilter = false,
    String? searchQuery,
  }) {
    return SalesHistoryFilterState(
      period: period ?? this.period,
      customFrom: clearCustomRange ? null : (customFrom ?? this.customFrom),
      customTo: clearCustomRange ? null : (customTo ?? this.customTo),
      paymentFilter: clearPaymentFilter
          ? null
          : (paymentFilter ?? this.paymentFilter),
      searchQuery: searchQuery ?? this.searchQuery,
    );
  }
}

class SalesHistoryFilterNotifier extends Notifier<SalesHistoryFilterState> {
  @override
  SalesHistoryFilterState build() {
    ref.watch(authControllerProvider.select((s) => s.user?.id));
    return const SalesHistoryFilterState();
  }

  void setPeriod(
    SalesPeriod period, {
    DateTime? customFrom,
    DateTime? customTo,
  }) {
    state = state.copyWith(
      period: period,
      customFrom: period == SalesPeriod.custom ? customFrom : null,
      customTo: period == SalesPeriod.custom ? customTo : null,
    );
  }

  void setPaymentFilter(String? paymentFilter) {
    final normalized = paymentFilter != null && paymentFilter.isNotEmpty
        ? paymentFilter
        : null;
    state = state.copyWith(
      paymentFilter: normalized,
      clearPaymentFilter: normalized == null,
    );
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void clearFilters() {
    state = state.copyWith(clearPaymentFilter: true, searchQuery: '');
  }

  void applyInitialRouteFilters({
    String? initialPeriod,
    String? initialPayment,
    String? initialDateFrom,
    String? initialDateTo,
  }) {
    final parsedPeriod = SalesPeriod.parse(initialPeriod);
    final normalizedPayment =
        initialPayment != null && initialPayment.isNotEmpty
        ? initialPayment
        : null;
    final parsedFrom =
        parsedPeriod == SalesPeriod.custom
            ? BusinessClock.tryParseIsoDate(initialDateFrom)
            : null;
    final parsedTo =
        parsedPeriod == SalesPeriod.custom
            ? BusinessClock.tryParseIsoDate(initialDateTo)
            : null;
    state = state.copyWith(
      period: parsedPeriod,
      customFrom: parsedFrom,
      customTo: parsedTo,
      clearCustomRange:
          parsedPeriod != SalesPeriod.custom ||
          (parsedFrom == null && parsedTo == null),
      paymentFilter: normalizedPayment,
      clearPaymentFilter: normalizedPayment == null,
      searchQuery: '',
    );
  }
}

final salesHistoryFilterProvider =
    NotifierProvider<SalesHistoryFilterNotifier, SalesHistoryFilterState>(
      SalesHistoryFilterNotifier.new,
    );

class SalesOperationException implements Exception {
  const SalesOperationException(this.message);

  final String message;

  @override
  String toString() => 'SalesOperationException: $message';
}

class SaleRecordSummary {
  const SaleRecordSummary({
    required this.id,
    required this.totalAmount,
    this.totalCost,
    required this.paymentType,
    this.note,
    required this.soldAt,
    required this.syncStatus,
    this.cashierName,
    this.itemCount,
    this.isReturned = false,
    this.hasPartialReturn = false,
    this.isLocalOnly = false,
  });

  final String id;
  final Decimal totalAmount;
  final Decimal? totalCost;
  final String paymentType;
  final String? note;
  final DateTime soldAt;
  final String syncStatus;
  final String? cashierName;
  final int? itemCount;
  final bool isReturned;
  final bool hasPartialReturn;
  final bool isLocalOnly;

  String get shortId =>
      id.length >= 6 ? '#${id.substring(0, 6).toUpperCase()}' : '#$id';

  factory SaleRecordSummary.fromRemote(RemoteSaleDto dto) {
    final hasAnyReturn = dto.items.any((i) => i.returnedQuantity > Decimal.zero);
    return SaleRecordSummary(
      id: dto.id,
      totalAmount: dto.totalAmount,
      totalCost: dto.totalCost,
      paymentType: dto.paymentType,
      note: dto.note,
      soldAt: dto.soldAt,
      syncStatus: 'synced',
      cashierName: dto.cashierName,
      itemCount: dto.items.length,
      isReturned: dto.isReturned,
      hasPartialReturn: !dto.isReturned && hasAnyReturn,
      isLocalOnly: false,
    );
  }

  factory SaleRecordSummary.fromLocal(LocalSale local, {int? itemCount}) {
    return SaleRecordSummary(
      id: local.id,
      totalAmount: local.totalAmount,
      totalCost: null,
      paymentType: local.paymentType,
      note: local.note,
      soldAt: local.soldAt,
      syncStatus: local.syncStatus,
      itemCount: itemCount,
      isLocalOnly: true,
    );
  }

  factory SaleRecordSummary.fromLocalWithStatus(LocalSaleWithStatus entry) {
    final local = entry.sale;
    return SaleRecordSummary(
      id: local.id,
      totalAmount: local.totalAmount,
      totalCost: null,
      paymentType: local.paymentType,
      note: local.note,
      soldAt: local.soldAt,
      syncStatus: local.syncStatus,
      itemCount: entry.itemCount,
      isReturned: entry.isReturned,
      hasPartialReturn: entry.hasPartialReturn,
      isLocalOnly: true,
    );
  }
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

final recentSalesWithStatusProvider =
    StreamProvider<List<LocalSaleWithStatus>>((ref) {
      return ref
          .watch(appDatabaseProvider)
          .salesDao
          .watchRecentSalesWithStatus();
    });

final saleDetailProvider =
    StreamProvider.autoDispose.family<LocalSale?, String>((
      ref,
      saleId,
    ) {
      return ref.watch(appDatabaseProvider).salesDao.watchSaleById(saleId);
    });

final saleItemsProvider =
    StreamProvider.autoDispose.family<List<LocalSaleItem>, String>((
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

  /// Records a partial or full return offline-first with transactional quantity
  /// bounds validation (`SYNC-02`).
  Future<String> submitReturn({
    required String saleId,
    required List<ReturnLineInput> lines,
    String? note,
  }) async {
    if (lines.isEmpty) {
      throw const SalesOperationException(AppStringsUz.returnSelectAtLeastOne);
    }

    final requestedLines = <({String saleItemId, Decimal quantity})>[];
    for (final line in lines) {
      final qty = DecimalUtils.roundQty(line.quantity);
      if (qty <= Decimal.zero) {
        throw const SalesOperationException(AppStringsUz.writeOffInvalidQty);
      }
      requestedLines.add((saleItemId: line.saleItemId, quantity: qty));
    }

    final db = _ref.read(appDatabaseProvider);
    final eventId = _uuid.v4();
    final nowUtc = DateTime.now().toUtc();
    final cleanedNote = note?.trim();
    final finalNote =
        cleanedNote == null || cleanedNote.isEmpty ? null : cleanedNote;

    try {
      await db.salesDao.recordOfflineReturnValidated(
        saleId: saleId,
        eventId: eventId,
        requestedLines: requestedLines,
        finalNote: finalNote,
        occurredAt: nowUtc,
      );
    } on SalesReturnValidationException catch (e) {
      throw SalesOperationException(e.message);
    }

    unawaited(_ref.read(syncEngineProvider.notifier).syncNow());
    return eventId;
  }

  /// Submits a partial or full return directly to the server for remote-fetched sales.
  Future<RemoteSaleDto> submitRemoteReturn({
    required String saleId,
    required List<ReturnLineInput> lines,
    String? note,
    String? idempotencyKey,
  }) async {
    if (lines.isEmpty) {
      throw const SalesOperationException(AppStringsUz.returnSelectAtLeastOne);
    }

    final payloadItems = <Map<String, dynamic>>[];
    for (final line in lines) {
      final qty = DecimalUtils.roundQty(line.quantity);
      if (qty <= Decimal.zero) {
        throw const SalesOperationException(AppStringsUz.writeOffInvalidQty);
      }
      payloadItems.add(<String, dynamic>{
        'sale_item_id': line.saleItemId,
        'quantity': DecimalUtils.toApiQtyString(qty),
      });
    }

    final api = _ref.read(salesApiProvider);
    final deviceId = _ref.read(deviceIdProvider);
    final updated = await api.returnSale(
      saleId: saleId,
      idempotencyKey: idempotencyKey ?? 'ret-${_uuid.v4()}',
      deviceId: deviceId,
      items: payloadItems,
      note: note,
      occurredAt: DateTime.now().toUtc(),
    );
    unawaited(_ref.read(syncEngineProvider.notifier).syncNow());
    return updated;
  }

  /// Records an offline write-off (`hisobdan chiqarish`) with mandatory reason and negative delta.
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
    final productEntry = await db.productDao
        .watchProductById(productId)
        .first;
    if (productEntry != null) {
      final qtyError = QuantityPolicy.validate(
        productEntry.product.unitType,
        qty,
      );
      if (qtyError != null) {
        throw SalesOperationException(qtyError);
      }
    }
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
