import 'package:mpx_core/src/sound/ear/raise_detector.dart';

/// A [RaiseDetector] without sensors: the phone is where a test puts it.
final class FakeRaiseDetector implements RaiseDetector {
  /// Creates a detector of a phone away from the ear.
  FakeRaiseDetector();

  /// What the ear is for.
  RaiseUse used = RaiseUse.none;

  /// The surfaces that entered, the one in front last.
  final List<RaiseSurface> surfaces = [];

  /// Whether [dispose] ran.
  bool isDisposed = false;

  final List<void Function()> _listeners = [];
  RaiseSurface? _told;

  @override
  bool isAtEar = false;

  @override
  void addEarListener(void Function() listener) => _listeners.add(listener);

  @override
  void removeEarListener(void Function() listener) =>
      _listeners.remove(listener);

  @override
  void use(RaiseUse use) {
    if (isDisposed || use == used) return;
    used = use;
    if (use == RaiseUse.none) lower();
  }

  @override
  void enter(RaiseSurface surface) => surfaces
    ..remove(surface)
    ..add(surface);

  @override
  void leave(RaiseSurface surface) => surfaces.remove(surface);

  /// Raises the phone to the ear, if it is for anything; [recordAfter] is what
  /// a surface is told.
  void raise({Duration recordAfter = Duration.zero}) {
    if (isDisposed || used == RaiseUse.none) return;
    final starts = used == RaiseUse.start && !isAtEar;
    final surface = surfaces.lastOrNull;
    if (starts && !(surface?.mayStart() ?? false)) return;
    _move(isAtEar: true);
    if (!starts) return;
    _told = surface;
    surface!.onRaised(recordAfter);
  }

  /// Takes the phone from the ear.
  void lower() {
    if (isDisposed) return;
    _move(isAtEar: false);
    final told = _told;
    _told = null;
    told?.onLowered?.call();
  }

  void _move({required bool isAtEar}) {
    if (isAtEar == this.isAtEar) return;
    this.isAtEar = isAtEar;
    for (final listener in [..._listeners]) {
      if (_listeners.contains(listener)) listener();
    }
  }

  @override
  Future<void> dispose() async {
    isDisposed = true;
    isAtEar = false;
  }
}
