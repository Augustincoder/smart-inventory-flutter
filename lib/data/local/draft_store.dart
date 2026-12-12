import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';

final draftStoreProvider = Provider<DraftStore>((ref) {
  return DraftStore(ref.watch(appDatabaseProvider));
});

/// Lightweight JSON draft storage backed by the app-private SQLite database.
///
/// Drafts may contain cost prices, so they are kept in the same local database
/// the app already uses for stock data rather than in `SharedPreferences`.
class DraftStore {
  DraftStore(this._db);

  final AppDatabase _db;

  Future<void> save(String key, Map<String, dynamic> payload) async {
    await _db
        .into(_db.formDrafts)
        .insertOnConflictUpdate(
          FormDraftsCompanion.insert(
            draftKey: key,
            payloadJson: jsonEncode(payload),
            updatedAt: DateTime.now().toUtc(),
          ),
        );
  }

  Future<Map<String, dynamic>?> load(String key) async {
    final row = await (_db.select(
      _db.formDrafts,
    )..where((t) => t.draftKey.equals(key))).getSingleOrNull();
    if (row == null) return null;
    try {
      final decoded = jsonDecode(row.payloadJson);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      // Corrupt draft: drop it so the form can start clean.
      await delete(key);
    }
    return null;
  }

  Future<void> delete(String key) async {
    await (_db.delete(
      _db.formDrafts,
    )..where((t) => t.draftKey.equals(key))).go();
  }
}
