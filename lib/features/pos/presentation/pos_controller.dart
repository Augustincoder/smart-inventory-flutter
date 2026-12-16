import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/decimal_utils.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../../sync/sync_engine.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/pos_models.dart';

class PosState {
  const PosState({
    this.items = const <CartItem>[],
    this.heldCarts = const <HeldCart>[],
    this.searchQuery = '',
    this.isCheckingOut = false,
  });

  final List<CartItem> items;
  final List<HeldCart> heldCarts;
  final String searchQuery;
  final bool isCheckingOut;

  Decimal get totalAmount {
    var sum = Decimal.zero;
    for (final item in items) {
      sum += item.lineTotal;
    }
    return DecimalUtils.roundMoney(sum);
  }

  int get totalLineCount => items.length;

  Set<String> get negativeStockProductIds {
    final qtyByProduct = <String, Decimal>{};
    final stockByProduct = <String, Decimal>{};
    for (final item in items) {
      qtyByProduct[item.product.id] =
          (qtyByProduct[item.product.id] ?? Decimal.zero) + item.quantity;
      stockByProduct[item.product.id] = item.effectiveStock;
    }
    return {
      for (final entry in qtyByProduct.entries)
        if ((stockByProduct[entry.key] ?? Decimal.zero) - entry.value <
            Decimal.zero)
          entry.key,
    };
  }

  List<String> get negativeStockProductNames {
    final qtyByProduct = <String, Decimal>{};
    final stockByProduct = <String, Decimal>{};
    final nameByProduct = <String, String>{};

    for (final item in items) {
      qtyByProduct[item.product.id] =
          (qtyByProduct[item.product.id] ?? Decimal.zero) + item.quantity;
      stockByProduct[item.product.id] = item.effectiveStock;
      nameByProduct[item.product.id] = item.product.name;
    }

    final warnings = <String>[];
    for (final entry in qtyByProduct.entries) {
      final available = stockByProduct[entry.key] ?? Decimal.zero;
      if (available - entry.value < Decimal.zero) {
        warnings.add(nameByProduct[entry.key]!);
      }
    }
    return warnings;
  }

  bool get hasNegativeStock => negativeStockProductNames.isNotEmpty;

  PosState copyWith({
    List<CartItem>? items,
    List<HeldCart>? heldCarts,
    String? searchQuery,
    bool? isCheckingOut,
  }) {
    return PosState(
      items: items ?? this.items,
      heldCarts: heldCarts ?? this.heldCarts,
      searchQuery: searchQuery ?? this.searchQuery,
      isCheckingOut: isCheckingOut ?? this.isCheckingOut,
    );
  }
}

final posControllerProvider = NotifierProvider<PosController, PosState>(
  PosController.new,
);

final posQuickPicksProvider =
    StreamProvider<List<ProductWithEffectiveStock>>((ref) {
      return ref.watch(appDatabaseProvider).productDao.watchQuickPicks();
    });

final posSearchResultsProvider =
    StreamProvider<List<ProductWithEffectiveStock>>((ref) {
      final query = ref.watch(posControllerProvider.select((s) => s.searchQuery));
      if (query.trim().isEmpty) {
        return Stream.value(const <ProductWithEffectiveStock>[]);
      }
      return ref.watch(appDatabaseProvider).productDao.searchActiveProducts(query);
    });

class PosController extends Notifier<PosState> {
  static const _uuid = Uuid();

  @override
  PosState build() {
    ref.listen<String?>(
      authControllerProvider.select((s) => s.user?.id),
      (prev, next) {
        if (prev != null && prev != next) {
          state = const PosState();
        }
      },
    );
    return const PosState();
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  Future<ProductWithEffectiveStock?> lookupByCode(String code) {
    return ref.read(appDatabaseProvider).productDao.findByCode(code);
  }

  void addUnitProduct(
    ProductWithEffectiveStock entry, {
    Decimal? quantity,
  }) {
    final qty = DecimalUtils.roundQty(quantity ?? Decimal.one);
    final product = entry.product;
    final existingIdx = state.items.indexWhere(
      (item) => item.product.id == product.id && !item.enteredByPrice,
    );

    if (existingIdx >= 0) {
      final existing = state.items[existingIdx];
      final updatedQty = DecimalUtils.roundQty(existing.quantity + qty);
      final updatedTotal = DecimalUtils.roundMoney(
        updatedQty * existing.unitPrice,
      );
      final updatedList = List<CartItem>.from(state.items);
      updatedList[existingIdx] = existing.copyWith(
        effectiveStock: entry.effectiveStock,
        quantity: updatedQty,
        lineTotal: updatedTotal,
      );
      state = state.copyWith(items: updatedList);
      return;
    }

    final lineTotal = DecimalUtils.roundMoney(qty * product.sellingPrice);
    final newItem = CartItem(
      lineKey: _uuid.v4(),
      product: product,
      effectiveStock: entry.effectiveStock,
      quantity: qty,
      unitPrice: product.sellingPrice,
      lineTotal: lineTotal,
      enteredByPrice: false,
    );
    state = state.copyWith(items: [...state.items, newItem]);
  }

  void addWeightedProduct(
    ProductWithEffectiveStock entry, {
    required Decimal quantity,
    required Decimal lineTotal,
    required bool enteredByPrice,
  }) {
    final newItem = CartItem(
      lineKey: _uuid.v4(),
      product: entry.product,
      effectiveStock: entry.effectiveStock,
      quantity: DecimalUtils.roundQty(quantity),
      unitPrice: entry.product.sellingPrice,
      lineTotal: DecimalUtils.roundMoney(lineTotal),
      enteredByPrice: enteredByPrice,
    );
    state = state.copyWith(items: [...state.items, newItem]);
  }

  void incrementLine(String lineKey) {
    final idx = state.items.indexWhere((i) => i.lineKey == lineKey);
    if (idx < 0) return;

    final item = state.items[idx];
    final step =
        item.product.unitType == 'kg' ? Decimal.parse('0.500') : Decimal.one;
    final newQty = DecimalUtils.roundQty(item.quantity + step);
    final newTotal = DecimalUtils.roundMoney(newQty * item.unitPrice);

    final updated = List<CartItem>.from(state.items);
    updated[idx] = CartItem(
      lineKey: item.lineKey,
      product: item.product,
      effectiveStock: item.effectiveStock,
      quantity: newQty,
      unitPrice: item.unitPrice,
      lineTotal: newTotal,
      enteredByPrice: false,
    );
    state = state.copyWith(items: updated);
  }

  void decrementLine(String lineKey) {
    final idx = state.items.indexWhere((i) => i.lineKey == lineKey);
    if (idx < 0) return;

    final item = state.items[idx];
    final step =
        item.product.unitType == 'kg' ? Decimal.parse('0.500') : Decimal.one;
    final newQty = DecimalUtils.roundQty(item.quantity - step);
    if (newQty <= Decimal.zero) {
      removeLine(lineKey);
      return;
    }

    final newTotal = DecimalUtils.roundMoney(newQty * item.unitPrice);
    final updated = List<CartItem>.from(state.items);
    updated[idx] = CartItem(
      lineKey: item.lineKey,
      product: item.product,
      effectiveStock: item.effectiveStock,
      quantity: newQty,
      unitPrice: item.unitPrice,
      lineTotal: newTotal,
      enteredByPrice: false,
    );
    state = state.copyWith(items: updated);
  }

  void setLineQuantity(String lineKey, Decimal newQuantity) {
    final roundedQty = DecimalUtils.roundQty(newQuantity);
    if (roundedQty <= Decimal.zero) {
      removeLine(lineKey);
      return;
    }

    final idx = state.items.indexWhere((i) => i.lineKey == lineKey);
    if (idx < 0) return;

    final item = state.items[idx];
    final newTotal = DecimalUtils.roundMoney(roundedQty * item.unitPrice);
    final updated = List<CartItem>.from(state.items);
    updated[idx] = CartItem(
      lineKey: item.lineKey,
      product: item.product,
      effectiveStock: item.effectiveStock,
      quantity: roundedQty,
      unitPrice: item.unitPrice,
      lineTotal: newTotal,
      enteredByPrice: false,
    );
    state = state.copyWith(items: updated);
  }

  void updateWeightedLine(
    String lineKey, {
    required Decimal quantity,
    required Decimal lineTotal,
    required bool enteredByPrice,
  }) {
    final idx = state.items.indexWhere((i) => i.lineKey == lineKey);
    if (idx < 0) return;

    final item = state.items[idx];
    final updated = List<CartItem>.from(state.items);
    updated[idx] = CartItem(
      lineKey: item.lineKey,
      product: item.product,
      effectiveStock: item.effectiveStock,
      quantity: DecimalUtils.roundQty(quantity),
      unitPrice: item.unitPrice,
      lineTotal: DecimalUtils.roundMoney(lineTotal),
      enteredByPrice: enteredByPrice,
    );
    state = state.copyWith(items: updated);
  }

  void removeLine(String lineKey) {
    state = state.copyWith(
      items: state.items.where((i) => i.lineKey != lineKey).toList(),
    );
  }

  void clearCart() {
    state = state.copyWith(items: const <CartItem>[]);
  }

  bool holdCurrentCart({String? label}) {
    if (state.items.isEmpty || state.heldCarts.length >= 3) {
      return false;
    }
    final parked = HeldCart(
      id: _uuid.v4(),
      items: List<CartItem>.unmodifiable(state.items),
      createdAt: DateTime.now(),
      label: label,
    );
    state = state.copyWith(
      items: const <CartItem>[],
      heldCarts: [...state.heldCarts, parked],
      searchQuery: '',
    );
    return true;
  }

  void resumeHeldCart(String id) {
    final targetIdx = state.heldCarts.indexWhere((c) => c.id == id);
    if (targetIdx < 0) return;

    final target = state.heldCarts[targetIdx];
    final remaining = List<HeldCart>.from(state.heldCarts)..removeAt(targetIdx);

    if (state.items.isNotEmpty) {
      remaining.add(
        HeldCart(
          id: _uuid.v4(),
          items: List<CartItem>.unmodifiable(state.items),
          createdAt: DateTime.now(),
        ),
      );
    }

    state = state.copyWith(
      items: List<CartItem>.from(target.items),
      heldCarts: remaining,
      searchQuery: '',
    );
  }

  void discardHeldCart(String id) {
    state = state.copyWith(
      heldCarts: state.heldCarts.where((c) => c.id != id).toList(growable: false),
    );
  }

  /// Commits sale to Drift (`local_sales`, `local_sale_items`, `sync_outbox`,
  /// `pending_stock_deltas`) in ONE transaction and triggers non-blocking sync.
  Future<PosCheckoutResult> completeSale({
    required PaymentType paymentType,
    String? note,
    Decimal? cashReceived,
    Decimal? discountAmount,
    String? debtCustomerId,
  }) async {
    if (state.isCheckingOut) {
      throw StateError('Sotuv allaqachon yakunlanmoqda');
    }
    if (state.items.isEmpty) {
      throw StateError('Cannot complete sale with an empty cart');
    }

    state = state.copyWith(isCheckingOut: true);
    try {
      final db = ref.read(appDatabaseProvider);
      final saleId = _uuid.v4();
      final nowUtc = DateTime.now().toUtc();
      final cleanedNote = note?.trim();
      final finalNote =
          cleanedNote == null || cleanedNote.isEmpty ? null : cleanedNote;

      final currentItems = List<CartItem>.from(state.items);
      final subtotal = state.totalAmount;
      final cleanDiscount =
          discountAmount == null || discountAmount <= Decimal.zero
              ? Decimal.zero
              : DecimalUtils.roundMoney(discountAmount);
      final totalAmount =
          subtotal > cleanDiscount
              ? DecimalUtils.roundMoney(subtotal - cleanDiscount)
              : Decimal.zero;
      final negativeWarnings = state.negativeStockProductNames;
      final roundedCash =
          cashReceived == null ? null : DecimalUtils.roundMoney(cashReceived);
      final changeDue =
          roundedCash == null
              ? null
              : DecimalUtils.roundMoney(roundedCash - totalAmount);

      final payload = <String, dynamic>{
        'payment_type': paymentType.value,
        if (cleanDiscount > Decimal.zero)
          'discount_amount': DecimalUtils.toApiMoneyString(cleanDiscount),
        if (paymentType == PaymentType.debt && debtCustomerId != null)
          'debt_customer_id': debtCustomerId,
        'note': finalNote,
        'items': currentItems
            .map((i) => i.toSyncPayloadJson())
            .toList(growable: false),
      };

      final saleCompanion = LocalSalesCompanion.insert(
        id: saleId,
        totalAmount: totalAmount,
        paymentType: paymentType.value,
        note: Value(finalNote),
        soldAt: nowUtc,
      );

      final saleItemCompanions = currentItems
          .map(
            (item) => LocalSaleItemsCompanion.insert(
              id: _uuid.v4(),
              saleId: saleId,
              productId: item.product.id,
              productNameSnapshot: item.product.name,
              unitTypeSnapshot: item.product.unitType,
              quantity: item.quantity,
              unitPrice: item.unitPrice,
              lineTotal: item.lineTotal,
            ),
          )
          .toList(growable: false);

      final outboxCompanion = SyncOutboxCompanion.insert(
        eventId: saleId,
        eventType: 'sale',
        payloadJson: jsonEncode(payload),
        occurredAt: nowUtc,
        createdAt: nowUtc,
      );

      final deltaCompanions = currentItems
          .map(
            (item) => PendingStockDeltasCompanion.insert(
              eventId: saleId,
              productId: item.product.id,
              delta: -item.quantity,
            ),
          )
          .toList(growable: false);

      await db.salesDao.recordOfflineSale(
        sale: saleCompanion,
        items: saleItemCompanions,
        outboxEvent: outboxCompanion,
        deltas: deltaCompanions,
      );

      state = state.copyWith(
        items: const <CartItem>[],
        searchQuery: '',
        isCheckingOut: false,
      );

      // Non-blocking background sync trigger.
      unawaited(ref.read(syncEngineProvider.notifier).syncNow());

      return PosCheckoutResult(
        saleId: saleId,
        totalAmount: totalAmount,
        negativeStockProductNames: negativeWarnings,
        cashReceived: roundedCash,
        changeDue: changeDue,
      );
    } finally {
      if (state.isCheckingOut) {
        state = state.copyWith(isCheckingOut: false);
      }
    }
  }
}
