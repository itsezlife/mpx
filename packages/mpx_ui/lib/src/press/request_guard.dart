import 'dart:async';

/// Runs one of a burst of requests: the first, then none while it is still
/// under way and until [window] is over.
///
/// For the controls whose action leaves the surface (a system prompt, the
/// settings, a camera, a route), where a second tap of a burst would ask for
/// the same thing again. Several controls that ask for one thing share one
/// guard. Its owner disposes it.
final class RequestGuard {
  /// Creates an open guard.
  RequestGuard({this.window = defaultWindow});

  /// The [window] unless given another.
  static const Duration defaultWindow = Duration(milliseconds: 500);

  /// The time from a request in which a second one is the same one.
  final Duration window;

  Timer? _closed;
  bool _running = false;

  /// Whether a request runs or ran within [window], so that another is the
  /// same one.
  bool get isClosed => _running || (_closed?.isActive ?? false);

  /// Runs [action], unless the guard [isClosed]. Completes with it, at once
  /// when it was dropped.
  Future<void> run(FutureOr<void> Function() action) async {
    if (isClosed) return;
    _running = true;
    _closed = Timer(window, () {});
    try {
      await action();
    } finally {
      _running = false;
    }
  }

  /// Ends the window.
  void dispose() => _closed?.cancel();
}
