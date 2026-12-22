import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';
import 'daos/product_dao.dart';

/// Shared single stream of active products + optimistic effective stock (`PERF-04`).
final activeProductsProvider =
    StreamProvider.autoDispose<List<ProductWithEffectiveStock>>((ref) {
      return ref.watch(appDatabaseProvider).productDao.watchActiveProducts();
    });

final activeCategoriesProvider = StreamProvider.autoDispose<List<LocalCategory>>(
  (ref) {
    return ref.watch(appDatabaseProvider).productDao.watchActiveCategories();
  },
);

final productSearchProvider =
    StreamProvider.autoDispose.family<List<ProductWithEffectiveStock>, String>((
      ref,
      query,
    ) {
      return ref
          .watch(appDatabaseProvider)
          .productDao
          .searchActiveProducts(query);
    });

final productByIdProvider =
    StreamProvider.autoDispose.family<ProductWithEffectiveStock?, String>((
      ref,
      productId,
    ) {
      return ref
          .watch(appDatabaseProvider)
          .productDao
          .watchProductById(productId);
    });
