import 'package:drift/drift.dart';

import '../converters/decimal_converter.dart';

@TableIndex(name: 'ix_local_return_events_event_id', columns: {#eventId})
@TableIndex(name: 'ix_local_return_events_sale_id', columns: {#saleId})
class LocalReturnEvents extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get eventId => text()();
  TextColumn get saleId => text()();
  TextColumn get saleItemId => text()();
  TextColumn get productId => text()();
  TextColumn get quantity => text().map(const DecimalConverter())();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime()();
}
