import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:drift/drift.dart';

import '../../../core/utils/search_normalizer.dart';
import '../app_database.dart';
import '../tables/local_categories.dart';
import '../tables/local_products.dart';
import '../tables/pending_stock_deltas.dart';

part 'product_dao.g.dart';

/// Product paired with its optimistic stock (`serverStock + SUM(pendingDeltas)`).
class ProductWithEffectiveStock {
  const ProductWithEffectiveStock({
    required this.product,
    required this.effectiveStock,
  });

  final LocalProduct product;
  final Decimal effectiveStock;
}

@DriftAccessor(tables: [LocalCategories, LocalProducts, PendingStockDeltas])
class ProductDao extends DatabaseAccessor<AppDatabase> with _$ProductDaoMixin {
  ProductDao(super.db);

  Stream<List<LocalCategory>> watchActiveCategories() {
    return (select(localCategories)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.asc(t.sortOrder),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .watch();
  }

  Stream<List<ProductWithEffectiveStock>> watchActiveProducts() {
    final productsStream =
        (select(localProducts)
              ..where((t) => t.deletedAt.isNull())
              ..orderBy([(t) => OrderingTerm.asc(t.name)]))
            .watch();
    final deltasStream =
        (select(pendingStockDeltas)
              ..where((t) => t.state.isIn(const ['active', 'awaiting_pull'])))
            .watch();

    return _combineLatest2(
      productsStream,
      deltasStream,
      _mergeProductsAndDeltas,
    );
  }

  Stream<ProductWithEffectiveStock?> watchProductById(String id) {
    final productStream =
        (select(localProducts)
              ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
            .watchSingleOrNull();
    final deltasStream =
        (select(pendingStockDeltas)..where(
              (t) =>
                  t.productId.equals(id) &
                  t.state.isIn(const ['active', 'awaiting_pull']),
            ))
            .watch();

    return _combineLatest2(productStream, deltasStream, (product, deltas) {
      if (product == null) return null;
      var deltaSum = Decimal.zero;
      for (final d in deltas) {
        deltaSum += d.delta;
      }
      return ProductWithEffectiveStock(
        product: product,
        effectiveStock: product.serverStock + deltaSum,
      );
    });
  }

  Stream<List<ProductWithEffectiveStock>> watchQuickPicks() {
    final productsStream =
        (select(localProducts)
              ..where(
                (t) => t.deletedAt.isNull() & t.isQuickPick.equals(true),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.name)]))
            .watch();
    final deltasStream =
        (select(pendingStockDeltas)
              ..where((t) => t.state.isIn(const ['active', 'awaiting_pull'])))
            .watch();

    return _combineLatest2(
      productsStream,
      deltasStream,
      _mergeProductsAndDeltas,
    );
  }

  Stream<List<ProductWithEffectiveStock>> searchActiveProducts(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return watchActiveProducts();
    }
    final normalized = SearchNormalizer.normalize(trimmed);
    final deltasStream =
        (select(pendingStockDeltas)
              ..where((t) => t.state.isIn(const ['active', 'awaiting_pull'])))
            .watch();

    // When query contains an Uzbek apostrophe (e.g. o‘simlik / o'simlik / yog‘),
    // match across all active products after normalizing apostrophe variants (PERF-02).
    final Stream<List<LocalProduct>> productsStream;
    if (normalized.contains("'")) {
      productsStream = (select(localProducts)
            ..where((t) => t.deletedAt.isNull())
            ..orderBy([(t) => OrderingTerm.asc(t.name)]))
          .watch()
          .map(
            (rows) => rows
                .where(
                  (p) =>
                      p.barcode == trimmed ||
                      p.shortCode == trimmed ||
                      SearchNormalizer.matches(p.name, normalized),
                )
                .toList(growable: false),
          );
    } else {
      final pattern = '%$trimmed%';
      productsStream =
          (select(localProducts)
                ..where(
                  (t) =>
                      t.deletedAt.isNull() &
                      (t.barcode.equals(trimmed) |
                          t.shortCode.equals(trimmed) |
                          t.name.like(pattern)),
                )
                ..orderBy([(t) => OrderingTerm.asc(t.name)]))
              .watch();
    }

    return _combineLatest2(
      productsStream,
      deltasStream,
      _mergeProductsAndDeltas,
    );
  }

  Future<ProductWithEffectiveStock?> findByCode(String code) async {
    final trimmed = code.trim();
    if (trimmed.isEmpty) return null;

    var product =
        await (select(localProducts)
              ..where((t) => t.deletedAt.isNull() & t.barcode.equals(trimmed))
              ..limit(1))
            .getSingleOrNull();
    product ??=
        await (select(localProducts)
              ..where((t) => t.deletedAt.isNull() & t.shortCode.equals(trimmed))
              ..limit(1))
            .getSingleOrNull();
    final matchedProduct = product;
    if (matchedProduct == null) return null;

    final deltas =
        await (select(pendingStockDeltas)..where(
              (t) =>
                  t.productId.equals(matchedProduct.id) &
                  t.state.isIn(const ['active', 'awaiting_pull']),
            ))
            .get();
    var deltaSum = Decimal.zero;
    for (final d in deltas) {
      deltaSum += d.delta;
    }
    return ProductWithEffectiveStock(
      product: matchedProduct,
      effectiveStock: matchedProduct.serverStock + deltaSum,
    );
  }

  Future<void> upsertCategories(List<LocalCategoriesCompanion> rows) async {
    if (rows.isEmpty) return;
    await batch((b) {
      b.insertAllOnConflictUpdate(localCategories, rows);
    });
  }

  Future<void> upsertProducts(List<LocalProductsCompanion> rows) async {
    if (rows.isEmpty) return;
    await batch((b) {
      b.insertAllOnConflictUpdate(localProducts, rows);
    });
  }

  List<ProductWithEffectiveStock> _mergeProductsAndDeltas(
    List<LocalProduct> products,
    List<PendingStockDelta> deltas,
  ) {
    final deltaByProduct = <String, Decimal>{};
    for (final delta in deltas) {
      deltaByProduct[delta.productId] =
          (deltaByProduct[delta.productId] ?? Decimal.zero) + delta.delta;
    }

    return products
        .map(
          (product) => ProductWithEffectiveStock(
            product: product,
            effectiveStock:
                product.serverStock +
                (deltaByProduct[product.id] ?? Decimal.zero),
          ),
        )
        .toList(growable: false);
  }

  Stream<R> _combineLatest2<A, B, R>(
    Stream<A> streamA,
    Stream<B> streamB,
    R Function(A a, B b) combiner,
  ) {
    late StreamController<R> controller;
    StreamSubscription<A>? subA;
    StreamSubscription<B>? subB;
    A? latestA;
    B? latestB;
    var hasA = false;
    var hasB = false;
    var doneA = false;
    var doneB = false;

    void emitIfReady() {
      if (hasA && hasB && !controller.isClosed) {
        controller.add(combiner(latestA as A, latestB as B));
      }
    }

    void closeIfDone() {
      if (doneA && doneB && !controller.isClosed) {
        unawaited(controller.close());
      }
    }

    controller = StreamController<R>(
      onListen: () {
        subA = streamA.listen(
          (a) {
            latestA = a;
            hasA = true;
            emitIfReady();
          },
          onError: controller.addError,
          onDone: () {
            doneA = true;
            closeIfDone();
          },
        );
        subB = streamB.listen(
          (b) {
            latestB = b;
            hasB = true;
            emitIfReady();
          },
          onError: controller.addError,
          onDone: () {
            doneB = true;
            closeIfDone();
          },
        );
      },
      onCancel: () async {
        final fA = subA?.cancel();
        final fB = subB?.cancel();
        await Future.wait<void>([?fA, ?fB]);
      },
    );
    return controller.stream;
  }
}
