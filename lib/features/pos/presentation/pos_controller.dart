import 'dart:async';
import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/config/app_config.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../../core/utils/dumb_scale_calc.dart';
import '../../../core/utils/quantity_policy.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/daos/cart_dao.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../../sync/sync_engine.dart';
import '../../auth/presentation/auth_controller.dart';
import '../domain/checkout_validator.dart';
import '../domain/pos_models.dart';

/// Precomputed aggregate summary of the active POS cart (`PERF-01`).
class CartSummary {
  const CartSummary({
    required this.totalAmount,
    required this.totalLineCount,
    required this.uniqueProductCount,
    required this.negativeStockProductIds,
    required this.negativeStockProductNames,
  });

  static final empty = CartSummary(
    totalAmount: Decimal.zero,
    totalLineCount: 0,
    uniqueProductCount: 0,
    negativeStockProductIds: const <String>{},
    negativeStockProductNames: const <String>[],
  );

  final Decimal totalAmount;
  final int totalLineCount;
  final int uniqueProductCount;
  final Set<String> negativeStockProductIds;
  final List<String> negativeStockProductNames;

  bool get hasNegativeStock => negativeStockProductNames.isNotEmpty;

  factory CartSummary.fromItems(List<CartItem> items) {
    if (items.isEmpty) return empty;
    var sum = Decimal.zero;
    final qtyByProduct = <String, Decimal>{};
    final stockByProduct = <String, Decimal>{};
    final nameByProduct = <String, String>{};

    for (final item in items) {
      sum += item.lineTotal;
      final id = item.product.id;
      qtyByProduct[id] = (qtyByProduct[id] ?? Decimal.zero) + item.quantity;
      stockByProduct[id] = item.effectiveStock;
      nameByProduct[id] = item.product.name;
    }

    final negIds = <String>{};
    final negNames = <String>[];
    for (final entry in qtyByProduct.entries) {
      final available = stockByProduct[entry.key] ?? Decimal.zero;
      if (available - entry.value < Decimal.zero) {
        negIds.add(entry.key);
        negNames.add(nameByProduct[entry.key]!);
      }
    }

    return CartSummary(
      totalAmount: DecimalUtils.roundMoney(sum),
      totalLineCount: items.length,
      uniqueProductCount: qtyByProduct.length,
      negativeStockProductIds: Set<String>.unmodifiable(negIds),
      negativeStockProductNames: List<String>.unmodifiable(negNames),
    );
  }
}

class PosScannerActiveNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setActive(bool active) {
    if (state != active) state = active;
  }
}

final posScannerActiveProvider =
    NotifierProvider<PosScannerActiveNotifier, bool>(
      PosScannerActiveNotifier.new,
    );

class PosState {
  PosState({
    this.cartId = '',
    this.cartRevision = 0,
    this.items = const <CartItem>[],
    this.heldCarts = const <HeldCart>[],
    this.searchQuery = '',
    this.isCheckingOut = false,
    CartSummary? summary,
  }) : summary = summary ?? CartSummary.fromItems(items);

  final String cartId;
  final int cartRevision;
  final List<CartItem> items;
  final List<HeldCart> heldCarts;
  final String searchQuery;
  final bool isCheckingOut;
  final CartSummary summary;

  Decimal get totalAmount => summary.totalAmount;

  int get totalLineCount => summary.totalLineCount;

  int get uniqueProductCount => summary.uniqueProductCount;

  Set<String> get negativeStockProductIds => summary.negativeStockProductIds;

  List<String> get negativeStockProductNames =>
      summary.negativeStockProductNames;

  bool get hasNegativeStock => summary.hasNegativeStock;

  PosState copyWith({
    String? cartId,
    int? cartRevision,
    List<CartItem>? items,
    List<HeldCart>? heldCarts,
    String? searchQuery,
    bool? isCheckingOut,
  }) {
    final nextItems = items ?? this.items;
    return PosState(
      cartId: cartId ?? this.cartId,
      cartRevision: cartRevision ?? this.cartRevision,
      items: nextItems,
      heldCarts: heldCarts ?? this.heldCarts,
      searchQuery: searchQuery ?? this.searchQuery,
      isCheckingOut: isCheckingOut ?? this.isCheckingOut,
      summary: items == null ? summary : CartSummary.fromItems(nextItems),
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
  bool _hasLocalCartMutation = false;

  PosState _freshEmptyState({List<HeldCart>? heldCarts}) => PosState(
    cartId: _uuid.v4(),
    cartRevision: 1,
    heldCarts: heldCarts ?? const <HeldCart>[],
  );

  @override
  PosState build() {
    _hasLocalCartMutation = false;
    final initialUserId = ref.read(authControllerProvider).user?.id;

    ref.listen<String?>(
      authControllerProvider.select((s) => s.user?.id),
      (prev, next) {
        if (prev != null && prev != next) {
          _hasLocalCartMutation = false;
          state = _freshEmptyState();
          if (next != null) {
            unawaited(_restorePersistedCarts(next));
          }
        }
      },
    );
    ref.listen<String>(
      apiBaseUrlProvider,
      (prev, next) {
        if (prev != null && prev != next) {
          _hasLocalCartMutation = false;
          state = _freshEmptyState();
        }
      },
    );

    if (initialUserId != null) {
      unawaited(_restorePersistedCarts(initialUserId));
    }

    return _freshEmptyState();
  }

  Future<void> _restorePersistedCarts(String userId) async {
    try {
      final records = await ref
          .read(appDatabaseProvider)
          .cartDao
          .loadUserCarts(userId);
      if (records.isEmpty || _hasLocalCartMutation) return;
      final activeUserId = ref.read(authControllerProvider).user?.id;
      if (activeUserId != userId) return;

      PersistedCartRecord? activeRecord;
      final restoredHeld = <HeldCart>[];
      for (final record in records) {
        final items = record.items
            .map(
              (item) => CartItem(
                lineKey: item.lineKey,
                product: item.product,
                effectiveStock: item.effectiveStock,
                quantity: item.quantity,
                unitPrice: item.unitPrice,
                lineTotal: item.lineTotal,
                enteredByPrice: item.enteredByPrice,
              ),
            )
            .toList(growable: false);

        if (record.status == 'active' && activeRecord == null) {
          activeRecord = record;
        } else {
          restoredHeld.add(
            HeldCart(
              id: record.id,
              items: List<CartItem>.unmodifiable(items),
              createdAt: record.createdAt,
              revision: record.revision,
              label: record.label,
            ),
          );
        }
      }

      if (activeRecord != null) {
        final activeItems = activeRecord.items
            .map(
              (item) => CartItem(
                lineKey: item.lineKey,
                product: item.product,
                effectiveStock: item.effectiveStock,
                quantity: item.quantity,
                unitPrice: item.unitPrice,
                lineTotal: item.lineTotal,
                enteredByPrice: item.enteredByPrice,
              ),
            )
            .toList(growable: false);
        state = state.copyWith(
          cartId: activeRecord.id,
          cartRevision: activeRecord.revision,
          items: activeItems,
          heldCarts: restoredHeld,
        );
      } else if (restoredHeld.isNotEmpty) {
        state = state.copyWith(heldCarts: restoredHeld);
      }
    } catch (_) {
      // Never block POS startup if persisted cart recovery fails.
    }
  }

  void _persistCartsAsync() {
    final userId = ref.read(authControllerProvider).user?.id;
    if (userId == null) return;
    final snapshot = state;
    final carts = <CartSnapshotInput>[
      if (snapshot.items.isNotEmpty)
        CartSnapshotInput(
          id: snapshot.cartId.isEmpty ? _uuid.v4() : snapshot.cartId,
          status: 'active',
          revision: snapshot.cartRevision,
          createdAt: DateTime.now().toUtc(),
          items: snapshot.items
              .map(
                (i) => CartSnapshotItemInput(
                  lineKey: i.lineKey,
                  productId: i.product.id,
                  quantity: i.quantity,
                  unitPrice: i.unitPrice,
                  lineTotal: i.lineTotal,
                  enteredByPrice: i.enteredByPrice,
                ),
              )
              .toList(growable: false),
        ),
      ...snapshot.heldCarts.map(
        (h) => CartSnapshotInput(
          id: h.id,
          status: 'held',
          revision: h.revision,
          createdAt: h.createdAt,
          label: h.label,
          items: h.items
              .map(
                (i) => CartSnapshotItemInput(
                  lineKey: i.lineKey,
                  productId: i.product.id,
                  quantity: i.quantity,
                  unitPrice: i.unitPrice,
                  lineTotal: i.lineTotal,
                  enteredByPrice: i.enteredByPrice,
                ),
              )
              .toList(growable: false),
        ),
      ),
    ];
    unawaited(
      ref
          .read(appDatabaseProvider)
          .cartDao
          .saveUserCarts(userId: userId, carts: carts)
          .catchError((_) {}),
    );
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
    final qtyErr = QuantityPolicy.validate(entry.product.unitType, qty);
    if (qtyErr != null) {
      throw ArgumentError(qtyErr);
    }

    _hasLocalCartMutation = true;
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
      state = state.copyWith(
        items: updatedList,
        cartRevision: state.cartRevision + 1,
      );
      _persistCartsAsync();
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
    state = state.copyWith(
      items: [...state.items, newItem],
      cartRevision: state.cartRevision + 1,
    );
    _persistCartsAsync();
  }

  void addWeightedProduct(
    ProductWithEffectiveStock entry, {
    required Decimal quantity,
    required Decimal lineTotal,
    required bool enteredByPrice,
  }) {
    _hasLocalCartMutation = true;
    final newItem = CartItem(
      lineKey: _uuid.v4(),
      product: entry.product,
      effectiveStock: entry.effectiveStock,
      quantity: DecimalUtils.roundQty(quantity),
      unitPrice: entry.product.sellingPrice,
      lineTotal: DecimalUtils.roundMoney(lineTotal),
      enteredByPrice: enteredByPrice,
    );
    state = state.copyWith(
      items: [...state.items, newItem],
      cartRevision: state.cartRevision + 1,
    );
    _persistCartsAsync();
  }

  void incrementLine(String lineKey) {
    final idx = state.items.indexWhere((i) => i.lineKey == lineKey);
    if (idx < 0) return;

    _hasLocalCartMutation = true;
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
    state = state.copyWith(
      items: updated,
      cartRevision: state.cartRevision + 1,
    );
    _persistCartsAsync();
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

    _hasLocalCartMutation = true;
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
    state = state.copyWith(
      items: updated,
      cartRevision: state.cartRevision + 1,
    );
    _persistCartsAsync();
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
    final qtyErr = QuantityPolicy.validate(item.product.unitType, roundedQty);
    if (qtyErr != null) {
      throw ArgumentError(qtyErr);
    }

    _hasLocalCartMutation = true;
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
    state = state.copyWith(
      items: updated,
      cartRevision: state.cartRevision + 1,
    );
    _persistCartsAsync();
  }

  void updateWeightedLine(
    String lineKey, {
    required Decimal quantity,
    required Decimal lineTotal,
    required bool enteredByPrice,
  }) {
    final idx = state.items.indexWhere((i) => i.lineKey == lineKey);
    if (idx < 0) return;

    _hasLocalCartMutation = true;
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
    state = state.copyWith(
      items: updated,
      cartRevision: state.cartRevision + 1,
    );
    _persistCartsAsync();
  }

  void removeLine(String lineKey) {
    _hasLocalCartMutation = true;
    state = state.copyWith(
      items: state.items.where((i) => i.lineKey != lineKey).toList(),
      cartRevision: state.cartRevision + 1,
    );
    _persistCartsAsync();
  }

  void clearCart() {
    _hasLocalCartMutation = true;
    state = state.copyWith(
      cartId: _uuid.v4(),
      cartRevision: state.cartRevision + 1,
      items: const <CartItem>[],
    );
    _persistCartsAsync();
  }

  bool holdCurrentCart({String? label}) {
    if (state.items.isEmpty || state.heldCarts.length >= 3) {
      return false;
    }
    _hasLocalCartMutation = true;
    final parked = HeldCart(
      id: state.cartId.isEmpty ? _uuid.v4() : state.cartId,
      items: List<CartItem>.unmodifiable(state.items),
      createdAt: DateTime.now().toUtc(),
      revision: state.cartRevision,
      label: label,
    );
    state = state.copyWith(
      cartId: _uuid.v4(),
      cartRevision: 1,
      items: const <CartItem>[],
      heldCarts: [...state.heldCarts, parked],
      searchQuery: '',
    );
    _persistCartsAsync();
    return true;
  }

  void resumeHeldCart(String id) {
    final targetIdx = state.heldCarts.indexWhere((c) => c.id == id);
    if (targetIdx < 0) return;

    _hasLocalCartMutation = true;
    final target = state.heldCarts[targetIdx];
    final remaining = List<HeldCart>.from(state.heldCarts)..removeAt(targetIdx);

    if (state.items.isNotEmpty) {
      remaining.add(
        HeldCart(
          id: state.cartId.isEmpty ? _uuid.v4() : state.cartId,
          items: List<CartItem>.unmodifiable(state.items),
          createdAt: DateTime.now().toUtc(),
          revision: state.cartRevision,
        ),
      );
    }

    state = state.copyWith(
      cartId: target.id,
      cartRevision: target.revision,
      items: List<CartItem>.from(target.items),
      heldCarts: remaining,
      searchQuery: '',
    );
    _persistCartsAsync();
  }

  void discardHeldCart(String id) {
    _hasLocalCartMutation = true;
    state = state.copyWith(
      heldCarts:
          state.heldCarts.where((c) => c.id != id).toList(growable: false),
    );
    _persistCartsAsync();
  }

  /// Checks active cart items against latest local catalog prices & active flags
  /// before checkout (`POS-06`). Refreshes `effectiveStock` silently.
  Future<CartRevalidationReport> revalidateCartAgainstCatalog() async {
    if (state.items.isEmpty) return const CartRevalidationReport();
    final db = ref.read(appDatabaseProvider);
    final productIds =
        state.items.map((i) => i.product.id).toSet().toList(growable: false);

    final freshProducts = await (db.select(db.localProducts)
          ..where((t) => t.id.isIn(productIds)))
        .get();
    final productById = <String, LocalProduct>{
      for (final p in freshProducts) p.id: p,
    };

    final deltas = await (db.select(db.pendingStockDeltas)
          ..where(
            (t) =>
                t.productId.isIn(productIds) &
                t.state.isIn(const ['active', 'awaiting_pull']),
          ))
        .get();
    final deltaByProduct = <String, Decimal>{};
    for (final d in deltas) {
      deltaByProduct[d.productId] =
          (deltaByProduct[d.productId] ?? Decimal.zero) + d.delta;
    }

    final priceChanges = <CartPriceChange>[];
    final removedNames = <String>{};
    final refreshedItems = <CartItem>[];

    for (final item in state.items) {
      final fresh = productById[item.product.id];
      if (fresh == null || fresh.deletedAt != null) {
        removedNames.add(item.product.name);
        refreshedItems.add(item);
        continue;
      }
      final freshStock =
          fresh.serverStock + (deltaByProduct[fresh.id] ?? Decimal.zero);
      refreshedItems.add(
        item.copyWith(
          product: fresh,
          effectiveStock: freshStock,
        ),
      );
      if (fresh.sellingPrice != item.unitPrice) {
        priceChanges.add(
          CartPriceChange(
            lineKey: item.lineKey,
            productId: fresh.id,
            productName: fresh.name,
            oldUnitPrice: item.unitPrice,
            newUnitPrice: fresh.sellingPrice,
          ),
        );
      }
    }

    state = state.copyWith(items: refreshedItems);

    return CartRevalidationReport(
      priceChanges: priceChanges,
      removedProductNames: removedNames.toList(growable: false),
    );
  }

  /// Applies latest catalog prices and removes deactivated/deleted products (`POS-06`).
  Future<void> applyFreshCatalogPrices() async {
    if (state.items.isEmpty) return;
    _hasLocalCartMutation = true;
    final db = ref.read(appDatabaseProvider);
    final productIds =
        state.items.map((i) => i.product.id).toSet().toList(growable: false);

    final freshProducts = await (db.select(db.localProducts)
          ..where((t) => t.id.isIn(productIds)))
        .get();
    final productById = <String, LocalProduct>{
      for (final p in freshProducts) p.id: p,
    };

    final deltas = await (db.select(db.pendingStockDeltas)
          ..where(
            (t) =>
                t.productId.isIn(productIds) &
                t.state.isIn(const ['active', 'awaiting_pull']),
          ))
        .get();
    final deltaByProduct = <String, Decimal>{};
    for (final d in deltas) {
      deltaByProduct[d.productId] =
          (deltaByProduct[d.productId] ?? Decimal.zero) + d.delta;
    }

    final updated = <CartItem>[];
    for (final item in state.items) {
      final fresh = productById[item.product.id];
      if (fresh == null || fresh.deletedAt != null) continue;
      final freshStock =
          fresh.serverStock + (deltaByProduct[fresh.id] ?? Decimal.zero);
      var newQty = item.quantity;
      var newTotal = item.enteredByPrice
          ? item.lineTotal
          : DecimalUtils.roundMoney(item.quantity * fresh.sellingPrice);
      var enteredByPrice = item.enteredByPrice;
      if (item.enteredByPrice && fresh.sellingPrice <= Decimal.zero) {
        continue;
      }
      if (item.enteredByPrice && fresh.sellingPrice > Decimal.zero) {
        final rawQty = DecimalUtils.divideAndRound(
          item.lineTotal,
          fresh.sellingPrice,
          3,
        );
        if (rawQty < DumbScaleCalc.minQty) {
          newQty = DumbScaleCalc.minQty;
          newTotal = DecimalUtils.roundMoney(newQty * fresh.sellingPrice);
          enteredByPrice = false;
        } else {
          newQty = rawQty;
          newTotal = item.lineTotal;
        }
      }
      updated.add(
        CartItem(
          lineKey: item.lineKey,
          product: fresh,
          effectiveStock: freshStock,
          quantity: newQty,
          unitPrice: fresh.sellingPrice,
          lineTotal: newTotal,
          enteredByPrice: enteredByPrice,
        ),
      );
    }

    state = state.copyWith(
      items: updated,
      cartRevision: state.cartRevision + 1,
    );
    _persistCartsAsync();
  }

  /// Commits sale to Drift (`local_sales`, `local_sale_items`,
  /// `local_sale_payments`, `sync_outbox`, `pending_stock_deltas`) in ONE
  /// transaction and triggers non-blocking sync.
  Future<PosCheckoutResult> completeSale({
    required PaymentType paymentType,
    String? note,
    Decimal? cashReceived,
    Decimal? discountAmount,
    String? debtCustomerId,
    List<SalePayment>? mixedPayments,
    String? checkoutDraftKey,
  }) async {
    if (state.isCheckingOut) {
      throw StateError('Sotuv allaqachon yakunlanmoqda');
    }
    if (state.items.isEmpty) {
      throw StateError('Cannot complete sale with an empty cart');
    }

    final subtotal = state.totalAmount;
    final cleanDiscount =
        discountAmount == null || discountAmount <= Decimal.zero
            ? Decimal.zero
            : DecimalUtils.roundMoney(discountAmount);
    final role = ref.read(authControllerProvider).user?.role;

    final resolvedPayments = CheckoutValidator.validateAndResolvePayments(
      paymentType: paymentType,
      subtotal: subtotal,
      discount: cleanDiscount,
      role: role,
      mixedPayments: mixedPayments,
    );

    state = state.copyWith(isCheckingOut: true);
    try {
      final db = ref.read(appDatabaseProvider);
      final saleId = _uuid.v4();
      final nowUtc = DateTime.now().toUtc();
      final cleanedNote = note?.trim();
      final finalNote =
          cleanedNote == null || cleanedNote.isEmpty ? null : cleanedNote;

      final currentItems = List<CartItem>.from(state.items);
      final completedCartId = state.cartId;
      final totalAmount = DecimalUtils.roundMoney(subtotal - cleanDiscount);
      final negativeWarnings = state.negativeStockProductNames;
      final roundedCash =
          cashReceived == null ? null : DecimalUtils.roundMoney(cashReceived);
      final changeDue =
          roundedCash == null
              ? null
              : DecimalUtils.roundMoney(roundedCash - totalAmount);

      // Keep outgoing sync/push payload 100% backward-compatible with backend contract.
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
        discountAmount: Value(cleanDiscount),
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

      final paymentCompanions = resolvedPayments
          .map(
            (p) => LocalSalePaymentsCompanion.insert(
              id: _uuid.v4(),
              saleId: saleId,
              method: p.method.value,
              amount: p.amount,
              createdAt: nowUtc,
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
        payments: paymentCompanions,
        completedCartId: completedCartId.isEmpty ? null : completedCartId,
        checkoutDraftKey: checkoutDraftKey,
      );

      _hasLocalCartMutation = true;
      state = state.copyWith(
        cartId: _uuid.v4(),
        cartRevision: 1,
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
