import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Compile-time and runtime configuration for Smart Inventory API.
abstract final class AppConfig {
  static const String defaultApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://p01--smart-inventory--y84zd8ypcccq.code.run',
  );

  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 20);
  static const Duration sendTimeout = Duration(seconds: 20);
}

/// Must be overridden in `main.dart` with the initialized [SharedPreferences].
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError(
    'sharedPreferencesProvider must be overridden in ProviderScope',
  );
});

final apiBaseUrlProvider = NotifierProvider<ApiBaseUrlNotifier, String>(
  ApiBaseUrlNotifier.new,
);

/// Manages the persisted backend base URL with validation and reset support.
class ApiBaseUrlNotifier extends Notifier<String> {
  static const String _storageKey = 'api_base_url';

  @override
  String build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final saved = prefs.getString(_storageKey);
    if (saved != null && isValidUrl(saved)) {
      return normalizeUrl(saved);
    }
    return normalizeUrl(AppConfig.defaultApiBaseUrl);
  }

  /// Validates that [raw] uses `https://` (or `http://` in non-release builds)
  /// with a non-empty host.
  static bool isValidUrl(String raw, {bool allowHttp = !kReleaseMode}) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return false;
    final validScheme =
        uri.scheme == 'https' || (allowHttp && uri.scheme == 'http');
    return validScheme && uri.host.isNotEmpty;
  }

  /// Normalizes URL by trimming whitespace and trailing slashes.
  static String normalizeUrl(String raw) {
    var cleaned = raw.trim();
    while (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    return cleaned;
  }

  Future<void> setUrl(String raw) async {
    if (!isValidUrl(raw)) {
      throw ArgumentError('Invalid server URL: $raw');
    }
    final normalized = normalizeUrl(raw);
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(_storageKey, normalized);
    state = normalized;
  }

  Future<void> resetToDefault() async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.remove(_storageKey);
    state = normalizeUrl(AppConfig.defaultApiBaseUrl);
  }
}
