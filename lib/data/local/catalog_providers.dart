import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';
import 'daos/product_dao.dart';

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
