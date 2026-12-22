import 'package:drift/drift.dart';

import '../converters/decimal_converter.dart';

@TableIndex(name: 'ix_local_cart_items_cart_id', columns: {#cartId})
class LocalCartItems extends Table {
  TextColumn get lineKey => text()();
  TextColumn get cartId => text()();
  TextColumn get productId => text()();
  TextColumn get quantity => text().map(const DecimalConverter())();
  TextColumn get unitPriceSnapshot => text().map(const DecimalConverter())();
  TextColumn get lineTotal => text().map(const DecimalConverter())();
  BoolColumn get enteredByPrice =>
      boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {lineKey};
}
