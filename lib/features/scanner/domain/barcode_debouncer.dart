/// Per-barcode cooldown filter for continuous camera scanning (default 1500 ms).
class BarcodeDebouncer {
  BarcodeDebouncer({
    this.cooldown = const Duration(milliseconds: 1500),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration cooldown;
  final DateTime Function() _clock;
  final Map<String, DateTime> _lastSeen = <String, DateTime>{};

  /// Returns `true` if [rawCode] is non-empty and outside its cooldown window.
  bool shouldAccept(String rawCode) {
    final code = rawCode.trim();
    if (code.isEmpty) return false;

    final now = _clock();
    final previous = _lastSeen[code];
    if (previous != null && now.difference(previous) < cooldown) {
      return false;
    }

    _lastSeen[code] = now;
    return true;
  }

  void reset() => _lastSeen.clear();
}
