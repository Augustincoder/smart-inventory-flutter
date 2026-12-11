import 'package:drift/drift.dart';

import '../converters/decimal_converter.dart';

@TableIndex(name: 'ix_local_products_barcode', columns: {#barcode})
@TableIndex(name: 'ix_local_products_short_code', columns: {#shortCode})
class LocalProducts extends Table {
  TextColumn get id => text()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get barcode => text().nullable()();
  TextColumn get shortCode => text().nullable()();
  TextColumn get name => text()();
  TextColumn get unitType => text()();
  TextColumn get packageName => text().nullable()();
  TextColumn get packageQty => text().map(const DecimalConverter())();
  TextColumn get costPrice => text().map(const DecimalConverter()).nullable()();
  TextColumn get sellingPrice => text().map(const DecimalConverter())();
  TextColumn get minStock => text().map(const DecimalConverter())();
  TextColumn get serverStock => text().map(const DecimalConverter())();
  BoolColumn get isQuickPick => boolean().withDefault(const Constant(false))();
  IntColumn get version => integer().withDefault(const Constant(1))();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
