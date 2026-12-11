import 'package:drift/drift.dart';

import '../converters/decimal_converter.dart';

@TableIndex(name: 'ix_local_sale_items_sale_id', columns: {#saleId})
class LocalSaleItems extends Table {
  TextColumn get id => text()();
  TextColumn get saleId => text()();
  TextColumn get productId => text()();
  TextColumn get productNameSnapshot => text()();
  TextColumn get unitTypeSnapshot => text()();
  TextColumn get quantity => text().map(const DecimalConverter())();
  TextColumn get returnedQuantity =>
      text()
          .map(const DecimalConverter())
          .withDefault(const Constant('0.000'))();
  TextColumn get unitPrice => text().map(const DecimalConverter())();
  TextColumn get lineTotal => text().map(const DecimalConverter())();

  @override
  Set<Column> get primaryKey => {id};
}
