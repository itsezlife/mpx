import 'dart:async';

import 'package:flutter/foundation.dart';

/// Runs one of a burst of taps: the first, then none until [window] is over.
///
/// For the controls whose action is a host's (a sheet, a route), which the
/// browser cannot tell has begun. Its owner disposes it.
final class FileTapGuard {
  /// The time in which a second tap is the same one.
  static const Duration window = Duration(milliseconds: 500);

  Timer? _closed;

  /// Runs [action], unless one ran within [window].
  void run(VoidCallback action) {
    if (_closed?.isActive ?? false) return;
    _closed = Timer(window, () {});
    action();
  }

  /// Ends the window.
  void dispose() => _closed?.cancel();
}
