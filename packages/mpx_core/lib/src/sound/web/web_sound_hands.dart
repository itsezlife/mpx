import 'dart:async';

import 'package:mpx_core/src/sound/sound_hands.dart';
import 'package:mpx_core/src/sound/sound_kind.dart';
import 'package:mpx_core/src/sound/web/sound_tabs.dart';

/// The web's [SoundHands]. A page has no sound of its own to ask for: there is
/// the pause of the app's other tabs, and the browser's refusal to let a page
/// sound before its user has touched it.
///
/// Any two tabs of the app pause each other, whoever is signed in to them: a
/// start in one is [SoundSystemEvent.anotherTab] in the others.
///
/// It touches no media element and no audio context. Output devices are the
/// elements' own on the web, so where a claim is heard is not acted on here.
final class WebSoundHands implements SoundHands {
  /// Creates hands over [tabs], which they own.
  ///
  /// [mayStart] says whether the browser lets the page start a sound now;
  /// what the browser says when not given. A host that knows better (an
  /// installed app whose sound is always allowed) answers for itself.
  WebSoundHands(SoundTabs tabs, {bool Function()? mayStart})
    : _tabs = tabs,
      _mayStart = mayStart ?? (() => tabs.allowsStart) {
    _tabs.onStart = _onStart;
  }

  /// The hands of this page, or null off the web.
  ///
  /// The tabs that name the same [channel] pause each other. A channel reaches
  /// the whole origin, so two apps served from one origin name their own.
  static WebSoundHands? inBrowser({
    String channel = defaultChannel,
    bool Function()? mayStart,
  }) => switch (SoundTabs.inBrowser(channel)) {
    null => null,
    final tabs => WebSoundHands(tabs, mayStart: mayStart),
  };

  /// The channel when a host names none.
  static const String defaultChannel = 'dev.mpx.sound';

  final SoundTabs _tabs;
  final bool Function() _mayStart;
  final StreamController<SoundSignal> _signals = StreamController.broadcast();

  /// The kinds that sound in this tab, as far as the other tabs were told.
  List<SoundKind> _told = const [];
  bool _isDisposed = false;

  @override
  Stream<SoundSignal> get signals => _signals.stream;

  @override
  Future<SoundApplied> apply(SoundDecision decision) async {
    if (_isDisposed) return SoundApplied.failed;
    switch (decision) {
      case SoundDecision$Rest():
        _told = const [];
      case SoundDecision$Hold(:final kinds, :final pausesOtherTabs):
        final starting = [...kinds];
        _told.forEach(starting.remove);
        // The microphone has the browser's own question; only what is played
        // needs a touch first.
        if (starting.any((kind) => !kind.usesMicrophone) && !_mayStart()) {
          return SoundApplied.failed;
        }
        _told = kinds;
        // Not for what merely goes on: that would silence a tab that sounds
        // beside a recording here.
        if (pausesOtherTabs && starting.isNotEmpty) _tabs.tellStart();
    }
    return SoundApplied.done;
  }

  void _onStart() {
    if (_isDisposed) return;
    // Whatever sounds here again starts anew.
    _told = const [];
    _signals.add(const SoundSignal.began(SoundSystemEvent.anotherTab));
  }

  @override
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    _tabs
      ..onStart = null
      ..close();
    await _signals.close();
  }
}
