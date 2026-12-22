import 'dart:convert';

/// Masks sensitive credentials, PII, and optionally cost fields before
/// rendering diagnostic payloads or writing logs (`SEC-03`, `SEC-04`).
abstract final class DiagnosticRedactor {
  static const String _mask = '***';

  static const Set<String> _sensitiveKeys = <String>{
    'password',
    'current_password',
    'new_password',
    'access_token',
    'refresh_token',
    'authorization',
    'token',
    'phone',
    'secret',
    'api_key',
  };

  static const Set<String> _costKeys = <String>{
    'cost_price',
    'input_cost',
    'unit_cost',
    'unit_cost_snapshot',
    'total_cost',
  };

  static dynamic redactValue(dynamic value, {bool redactCostFields = false}) {
    if (value is Map) {
      final result = <String, dynamic>{};
      for (final entry in value.entries) {
        final key = entry.key.toString();
        final lower = key.toLowerCase();
        if (_sensitiveKeys.contains(lower) ||
            (redactCostFields && _costKeys.contains(lower))) {
          result[key] = _mask;
        } else {
          result[key] = redactValue(
            entry.value,
            redactCostFields: redactCostFields,
          );
        }
      }
      return result;
    }
    if (value is List) {
      return value
          .map((item) => redactValue(item, redactCostFields: redactCostFields))
          .toList(growable: false);
    }
    return value;
  }

  static String redactJsonString(
    String rawJson, {
    bool redactCostFields = false,
  }) {
    try {
      final decoded = jsonDecode(rawJson);
      final redacted = redactValue(decoded, redactCostFields: redactCostFields);
      return const JsonEncoder.withIndent('  ').convert(redacted);
    } catch (_) {
      return '[Diagnostika ma\'lumoti yashirilgan]';
    }
  }
}
