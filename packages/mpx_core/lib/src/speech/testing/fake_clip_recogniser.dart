import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/speech/clip_file.dart';
import 'package:mpx_core/src/speech/clip_recogniser.dart';
import 'package:mpx_core/src/speech/speech_failure.dart';
import 'package:mpx_core/src/speech/spoken_language.dart';
import 'package:mpx_core/src/speech/spoken_text.dart';

/// A [ClipRecogniser] that hears one text in every file, or what a test tells.
final class FakeClipRecogniser implements ClipRecogniser {
  /// Creates a recogniser. It hears [text] in a file with any byte in it, and
  /// nothing in an empty one.
  FakeClipRecogniser({
    this.text = const SpokenText([
      SpokenWord('one', start: Duration.zero, end: Duration(seconds: 1)),
      SpokenWord(
        ' two',
        start: Duration(seconds: 1),
        end: Duration(seconds: 2),
      ),
    ]),
    this.language = const SpokenLanguage('en'),
    this.writer = const SpeechWriter(place: SpeechPlace.device, name: 'fake'),
    this.holds = false,
  });

  /// What it hears.
  SpokenText text;

  /// The language it tells when none is asked for.
  SpokenLanguage language;

  /// Who it says wrote it.
  SpeechWriter writer;

  /// Whether a hearing waits for what a test tells with
  /// [FakeClipListening.tell].
  bool holds;

  /// Every hearing that began, oldest first.
  final List<FakeClipListening> listenings = [];

  /// The latest hearing.
  FakeClipListening get last => listenings.last;

  final ValueNotifier<SpeechFailure?> _refusal = ValueNotifier(null);

  /// What [refusalOf] says of every clip.
  SpeechFailure? get refusal => _refusal.value;
  set refusal(SpeechFailure? value) => _refusal.value = value;

  @override
  Listenable get refusals => _refusal;

  @override
  SpeechFailure? refusalOf(SpokenClip clip) => refusal;

  @override
  Stream<ClipHearing> hear(SpokenClip clip, {SpokenLanguage? language}) =>
      FakeClipListening._(this, clip, language)._events.stream;
}

/// One hearing of a [FakeClipRecogniser].
final class FakeClipListening {
  FakeClipListening._(this._owner, this.clip, this.language) {
    _events
      ..onListen = () {
        _owner.listenings.add(this);
        unawaited(_run());
      }
      ..onCancel = () {
        if (!_events.isClosed) isLetGo = true;
        return _release();
      };
  }

  final FakeClipRecogniser _owner;
  final StreamController<ClipHearing> _events = StreamController(sync: true);
  ClipFile? _file;

  /// What is heard.
  final SpokenClip clip;

  /// The language it was asked for.
  final SpokenLanguage? language;

  /// Whether it was let go before it was done.
  bool isLetGo = false;

  /// Gives [hearing]; the file is released before the last one.
  Future<void> tell(ClipHearing hearing) async {
    if (isLetGo || _events.isClosed) return;
    final isLast =
        hearing is ClipHearing$Heard || hearing is ClipHearing$Failed;
    if (isLast) await _release();
    if (isLetGo || _events.isClosed) return;
    _events.add(hearing);
    if (isLast) unawaited(_events.close());
  }

  Future<void> _run() async {
    if (_owner.refusal case final reason?) {
      return tell(ClipHearing.failed(reason));
    }
    await tell(const ClipHearing.waiting());
    final Uint8List bytes;
    try {
      final file = _file = await clip.open();
      if (isLetGo) return _release();
      bytes = await file.read();
    } on Object {
      return tell(const ClipHearing.failed(SpeechFailure.unreachable()));
    }
    if (_owner.holds) return;
    await tell(const ClipHearing.hearing());
    if (bytes.isEmpty || _owner.text.isEmpty) {
      return tell(const ClipHearing.failed(SpeechFailure.noSpeech()));
    }
    await tell(
      ClipHearing.heard(
        HeardClip(
          text: _owner.text,
          language: language ?? _owner.language,
          writer: _owner.writer,
        ),
      ),
    );
  }

  Future<void> _release() async => _file?.release();
}
