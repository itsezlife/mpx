import 'dart:async';
import 'dart:typed_data';

import 'package:mpx_core/src/recording/record_speech.dart';
import 'package:mpx_core/src/recording/spoken_text.dart';

/// A [RecordRecogniser] that hears what a test tells it with
/// [FakeRecordListening.say].
final class FakeRecordRecogniser implements RecordRecogniser {
  /// Creates a recogniser.
  FakeRecordRecogniser({this.endsWithSound = true});

  /// Whether a listening is over as soon as its sound is, or only when a test
  /// calls [FakeRecordListening.finish].
  bool endsWithSound;

  /// Every listening begun, oldest first.
  final List<FakeRecordListening> listenings = [];

  /// The latest listening.
  FakeRecordListening get last => listenings.last;

  @override
  Stream<SpokenText> recognise(Object ownerKey, Stream<Float32List> sound) {
    final listening = FakeRecordListening._(this, ownerKey, sound);
    listenings.add(listening);
    return listening._texts.stream;
  }
}

/// One listening of a [FakeRecordRecogniser].
final class FakeRecordListening {
  FakeRecordListening._(this._owner, this.ownerKey, Stream<Float32List> sound) {
    _texts
      ..onListen = () {
        _sound = sound.listen(
          (block) => samples += block.length,
          onDone: () {
            isSoundDone = true;
            if (_owner.endsWithSound) finish();
          },
        );
      }
      ..onCancel = () {
        if (!isOver) isLetGo = true;
        return _sound?.cancel();
      };
  }

  final FakeRecordRecogniser _owner;
  final StreamController<SpokenText> _texts = StreamController(sync: true);
  StreamSubscription<Float32List>? _sound;

  /// Whose speech it is.
  final Object ownerKey;

  /// How many samples it heard.
  int samples = 0;

  /// Whether the sound ended.
  bool isSoundDone = false;

  /// Whether the listener let it go before it was done.
  bool isLetGo = false;

  /// Whether it gives no text any more by itself.
  bool get isOver => _texts.isClosed;

  /// Gives [text], the whole of it so far.
  void say(SpokenText text) {
    if (!isOver && !isLetGo) _texts.add(text);
  }

  /// Is done, with [text] as the last words.
  void finish([SpokenText? text]) {
    if (isOver) return;
    if (text != null) say(text);
    unawaited(_texts.close());
  }

  /// Breaks down.
  void fail() {
    if (isOver || isLetGo) return;
    _texts.addError(StateError('The recogniser broke down.'));
    unawaited(_texts.close());
  }
}
