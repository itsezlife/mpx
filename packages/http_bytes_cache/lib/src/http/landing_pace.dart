/// When the bytes of a body are due to be written: a fast one in large pieces,
/// a slow one little by little, so that a reader has what came.
final class LandingPace {
  /// A write is due at [bytes], or once the first of them is [wait] old.
  LandingPace(this.bytes);

  /// Bytes that are written at once.
  final int bytes;

  /// The longest that bytes which came are held back while others follow.
  static const Duration wait = Duration(milliseconds: 250);

  final Stopwatch _held = Stopwatch();

  /// Whether the [pending] bytes are due, the last of them just come.
  bool isDue(int pending) {
    if (pending >= bytes) return true;
    _held.start();
    return _held.elapsed >= wait;
  }

  /// They were written.
  void written() => _held
    ..stop()
    ..reset();
}
