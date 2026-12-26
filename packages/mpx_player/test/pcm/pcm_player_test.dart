import 'dart:ffi';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/pcm/pcm_player.dart';

const int _second = OggOpusCodec.sampleRate;

/// What the player hands over at a time in these tests: a device's block.
const int _block = 480;

/// A buzz at [pitch] with some harmonics, as a voiced sound has.
Float32List _voice(int length, {double pitch = 150}) => Float32List.fromList([
  for (var i = 0; i < length; i++)
    [
      for (var n = 1; n <= 6; n++)
        math.sin(2 * math.pi * pitch * n * i / _second) / n,
    ].fold(0, (sum, part) => sum + part * .2),
]);

/// The largest step from one sample to the next: a click is steeper than the
/// sound around it.
double _steepest(Float32List sound) => [
  for (var i = 1; i < sound.length; i++) (sound[i] - sound[i - 1]).abs(),
].reduce(math.max);

/// The pitch of a voiced [sound] between 80 and 400 Hz: the shift at which it
/// is most like itself.
double _pitch(Float32List sound) {
  var best = double.negativeInfinity;
  var period = 0;
  for (var shift = _second ~/ 400; shift <= _second ~/ 80; shift++) {
    var alike = 0.0;
    for (var i = 0; i < sound.length ~/ 2; i++) {
      alike += sound[i] * sound[i + shift];
    }
    if (alike <= best) continue;
    best = alike;
    period = shift;
  }
  return _second / period;
}

/// Lets the player's own thread work.
Future<void> _settle() => Future.delayed(const Duration(milliseconds: 60));

/// Calls the native function at [function] with [user] on another thread.
Future<void> _callApart(int function, int user) => Isolate.run(
  () => Pointer<NativeFunction<Void Function(Pointer<Void>)>>.fromAddress(
    function,
  ).asFunction<void Function(Pointer<Void>)>()(Pointer.fromAddress(user)),
);

void main() {
  final players = <PcmPlayer>[];

  PcmPlayer open(
    Float32List samples, {
    int channels = 1,
    Duration readsIn = Duration.zero,
  }) {
    final player = PcmPlayer.pulled(
      PcmPlayer.drawn(samples, channels: channels, readsIn: readsIn),
    );
    players.add(player);
    return player;
  }

  tearDown(() async {
    for (final player in players) {
      await player.dispose();
    }
    players.clear();
  });

  /// Pulls [frames] as a device would, waiting for the player's thread; the
  /// left channel of it.
  Future<Float32List> pull(PcmPlayer player, int frames) async {
    final left = Float32List(frames);
    for (var at = 0; at < frames; at += _block) {
      if (at % (_block * 10) == 0) await _settle();
      final count = math.min(_block, frames - at);
      final block = player.pull(count);
      for (var i = 0; i < count; i++) {
        left[at + i] = block[i * 2];
      }
    }
    return left;
  }

  group('at the speed of the file', () {
    test('gives the samples as they are, after a rise of 5 ms', () async {
      final sound = _voice(_second ~/ 2);
      final player = open(sound)..play();
      final heard = await pull(player, _second ~/ 4);
      expect(heard.first.abs(), lessThan(.01));
      for (var i = 240; i < heard.length; i++) {
        expect(heard[i], sound[i], reason: 'sample $i');
      }
      expect(player.stats.underruns, 0);
    });

    test('keeps two channels apart', () async {
      final sound = Float32List(_second);
      for (var i = 0; i < _second ~/ 2; i++) {
        sound[i * 2] = .25;
        sound[i * 2 + 1] = -.5;
      }
      final player = open(sound, channels: 2)..play();
      await _settle();
      final block = player.pull(960);
      expect(block[1900], .25);
      expect(block[1901], -.5);
    });

    test('nothing is heard of a volume from before it played', () async {
      final player = open(_voice(_second))
        ..setVolume(0)
        ..play();
      expect(await pull(player, 960), everyElement(0));
    });

    test('is silent until it is played', () async {
      final player = open(_voice(_second));
      await _settle();
      expect(await pull(player, 4800), everyElement(0));
      expect(player.position, 0);
      expect(player.isPlaying, isFalse);
    });

    test('tells of its end once, and stands there', () async {
      final events = <PcmPlayerEvent>[];
      final player = open(_voice(4800));
      player.events.listen(events.add);
      player.play();
      await _settle();
      await pull(player, 9600);
      await _settle();
      expect(events, [PcmPlayerEvent.ended]);
      expect(player.position, 4800);
      expect(player.stats.underruns, 0);
      expect(player.isPlaying, isFalse);
    });
  });

  group('a pause', () {
    test('is silent after 5 ms and stands there', () async {
      final sound = _voice(_second);
      final player = open(sound)..play();
      await pull(player, 4800);
      player.pause();
      expect(player.isPlaying, isFalse);
      final fall = await pull(player, _block);
      for (var i = 1; i < 240; i++) {
        final level = fall[i] / sound[4800 + i];
        expect(level, closeTo(1 - i / 240, .01), reason: 'sample $i');
      }
      expect(fall.sublist(240), everyElement(0));
      expect(player.position, 5040);
      expect(await pull(player, 4800), everyElement(0));
      expect(player.position, 5040);
    });

    test('is left where it was, with a rise', () async {
      final sound = _voice(_second);
      final player = open(sound)..play();
      await pull(player, 4800);
      player.pause();
      await pull(player, 4800);
      player.play();
      final heard = await pull(player, 4800);
      expect(heard.first.abs(), lessThan(.01));
      for (var i = 240; i < heard.length; i++) {
        expect(heard[i], sound[5040 + i], reason: 'sample $i');
      }
    });

    test('needs no Dart: another thread stops it by an address', () async {
      final player = open(_voice(_second))..play();
      await pull(player, 4800);
      await _callApart(PcmPlayer.pauser, player.address);
      expect(player.isPlaying, isFalse);
      await pull(player, _block);
      expect(await pull(player, _block), everyElement(0));
    });
  });

  group('a seek', () {
    test('goes on at the sample, the old sound falling under it', () async {
      final sound = _voice(_second * 2);
      final player = open(sound)..play();
      await pull(player, 4800);
      player.seek(_second);
      expect(player.position, _second);
      final heard = await pull(player, 4800);
      for (var i = 240; i < heard.length; i++) {
        expect(heard[i], sound[_second + i], reason: 'sample $i');
      }
      // No jump: the largest step is one the sound itself makes.
      expect(_steepest(heard), lessThan(_steepest(sound) * 1.1));
      expect(player.stats.underruns, 0);
      expect(player.position, _second + 4800);
    });

    test('is held to the file', () async {
      final player = open(_voice(_second))
        ..seek(-5)
        ..play();
      await pull(player, 960);
      expect(player.position, 960);
      final ended = player.events.first;
      player.seek(_second * 9);
      expect(player.position, _second);
      await pull(player, 960);
      expect(await ended, PcmPlayerEvent.ended);
    });

    test('while it stands changes only where it stands', () async {
      final sound = _voice(_second);
      final player = open(sound)..seek(9600);
      expect(await pull(player, 960), everyElement(0));
      expect(player.position, 9600);
      player.play();
      expect((await pull(player, 960))[500], sound[10100]);
    });

    test('right after the end does not hide it', () async {
      for (var i = 0; i < 20; i++) {
        final player = open(_voice(4800))..play();
        final ended = player.events.first;
        await _settle();
        // Its thread looks every 10 ms: the end is not told yet.
        for (var at = 0; at <= 4800; at += _block) {
          player.pull(_block);
        }
        player.seek(0);
        expect(
          await ended.timeout(const Duration(seconds: 1)),
          PcmPlayerEvent.ended,
        );
      }
    });

    test('after the end plays again', () async {
      final sound = _voice(4800);
      final player = open(sound)..play();
      await pull(player, 9600);
      await _settle();
      player
        ..seek(0)
        ..play();
      expect((await pull(player, 960))[500], sound[500]);
    });

    test('many in a row end at the last one', () async {
      final sound = _voice(_second * 2);
      final player = open(sound)..play();
      for (var i = 0; i < 200; i++) {
        player.seek(i * 100);
        if (i % 20 == 0) player.pull(_block);
      }
      expect(player.position, 19900);
      expect((await pull(player, 960))[500], sound[20400]);
    });
  });

  group('at another speed', () {
    for (final speed in [.5, 1.2, 1.5, 2.0, 2.5]) {
      test('$speed: the length changes, the pitch does not', () async {
        final player = open(_voice(_second * 3))
          ..setSpeed(speed)
          ..play();
        expect(player.speed, speed);
        final ended = player.events.first;
        final heard = await pull(player, (_second * 3 / speed + 4800).toInt());
        expect(await ended, PcmPlayerEvent.ended);
        expect(player.position, _second * 3);
        expect(player.stats.underruns, 0);
        final length = heard.lastIndexWhere((value) => value.abs() > .01);
        expect(length / _second, closeTo(3 / speed, 3 / speed * .01));
        expect(
          _pitch(heard.sublist(length ~/ 2, length ~/ 2 + 9600)),
          closeTo(150, 1.5),
        );
        expect(_steepest(heard), lessThan(_steepest(_voice(_second)) * 1.1));
      });
    }

    test('two channels stay apart', () async {
      final sound = Float32List(_second * 2);
      final left = _voice(_second);
      for (var i = 0; i < _second; i++) {
        sound[i * 2] = left[i];
      }
      final player = open(sound, channels: 2)
        ..setSpeed(1.5)
        ..play();
      await _settle();
      final block = player.pull(4800);
      var loudest = 0.0;
      for (var i = 0; i < 4800; i++) {
        loudest = math.max(loudest, block[i * 2].abs());
        expect(block[i * 2 + 1], 0);
      }
      expect(loudest, greaterThan(.2));
    });

    test(
      'a change is heard at once and the position never goes back',
      () async {
        final player = open(_voice(_second * 10))..play();
        await _settle();
        var last = 0;
        for (final speed in [1.0, 2.0, 1.2, 2.5, 1.0]) {
          player.setSpeed(speed);
          // The change itself takes a moment of the player's thread.
          for (var i = 0; i < 10; i++) {
            player.pull(_block);
            expect(player.position, greaterThanOrEqualTo(last));
            last = player.position;
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          final from = player.position;
          for (var i = 0; i < 10; i++) {
            player.pull(_block);
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
          expect(player.position - from, closeTo(4800 * speed, 2));
          last = player.position;
        }
        expect(player.stats.underruns, 0);
      },
    );

    test('stands with a seek, in either order', () async {
      final player = open(_voice(_second * 4))
        ..seek(_second)
        ..setSpeed(2)
        ..play();
      expect(player.position, _second);
      await pull(player, 4800);
      expect(player.position, _second + 9600);
      player
        ..setSpeed(1.5)
        ..seek(0);
      await pull(player, 4800);
      expect(player.position, 7200);
    });
  });

  group('the volume', () {
    /// A sound whose samples are the volume itself.
    PcmPlayer constant() =>
        open(Float32List(_second * 2)..fillRange(0, _second * 2, 1));

    test('goes evenly to another over a time', () async {
      final player = constant()..play();
      await pull(player, _block);
      player.setVolume(.2, over: const Duration(milliseconds: 100));
      final heard = await pull(player, 9600);
      expect(heard.first, closeTo(1, .01));
      expect(heard[2400], closeTo(.6, .01));
      expect(heard[4800], closeTo(.2, .001));
      expect(heard[9599], closeTo(.2, .001));
    });

    test('turns on its way to another one', () async {
      final player = constant()..play();
      await pull(player, _block);
      player.setVolume(0, over: const Duration(milliseconds: 100));
      await pull(player, 2400);
      player.setVolume(1, over: const Duration(milliseconds: 100));
      final heard = await pull(player, 9600);
      expect(heard.first, closeTo(.5, .01));
      expect(heard[2400], closeTo(.75, .01));
      expect(heard.last, 1);
    });

    test('changes without a click when no time is given', () async {
      final player = constant()..play();
      await pull(player, _block);
      player.setVolume(0);
      final heard = await pull(player, _block);
      expect(_steepest(heard), lessThan(.01));
      expect(heard.last, 0);
    });

    test('P-41 goes over the level of the file, and is cut off nowhere '
        'before the device', () async {
      final player = constant()..play();
      await pull(player, _block);
      player.setVolume(1.8);
      expect((await pull(player, _block)).last, closeTo(1.8, .001));
      player.setVolume(100);
      expect((await pull(player, _block)).last, 8);
    });

    test('goes on while it stands still', () async {
      final player = constant()
        ..setVolume(.5, over: const Duration(milliseconds: 100));
      await pull(player, 4800);
      player.play();
      expect((await pull(player, _block)).last, .5);
    });
  });

  group('P-51 the last that went out', () {
    test('as the file has it, whatever the volume', () async {
      final sound = Float32List.fromList([
        for (var i = 0; i < _second; i++) (i % 1000) / 1000,
      ]);
      final player = open(sound)..play();
      expect(player.recent(100), isEmpty);
      player.setVolume(0);
      await pull(player, 4800);
      final recent = player.recent(1200);
      expect(recent, hasLength(1200));
      for (var i = 0; i < 1200; i++) {
        expect(recent[i], closeTo(sound[3600 + i], .0001));
      }
    });

    test('both channels in one', () async {
      final sound = Float32List(_second * 2);
      for (var i = 0; i < _second; i++) {
        sound[i * 2] = .6;
        sound[i * 2 + 1] = .2;
      }
      final player = open(sound, channels: 2)..play();
      await pull(player, 960);
      final recent = player.recent(10);
      expect(recent, hasLength(10));
      expect(recent, everyElement(closeTo(.4, .0001)));
    });

    test('fewer after a seek, none once it is paused', () async {
      final player = open(Float32List(_second)..fillRange(0, _second, .5))
        ..play();
      await pull(player, 9600);
      player.seek(100);
      await _settle();
      player.pull(480);
      expect(player.recent(1200).length, inInclusiveRange(1, 480));
      player.pause();
      expect(player.recent(1200), isEmpty);
    });
  });

  group('a file still on its way', () {
    final sound = _voice(_second * 4);
    late NativeSoundFile file;
    late PcmPlayer player;
    late List<PcmPlayerEvent> events;

    setUp(() {
      file = PcmPlayer.drawn(sound, arrives: true);
      player = PcmPlayer.pulled(file);
      players.add(player);
      events = [];
      player.events.listen(events.add);
    });

    /// The samples from [start] up to [end] are there, and the player knows.
    void land(int start, int end) {
      PcmPlayer.land(file, start, end);
      player.landed();
    }

    test('sounds up to where it is, says that it waits, and goes on there '
        'once more came', () async {
      await _settle();
      expect(events, [PcmPlayerEvent.waits]);
      land(0, 24000);
      await _settle();
      expect(events, [PcmPlayerEvent.waits, PcmPlayerEvent.goesOn]);
      events.clear();
      player.play();
      final heard = await pull(player, _second);
      await _settle();
      for (var i = 240; i < 24000 - 240; i++) {
        expect(heard[i], sound[i], reason: 'sample $i');
      }
      expect(heard.sublist(24000), everyElement(0));
      expect(events, [PcmPlayerEvent.waits]);
      expect(player.position, 24000);
      expect(player.isPlaying, isTrue);

      land(24000, _second * 2);
      await _settle();
      expect(events, [PcmPlayerEvent.waits, PcmPlayerEvent.goesOn]);
      final next = await pull(player, 4800);
      for (var i = 240; i < next.length; i++) {
        expect(next[i], sound[24000 + i], reason: 'sample $i');
      }
      expect(player.stats.underruns, 0);
    });

    test('falls silent without a click where the rest is missing', () async {
      final even = PcmPlayer.drawn(
        Float32List(_second)..fillRange(0, _second, 1),
        arrives: true,
      );
      final player = PcmPlayer.pulled(even);
      players.add(player);
      PcmPlayer.land(even, 0, 10000);
      player
        ..landed()
        ..play();
      expect(_steepest(await pull(player, 14400)), lessThan(.01));
      PcmPlayer.land(even, 10000);
      player.landed();
      await _settle();
      final heard = await pull(player, 9600);
      expect(heard.first, lessThan(.01));
      expect(_steepest(heard), lessThan(.01));
      expect(heard.last, 1);
    });

    test('a seek to what is missing silences it and waits there', () async {
      land(0, 48000);
      player.play();
      await pull(player, 9600);
      events.clear();
      player.seek(96000);
      expect(player.position, 96000);
      final heard = await pull(player, 9600);
      expect(heard.sublist(480), everyElement(0));
      expect(_steepest(heard), lessThan(_steepest(sound) * 1.1));
      expect(player.position, 96000);
      expect(events, [PcmPlayerEvent.waits]);

      // What came is elsewhere.
      land(48000, 60000);
      await _settle();
      expect(events, [PcmPlayerEvent.waits]);
      land(96000, 120000);
      await _settle();
      final next = await pull(player, 4800);
      for (var i = 240; i < next.length; i++) {
        expect(next[i], sound[96000 + i], reason: 'sample $i');
      }
      expect(events, [PcmPlayerEvent.waits, PcmPlayerEvent.goesOn]);
    });

    test('while it waits it can be sought to what is there', () async {
      land(0, 48000);
      player
        ..seek(96000)
        ..play();
      await _settle();
      player.seek(4800);
      final heard = await pull(player, 4800);
      expect(heard[500], sound[5300]);
      expect(events.last, PcmPlayerEvent.goesOn);
    });

    test('a change of speed while it waits keeps its place', () async {
      land(0, 24000);
      player.play();
      await pull(player, 28800);
      player.setSpeed(2);
      await _settle();
      expect(player.position, 24000);
      player
        ..seek(96000)
        ..setSpeed(1.5);
      await _settle();
      expect(player.position, 96000);
      land(96000, 192000);
      await pull(player, 4800);
      expect(player.position, 96000 + 7200);
    });

    test('at another speed it waits and goes on as well', () async {
      land(0, 48000);
      player
        ..setSpeed(2)
        ..play();
      await pull(player, 28800);
      expect(player.position, closeTo(48000, 4800));
      expect(events.last, PcmPlayerEvent.waits);
      final at = player.position;
      land(48000, sound.length);
      await pull(player, 4800);
      expect(player.position, closeTo(at + 9600, 2));
      expect(events.last, PcmPlayerEvent.goesOn);
    });

    test('paused while it waits it stays silent when more comes', () async {
      land(0, 24000);
      player.play();
      await pull(player, 28800);
      player.pause();
      land(24000, 96000);
      expect(await pull(player, 4800), everyElement(0));
      expect(player.position, 24000);
      player.play();
      expect((await pull(player, 4800))[500], sound[24500]);
    });

    test('its end is one although it waited', () async {
      land(0, 48000);
      player
        ..seek(sound.length - 4800)
        ..play();
      await pull(player, 960);
      expect(events, isNot(contains(PcmPlayerEvent.ended)));
      land(sound.length - 4800, sound.length);
      await pull(player, 9600);
      await _settle();
      expect(events.last, PcmPlayerEvent.ended);
      expect(player.position, sound.length);
    });

    test('one that waits for ever is let go of', () async {
      player.play();
      await pull(player, 4800);
      expect(player.isPlaying, isTrue);
      await player.dispose();
      await _settle();
    });
  });

  test('a file read too slowly is counted, and rises again', () async {
    // 20 ms of sound take 30 ms to read.
    final player = open(
      _voice(_second * 2),
      readsIn: const Duration(milliseconds: 30),
    )..play();
    await _settle();
    // By the clock, as a device takes them, however late this gets to run.
    final clock = Stopwatch()..start();
    for (var i = 0; i < 60; i++) {
      player.pull(_block);
      final next = const Duration(milliseconds: 10) * (i + 1);
      if (next > clock.elapsed) {
        await Future<void>.delayed(next - clock.elapsed);
      }
    }
    expect(player.stats.underruns, greaterThan(2));
    expect(player.position, inInclusiveRange(4800, 60 * _block - 4800));
    expect(player.isPlaying, isTrue);
  });

  group('a tap', () {
    final read =
        Pointer<
              NativeFunction<
                Int32 Function(Pointer<Void>, Pointer<Float>, Int32)
              >
            >.fromAddress(PcmPlayer.reader)
            .asFunction<int Function(Pointer<Void>, Pointer<Float>, int)>();

    /// What a device gets of [tap]; null once that is over.
    Float32List? taken(int tap) => using((arena) {
      final out = arena<Float>(_block * 2);
      final frames = read(Pointer.fromAddress(tap), out, _block);
      return frames < 0
          ? null
          : Float32List.fromList(out.asTypedList(frames * 2));
    });

    test('gives the sound of its player', () async {
      final sound = _voice(_second);
      final player = open(sound);
      final tap = player.openTap();
      player.play();
      await _settle();
      taken(tap);
      expect(taken(tap)![200], sound[_block + 100]);
    });

    test('is over once its player is gone, also when another came', () async {
      final player = open(_voice(_second))..play();
      final tap = player.openTap();
      await _settle();
      expect(taken(tap), isNotNull);
      await player.dispose();
      expect(taken(tap), isNull);
      final next = open(_voice(_second));
      expect(taken(next.openTap()), isNotNull);
      expect(taken(tap), isNull);
    });
  });
}
