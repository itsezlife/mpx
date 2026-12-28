import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';

/// The native side as the hand sees it: what it is asked, and what it sends.
final class _NativeSide {
  _NativeSide() {
    _messenger
      ..setMockMethodCallHandler(_methods, _answer)
      ..setMockStreamHandler(
        _events,
        MockStreamHandler.inline(
          onListen: (arguments, events) => _sink = events,
          onCancel: (_) => _sink = null,
        ),
      );
  }

  static const _methods = MethodChannel('dev.mpx.capture/methods');
  static const _events = EventChannel('dev.mpx.capture/events');
  static final _messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  String access = 'granted';
  String answer = 'granted';
  int asked = 0;
  final List<Map<Object?, Object?>> opened = [];
  final List<int> closed = [];

  /// Replaces the answer to the next opening.
  Future<void> Function()? opens;

  /// What a closing microphone still gives before it answers.
  Float32List? tail;

  /// Holds the answer to a closing back.
  Future<void>? closes;

  MockStreamHandlerEventSink? _sink;
  int? _open;

  Future<Object?> _answer(MethodCall call) async {
    final arguments = call.arguments as Map<Object?, Object?>? ?? const {};
    switch (call.method) {
      case 'voiceAccess':
        if (arguments['request'] == true && access == 'notDetermined') {
          asked++;
          access = answer;
        }
        return access;
      case 'voiceDevices':
        return <Object?>[
          {'id': 'a', 'name': 'A', 'isDefault': true},
          {'id': 'b', 'name': 'B', 'isDefault': false},
        ];
      case 'voiceOpen':
        opened.add(arguments);
        if (access != 'granted') {
          throw PlatformException(code: 'permission', message: 'no access');
        }
        await opens?.call();
        _open = arguments['id']! as int;
      case 'voiceClose':
        final id = arguments['id']! as int;
        closed.add(id);
        await closes;
        if (tail case final tail? when id == _open) {
          give(tail);
          // An engine hands over one message at a time, in their order.
          await pumpEventQueue();
        }
        if (id == _open) _open = null;
      default:
        throw MissingPluginException(call.method);
    }
    return null;
  }

  void give(Float32List samples, {int? id}) =>
      _sink?.success({'job': id ?? _open, 'type': 'sound', 'samples': samples});

  void lose() {
    _sink?.success({'job': _open, 'type': 'lost'});
    _open = null;
  }

  void dispose() => _messenger
    ..setMockMethodCallHandler(_methods, null)
    ..setMockStreamHandler(_events, null);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  PcmCaptureHandContract.run(() {
    final native = _NativeSide();
    return PcmCaptureHandHarness(
      hand: const PlatformCaptureHand(),
      elapse: () async {
        for (var i = 0; i < 15; i++) {
          native.give(Float32List(960));
        }
        await pumpEventQueue();
      },
      loseDevice: native.lose,
      dispose: native.dispose,
    );
  });

  group('PlatformCaptureHand', () {
    late _NativeSide native;
    setUp(() => native = _NativeSide());
    tearDown(() => native.dispose());

    const hand = PlatformCaptureHand();

    test('only asking asks, and the answer is told', () async {
      native
        ..access = 'notDetermined'
        ..answer = 'denied';
      expect(await hand.access(), MicrophonePermission.undecided);
      await expectLater(hand.open(), throwsA(isA<CapturePermissionDenied>()));
      expect(native.asked, 0);
      expect(await hand.requestAccess(), MicrophonePermission.denied);
      expect(native.asked, 1);
      expect(await hand.access(), MicrophonePermission.denied);
    });

    test('the microphone to open is told by its kind', () async {
      Future<Map<Object?, Object?>> asked(
        SoundInput input, [
        PlatformCaptureHand hand = hand,
      ]) async {
        await (await hand.open(input: input)).close();
        return {...native.opened.last}..remove('id');
      }

      expect(await asked(const SoundInput.system()), {
        'device': null,
        'headset': false,
        'source': 'standard',
        'silent': false,
      });
      expect((await asked(const SoundInput.device('b')))['device'], 'b');
      expect((await asked(const SoundInput.headset()))['headset'], isTrue);
      final other = await asked(
        const SoundInput.system(),
        const PlatformCaptureHand(
          source: AndroidMicrophoneSource.recognition,
          isSilent: true,
        ),
      );
      expect(other['source'], 'recognition');
      expect(other['silent'], isTrue);
    });

    test('a silent one asks nobody', () async {
      native.access = 'denied';
      const silent = PlatformCaptureHand(isSilent: true);
      expect(await silent.access(), MicrophonePermission.granted);
      expect(await silent.requestAccess(), MicrophonePermission.granted);
      expect(native.asked, 0);
    });

    test('what the device still gives as it closes comes through', () async {
      final feed = await hand.open();
      native.tail = Float32List.fromList([.5]);
      final heard = feed.blocks.toList();
      await feed.close();
      expect(await heard, [
        [.5],
      ]);
    });

    test('the sound of another opening is not its own', () async {
      final feed = await hand.open();
      final id = native.opened.single['id']! as int;
      native.give(Float32List(2), id: id + 1);
      final heard = feed.blocks.toList();
      await feed.close();
      expect(await heard, isEmpty);
    });

    test('one that never opens is a failure, and is closed after it', () async {
      final late = Completer<void>();
      native.opens = () => late.future;
      await expectLater(
        const PlatformCaptureHand(
          answersWithin: Duration(milliseconds: 10),
        ).open(),
        throwsA(isA<CaptureFailed>()),
      );
      expect(native.closed, [native.opened.single['id']]);
      late.complete();
    });

    test('one that never closes holds nobody up', () async {
      final feed = await const PlatformCaptureHand(
        answersWithin: Duration(milliseconds: 10),
      ).open();
      native.closes = Completer<void>().future;
      final heard = feed.blocks.toList();
      await feed.close();
      expect(await heard, isEmpty);
    });

    test('a failure of the platform is a failure to open', () async {
      native.opens = () async => throw PlatformException(code: 'failed');
      await expectLater(hand.open(), throwsA(isA<CaptureFailed>()));
      native.dispose();
      await expectLater(hand.open(), throwsA(isA<CaptureFailed>()));
    });

    test('closed after it was lost, it is closed once', () async {
      final feed = await hand.open();
      native.lose();
      await expectLater(feed.blocks, emitsError(isA<CaptureFailed>()));
      await feed.close();
      await feed.close();
      expect(native.closed, hasLength(1));
    });

    test('there is one where the package has a microphone', () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      for (final platform in TargetPlatform.values) {
        debugDefaultTargetPlatformOverride = platform;
        expect(PlatformCaptureHand.create(), switch (platform) {
          TargetPlatform.android ||
          TargetPlatform.iOS ||
          TargetPlatform.macOS => isA<PlatformCaptureHand>(),
          _ => isNull,
        }, reason: platform.name);
      }
    });
  });
}
