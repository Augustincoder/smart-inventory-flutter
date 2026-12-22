/// Per-barcode cooldown and optional frame-exit filter for continuous camera
/// scanning (`SCAN-01`, default cooldown 1500 ms).
class BarcodeDebouncer {
  BarcodeDebouncer({
    this.cooldown = const Duration(milliseconds: 1500),
    this.requireFrameExit = false,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration cooldown;
  final bool requireFrameExit;
  final DateTime Function() _clock;
  final Map<String, DateTime> _lastSeen = <String, DateTime>{};
  final Set<String> _currentlyVisible = <String>{};

  /// Updates which barcodes are visible in the current camera frame so
  /// [requireFrameExit] can prevent double-scans while a product stays still.
  void observeFrame(Set<String> visibleCodes) {
    final normalized = visibleCodes
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toSet();
    _currentlyVisible.retainAll(normalized);
  }

  /// Returns `true` if [rawCode] is non-empty, outside its cooldown window,
  /// and (when [requireFrameExit] is enabled) was not already held in frame.
  bool shouldAccept(String rawCode) {
    final code = rawCode.trim();
    if (code.isEmpty) return false;

    if (requireFrameExit && _currentlyVisible.contains(code)) {
      return false;
    }

    final now = _clock();
    if (_lastSeen.length > 100) {
      _lastSeen.removeWhere((_, ts) => now.difference(ts) >= cooldown);
    }
    final previous = _lastSeen[code];
    if (previous != null && now.difference(previous) < cooldown) {
      return false;
    }

    _lastSeen[code] = now;
    if (requireFrameExit) {
      _currentlyVisible.add(code);
    }
    return true;
  }

  void clearVisible() => _currentlyVisible.clear();

  void reset() {
    _lastSeen.clear();
    _currentlyVisible.clear();
  }
}
