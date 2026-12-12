import 'dart:async';

/// Runs an async save shortly after the last change.
///
/// Used by draft-backed forms so typing is not blocked by SQLite writes while
/// every intermediate edit is still persisted before the OS can kill the app.
class DebouncedSaver {
  DebouncedSaver(this._save, {this.delay = const Duration(milliseconds: 350)});

  final Future<void> Function() _save;
  final Duration delay;
  Timer? _timer;

  void schedule() {
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(_save()));
  }

  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    await _save();
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
