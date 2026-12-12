import 'package:drift/drift.dart';

/// Persists in-progress multi-step forms so switching apps or Android killing
/// the process never loses the user's work.
class FormDrafts extends Table {
  TextColumn get draftKey => text()();
  TextColumn get payloadJson => text()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {draftKey};
}
