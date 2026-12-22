import 'package:drift/drift.dart';

import '../converters/decimal_converter.dart';

@TableIndex(name: 'ix_local_sale_payments_sale_id', columns: {#saleId})
class LocalSalePayments extends Table {
  TextColumn get id => text()();
  TextColumn get saleId => text()();
  TextColumn get method => text()();
  TextColumn get amount => text().map(const DecimalConverter())();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}
