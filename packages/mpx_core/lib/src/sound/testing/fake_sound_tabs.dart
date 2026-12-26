import 'package:mpx_core/src/sound/web/sound_tabs.dart';

/// [SoundTabs] without a browser: tabs made with [FakeSoundTabs.beside] hear
/// each other.
final class FakeSoundTabs implements SoundTabs {
  /// A tab on its own.
  FakeSoundTabs() : _all = [] {
    _all.add(this);
  }

  /// Another tab of the same app as [tab].
  FakeSoundTabs.beside(FakeSoundTabs tab) : _all = tab._all {
    _all.add(this);
  }

  final List<FakeSoundTabs> _all;
  void Function()? _onStart;

  @override
  bool allowsStart = true;

  /// How often this tab told of a start.
  int starts = 0;

  /// Whether [close] ran.
  bool isClosed = false;

  @override
  void tellStart() {
    if (isClosed) return;
    starts++;
    for (final tab in [..._all]) {
      if (!identical(tab, this) && !tab.isClosed) tab._onStart?.call();
    }
  }

  @override
  set onStart(void Function()? listener) => _onStart = listener;

  @override
  void close() => isClosed = true;
}
