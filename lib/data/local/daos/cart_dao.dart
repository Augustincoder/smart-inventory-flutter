import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/local_cart_items.dart';
import '../tables/local_carts.dart';
import '../tables/local_products.dart';
import '../tables/pending_stock_deltas.dart';

part 'cart_dao.g.dart';

class PersistedCartItem {
  const PersistedCartItem({
    required this.lineKey,
    required this.product,
    required this.effectiveStock,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
    required this.enteredByPrice,
  });

  final String lineKey;
  final LocalProduct product;
  final Decimal effectiveStock;
  final Decimal quantity;
  final Decimal unitPrice;
  final Decimal lineTotal;
  final bool enteredByPrice;
}

class PersistedCartRecord {
  const PersistedCartRecord({
    required this.id,
    required this.status,
    required this.revision,
    required this.createdAt,
    required this.items,
    this.label,
  });

  final String id;
  final String status; // 'active' | 'held'
  final int revision;
  final DateTime createdAt;
  final String? label;
  final List<PersistedCartItem> items;
}

class CartSnapshotItemInput {
  const CartSnapshotItemInput({
    required this.lineKey,
    required this.productId,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
    required this.enteredByPrice,
  });

  final String lineKey;
  final String productId;
  final Decimal quantity;
  final Decimal unitPrice;
  final Decimal lineTotal;
  final bool enteredByPrice;
}

class CartSnapshotInput {
  const CartSnapshotInput({
    required this.id,
    required this.status,
    required this.revision,
    required this.createdAt,
    required this.items,
    this.label,
  });

  final String id;
  final String status; // 'active' | 'held'
  final int revision;
  final DateTime createdAt;
  final String? label;
  final List<CartSnapshotItemInput> items;
}

@DriftAccessor(
  tables: [LocalCarts, LocalCartItems, LocalProducts, PendingStockDeltas],
)
class CartDao extends DatabaseAccessor<AppDatabase> with _$CartDaoMixin {
  CartDao(super.db);

  Future<void> saveUserCarts({
    required String userId,
    required List<CartSnapshotInput> carts,
  }) async {
    final now = DateTime.now().toUtc();
    await transaction(() async {
      final existing = await (select(localCarts)
            ..where((t) => t.userId.equals(userId)))
          .get();
      if (existing.isNotEmpty) {
        final existingIds = existing.map((e) => e.id).toList(growable: false);
        await (delete(localCartItems)
              ..where((t) => t.cartId.isIn(existingIds)))
            .go();
        await (delete(localCarts)..where((t) => t.userId.equals(userId))).go();
      }

      for (final cart in carts) {
        if (cart.items.isEmpty) continue;
        await into(localCarts).insert(
          LocalCartsCompanion.insert(
            id: cart.id,
            userId: userId,
            status: cart.status,
            label: Value(cart.label),
            revision: Value(cart.revision),
            createdAt: cart.createdAt.toUtc(),
            updatedAt: now,
          ),
        );
        final itemRows = <LocalCartItemsCompanion>[];
        for (var i = 0; i < cart.items.length; i++) {
          final item = cart.items[i];
          itemRows.add(
            LocalCartItemsCompanion.insert(
              lineKey: item.lineKey,
              cartId: cart.id,
              productId: item.productId,
              quantity: item.quantity,
              unitPriceSnapshot: item.unitPrice,
              lineTotal: item.lineTotal,
              enteredByPrice: Value(item.enteredByPrice),
              sortOrder: Value(i),
            ),
          );
        }
        await batch((b) {
          b.insertAll(localCartItems, itemRows);
        });
      }
    });
  }

  Future<List<PersistedCartRecord>> loadUserCarts(String userId) async {
    final cartRows = await (select(localCarts)
          ..where((t) => t.userId.equals(userId))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
    if (cartRows.isEmpty) return const <PersistedCartRecord>[];

    final cartIds = cartRows.map((c) => c.id).toList(growable: false);
    final itemRows = await (select(localCartItems)
          ..where((t) => t.cartId.isIn(cartIds))
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
        .get();
    if (itemRows.isEmpty) return const <PersistedCartRecord>[];

    final productIds =
        itemRows.map((i) => i.productId).toSet().toList(growable: false);
    final products = await (select(localProducts)
          ..where((t) => t.id.isIn(productIds)))
        .get();
    final productById = <String, LocalProduct>{
      for (final p in products) p.id: p,
    };

    final deltas = await (select(pendingStockDeltas)
          ..where((t) => t.productId.isIn(productIds)))
        .get();
    final deltaByProduct = <String, Decimal>{};
    for (final d in deltas) {
      deltaByProduct[d.productId] =
          (deltaByProduct[d.productId] ?? Decimal.zero) + d.delta;
    }

    final itemsByCart = <String, List<PersistedCartItem>>{};
    for (final row in itemRows) {
      final product = productById[row.productId];
      if (product == null || product.deletedAt != null) continue;
      final effectiveStock =
          product.serverStock + (deltaByProduct[product.id] ?? Decimal.zero);
      itemsByCart
          .putIfAbsent(row.cartId, () => <PersistedCartItem>[])
          .add(
            PersistedCartItem(
              lineKey: row.lineKey,
              product: product,
              effectiveStock: effectiveStock,
              quantity: row.quantity,
              unitPrice: row.unitPriceSnapshot,
              lineTotal: row.lineTotal,
              enteredByPrice: row.enteredByPrice,
            ),
          );
    }

    final result = <PersistedCartRecord>[];
    for (final cart in cartRows) {
      final items = itemsByCart[cart.id];
      if (items == null || items.isEmpty) continue;
      result.add(
        PersistedCartRecord(
          id: cart.id,
          status: cart.status,
          revision: cart.revision,
          createdAt: cart.createdAt,
          label: cart.label,
          items: items,
        ),
      );
    }
    return result;
  }

  Future<void> clearUserCarts(String userId) async {
    await transaction(() async {
      final existing = await (select(localCarts)
            ..where((t) => t.userId.equals(userId)))
          .get();
      if (existing.isEmpty) return;
      final ids = existing.map((e) => e.id).toList(growable: false);
      await (delete(localCartItems)..where((t) => t.cartId.isIn(ids))).go();
      await (delete(localCarts)..where((t) => t.userId.equals(userId))).go();
    });
  }
}
