import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';

final deviceIdProvider = Provider<String>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return DeviceIdService(prefs).getOrCreate();
});

/// Generates and persists a stable device identifier (`android-<uuid>`).
class DeviceIdService {
  DeviceIdService(this._prefs);

  static const String _storageKey = 'device_id';
  final SharedPreferences _prefs;

  String getOrCreate() {
    final existing = _prefs.getString(_storageKey);
    if (existing != null && existing.trim().isNotEmpty) {
      return existing;
    }
    final created = 'android-${const Uuid().v4()}';
    // Persist asynchronously in background; SharedPreferences updates memory immediately.
    unawaited(_prefs.setString(_storageKey, created));
    return created;
  }
}
