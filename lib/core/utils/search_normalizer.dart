/// Normalizes Uzbek apostrophe variants and case for fast, consistent search (`PERF-02`).
abstract final class SearchNormalizer {
  static final RegExp _apostropheVariants = RegExp(r'[‘’ʻ`ʼ]');

  static String normalize(String raw) {
    return raw.trim().toLowerCase().replaceAll(_apostropheVariants, "'");
  }

  static bool matches(String target, String query) {
    final normQuery = normalize(query);
    if (normQuery.isEmpty) return true;
    return normalize(target).contains(normQuery);
  }
}
