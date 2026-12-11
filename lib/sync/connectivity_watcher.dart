import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Abstraction over network connectivity so tests can simulate online/offline transitions.
abstract interface class ConnectivityWatcher {
  Future<bool> isOnline();
  Stream<bool> get onOnlineChanged;
}

final connectivityWatcherProvider = Provider<ConnectivityWatcher>((ref) {
  return ConnectivityPlusWatcher(Connectivity());
});

class ConnectivityPlusWatcher implements ConnectivityWatcher {
  ConnectivityPlusWatcher(this._connectivity);

  final Connectivity _connectivity;

  bool _hasConnection(List<ConnectivityResult> results) {
    return results.any((r) => r != ConnectivityResult.none);
  }

  @override
  Future<bool> isOnline() async {
    final results = await _connectivity.checkConnectivity();
    return _hasConnection(results);
  }

  @override
  Stream<bool> get onOnlineChanged {
    return _connectivity.onConnectivityChanged
        .map(_hasConnection)
        .distinct();
  }
}
