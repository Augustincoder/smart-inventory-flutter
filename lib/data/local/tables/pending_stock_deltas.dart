import 'package:drift/drift.dart';

import '../converters/decimal_converter.dart';

@TableIndex(name: 'ix_pending_deltas_event_id', columns: {#eventId})
@TableIndex(name: 'ix_pending_deltas_product_id', columns: {#productId})
class PendingStockDeltas extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get eventId => text()();
  TextColumn get productId => text()();
  TextColumn get delta => text().map(const DecimalConverter())();
  TextColumn get state => text().withDefault(const Constant('active'))();
}
