import 'package:drift/drift.dart';

/// Persists active and held POS carts per user so process death or app restart
/// never loses in-progress customer baskets (`POS-02`).
@TableIndex(name: 'ix_local_carts_user_id', columns: {#userId})
class LocalCarts extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get status => text()(); // 'active' | 'held'
  TextColumn get label => text().nullable()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}
