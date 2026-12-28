import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_cues/mpx_cues.dart';
import 'package:mpx_cues/testing.dart';

const _tick = SampleSource.asset('tick.wav', package: 'sounds');
const _bell = SampleSource.file('/home/someone/bell.wav');

void main() {
  late FakeSoundArbiter arbiter;
  late FakeSampleHands hands;
  late PolicySamplePlayer player;

  setUp(() {
    arbiter = FakeSoundArbiter();
    hands = FakeSampleHands();
    player = PolicySamplePlayer(
      arbiter: arbiter,
      hands: hands,
      policy: const SamplePolicy(),
    );
  });
  tearDown(() => player.dispose());

  test('a play is a passing claim for as long as it sounds', () async {
    await player.load(_tick);
    final playback = player.play(_tick);
    expect(arbiter.last.claim, const SoundClaim(SoundKind.shortSound));
    expect(arbiter.last.isOver, isFalse);
    hands.voices.single.finish();
    expect(await playback.ended, SampleEnd.finished);
    expect(arbiter.last.isOver, isTrue);
  });

  test('a notice files its own kind; a tone asked for does not', () async {
    await player.load(_bell);
    player.play(_bell, use: SampleUse.notification);
    expect(arbiter.last.claim.kind, SoundKind.notificationSound);
    player.play(_bell, use: SampleUse.askedFor);
    expect(arbiter.last.claim.kind, SoundKind.shortSound);
  });

  test('the platform is told what a play is for', () async {
    await player.load(_tick);
    for (final use in SampleUse.values) {
      player.play(_tick, use: use);
    }
    expect([for (final voice in hands.voices) voice.use], SampleUse.values);
  });

  test('a dropped claim plays no sound, and the haptic still plays', () async {
    final haptics = FakeHapticPlayer();
    await player.load(_tick);
    arbiter.refuseNext = SoundRefusal.microphoneTaken;
    final playback = player.play(_tick);
    haptics.play(HapticKind.light);
    expect(await playback.ended, SampleEnd.silent);
    expect(hands.voices, isEmpty);
    expect(haptics.played, [HapticKind.light]);
  });

  test('a sample that is not loaded files no claim', () async {
    hands.holdsLoads = true;
    player.play(_tick);
    expect(arbiter.handles, isEmpty);
    expect(hands.loads, [_tick]);
    player.play(_tick);
    expect(hands.loads, [_tick], reason: 'one load is under way already');
  });

  test('a load that failed is tried again (B-02)', () async {
    hands.broken.add(_tick);
    await player.load(_tick);
    hands.broken.clear();
    player.play(_tick);
    await pumpEventQueue();
    expect(player.isLoaded(_tick), isTrue);
  });

  test('the level of the verdict and the volume are both heard', () async {
    await player.load(_tick);
    player.play(_tick, volume: .5);
    expect(hands.voices.last.volume, .5);
    player.play(_tick, volume: 7);
    expect(hands.voices.last.volume, 1);
  });

  test('a verdict that takes the sound ends it', () async {
    await player.load(_tick);
    final playback = player.play(_tick);
    arbiter.last.give(const SoundVerdict.stop());
    expect(await playback.ended, SampleEnd.stopped);
    expect(hands.sounding, isEmpty);
    expect(arbiter.last.isOver, isTrue);
  });

  test('a start the platform refuses is silent and holds nothing', () async {
    hands.startsVoices = false;
    await player.load(_tick);
    expect(await player.play(_tick).ended, SampleEnd.silent);
    expect(arbiter.last.isOver, isTrue);
  });

  test('a host may set another number of voices', () async {
    final player = PolicySamplePlayer(
      arbiter: arbiter,
      hands: hands,
      policy: const SamplePolicy(voices: 2),
    );
    await player.load(_tick);
    final first = player.play(_tick);
    player
      ..play(_tick)
      ..play(_tick);
    expect(await first.ended, SampleEnd.stopped);
    expect(hands.sounding, hasLength(2));
  });

  group('a lost sound service', () {
    test('has every loaded sample opened again (B-52)', () async {
      await player.load(_tick);
      await player.load(_bell);
      hands
        ..loseService()
        ..loads.clear();
      arbiter.reset();
      expect(player.isLoaded(_tick), isFalse);
      await pumpEventQueue();
      expect(hands.loads, [_tick, _bell]);
      expect(hands.open, {_tick, _bell});
      player.play(_tick);
      expect(hands.sounding, hasLength(1));
    });

    test('in the middle of a load: the later one counts', () async {
      hands.holdsLoads = true;
      final loading = player.load(_tick);
      arbiter.reset();
      hands.answerNext();
      await pumpEventQueue();
      expect(player.isLoaded(_tick), isFalse);
      hands.answerNext();
      await loading;
      expect(player.isLoaded(_tick), isTrue);
    });
  });

  test('a disposed player is silent and lets its claims go', () async {
    await player.load(_tick);
    final playback = player.play(_tick);
    await player.dispose();
    expect(await playback.ended, SampleEnd.stopped);
    expect(arbiter.last.isOver, isTrue);
    expect(hands.isDisposed, isTrue);
    expect(await player.play(_tick).ended, SampleEnd.silent);
    arbiter.reset();
    expect(hands.loads, [_tick]);
  });

  test('says what was silent and why, and no file name', () async {
    final diagnostics = RecordingDiagnostics.install();
    hands.broken.add(_bell);
    await player.load(_bell);
    player.play(_tick);
    final events = diagnostics.events;
    expect(
      [for (final event in events) event.op],
      [CueOp.sampleNotLoaded, CueOp.sampleSilent],
    );
    expect(events.first.fields, {'sample': 'file'});
    expect(events.last.fields, {
      'sample': 'packages/sounds/tick.wav',
      'reason': 'not loaded',
    });
  });

  test('a source is a value', () {
    expect(_tick, const SampleSource.asset('packages/sounds/tick.wav'));
    expect({_bell, SampleSource.file(_bell.path)}, hasLength(1));
    expect(_bell, isNot(_tick));
  });
}

extension on SampleSource {
  String get path => (this as SampleSource$File).path;
}
