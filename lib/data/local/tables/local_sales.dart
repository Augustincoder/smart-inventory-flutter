import 'package:drift/drift.dart';

import '../converters/decimal_converter.dart';

class LocalSales extends Table {
  TextColumn get id => text()();
  TextColumn get totalAmount => text().map(const DecimalConverter())();
  TextColumn get discountAmount =>
      text()
          .map(const DecimalConverter())
          .withDefault(const Constant('0.00'))();
  TextColumn get paymentType => text()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get soldAt => dateTime()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  TextColumn get warningsJson => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
