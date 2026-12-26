import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// What a host's recogniser makes of the sound of one recording or dictation.
///
/// Sound given before [goLive] waits for it, so that the text begins where the
/// recording does. It tells of every new text, and of a failure.
final class SpeechText extends ChangeNotifier {
  /// Creates the text of a sound for [ownerKey].
  ///
  /// It goes on after [before], which is as long as [at]. When what is
  /// [following]ed still waits for its last words, they come in too, cut to
  /// [kept].
  SpeechText(
    this._recogniser,
    this._ownerKey, {
    SpokenText before = const SpokenText(),
    Duration at = Duration.zero,
    SpeechText? following,
    RecordTrim? kept,
  }) : _before = before,
       _at = at {
    if (following == null || following._isOver) return;
    following.addListener(() {
      _before = following.text.within(kept);
      _tell();
    });
  }

  final RecordRecogniser _recogniser;
  final Object _ownerKey;
  final Duration _at;
  final StreamController<Float32List> _sound = StreamController();
  final Completer<void> _over = Completer<void>();
  StreamSubscription<SpokenText>? _listening;
  SpokenText _before;
  SpokenText _heard = const SpokenText();
  bool _isDropped = false;

  /// Whether the recogniser was asked.
  bool isLive = false;

  /// Whether it broke down.
  bool hasFailed = false;

  bool get _isOver => _over.isCompleted;

  /// What was said so far.
  SpokenText get text => _before.followedBy(_heard, at: _at);

  void _tell() {
    if (!_isDropped) notifyListeners();
  }

  /// Gives the next [block] of sound.
  void hear(Float32List block) {
    if (!_isOver && !_sound.isClosed) _sound.add(block);
  }

  /// Asks the recogniser. Once.
  void goLive() {
    if (isLive || _isOver) return;
    isLive = true;
    try {
      _listening = _recogniser
          .recognise(_ownerKey, _sound.stream)
          .listen(
            (text) {
              _heard = text;
              _tell();
            },
            onError: (Object _) => _fail(),
            onDone: _end,
          );
    } on Object {
      _fail();
    }
  }

  /// The sound is over; the last words may still come.
  void endSound() {
    if (!_sound.isClosed) unawaited(_sound.close());
    if (!isLive) drop();
  }

  /// Ends the sound and waits for the last words, [within] this long; then the
  /// text is final.
  Future<void> finish({required Duration within}) async {
    endSound();
    final late = Timer(within, _end);
    await _over.future;
    late.cancel();
  }

  void _fail() {
    if (_isOver) return;
    hasFailed = true;
    _end();
    _tell();
  }

  void _end() {
    if (_isOver) return;
    _over.complete();
    unawaited(_listening?.cancel());
    if (!_sound.isClosed) unawaited(_sound.close());
  }

  /// Lets the recogniser go. The text stays as it is.
  void drop() {
    _isDropped = true;
    _end();
  }
}
