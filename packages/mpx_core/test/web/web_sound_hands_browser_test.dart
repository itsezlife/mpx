@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/src/sound/testing/sound_hands_contract.dart';

const _music = SoundDecision.hold(
  kinds: [SoundKind.music],
  stance: SoundStance.mix,
  pausesOtherTabs: true,
);

/// Another browsing context of this origin: a frame, which a channel reaches
/// just as it does a tab.
final class _OtherTab {
  factory _OtherTab.open(String channel) {
    final document = globalContext['document']! as JSObject;
    final frame = document.callMethod<JSObject>(
      'createElement'.toJS,
      'iframe'.toJS,
    );
    (document['body']! as JSObject).callMethod<JSAny?>(
      'appendChild'.toJS,
      frame,
    );
    final window = frame['contentWindow']! as JSObject;
    final heard = <String>[];
    final type = window['BroadcastChannel']! as JSFunction;
    final other = type.callAsConstructor<JSObject>(channel.toJS)
      ..['onmessage'] = (JSObject event) {
        heard.add((event['data']! as JSString).toDart);
      }.toJS;
    return _OtherTab._(frame, other, heard);
  }

  _OtherTab._(this._frame, this._channel, this.heard);

  final JSObject _frame;
  final JSObject _channel;

  /// What this page told it.
  final List<String> heard;

  void say(String message) =>
      _channel.callMethod<JSAny?>('postMessage'.toJS, message.toJS);

  void close() {
    _channel.callMethod<JSAny?>('close'.toJS);
    _frame.callMethod<JSAny?>('remove'.toJS);
  }
}

/// A message to another context takes a turn of the browser's own queue.
Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 100));

void main() {
  var channels = 0;
  late String channel;
  late _OtherTab other;

  setUp(() {
    channel = 'mpx-test-${channels++}';
    other = _OtherTab.open(channel);
    addTearDown(other.close);
  });

  WebSoundHands open({bool Function()? mayStart}) => WebSoundHands.inBrowser(
    channel: channel,
    mayStart: mayStart ?? () => true,
  )!;

  SoundHandsContract.run(() {
    var refusals = 0;
    return SoundHandsHarness(
      hands: open(mayStart: () => refusals-- <= 0),
      events: const {SoundSystemEvent.anotherTab},
      begin: (_) async {
        other.say('started');
        await _settle();
      },
      refuseNext: () => refusals = 1,
    );
  });

  test('a start here is heard in another tab, once, and not here', () async {
    final hands = open();
    final heard = <SoundSignal>[];
    hands.signals.listen(heard.add);
    await hands.apply(_music);
    await hands.apply(_music);
    await _settle();
    expect(other.heard, ['started']);
    expect(heard, isEmpty);
    await hands.dispose();
  });

  test('another message on the channel is nobody starting', () async {
    final hands = open();
    final heard = <SoundSignal>[];
    hands.signals.listen(heard.add);
    other.say('something else');
    await _settle();
    expect(heard, isEmpty);
    await hands.dispose();
  });

  test('a page nobody touched is refused, with no error', () async {
    final activation =
        (globalContext['navigator']! as JSObject)['userActivation']!
            as JSObject;
    final wasTouched = (activation['hasBeenActive']! as JSBoolean).toDart;
    final hands = WebSoundHands.inBrowser(channel: channel)!;
    expect(
      await hands.apply(_music),
      wasTouched ? SoundApplied.done : SoundApplied.failed,
    );
    await _settle();
    expect(other.heard, wasTouched ? ['started'] : isEmpty);
    await hands.dispose();
  });

  test('two arbiters pause each other (A-27, B-90)', () async {
    PolicySoundArbiter tab() {
      final arbiter = PolicySoundArbiter(
        policy: SoundPolicies.web,
        hands: open(),
      );
      addTearDown(arbiter.dispose);
      return arbiter;
    }

    final here = tab();
    final there = tab();
    final first = here.file(const SoundClaim(SoundKind.music));
    await _settle();
    final second = there.file(const SoundClaim(SoundKind.music));
    await _settle();
    expect(first.verdict, const SoundVerdict.pause());
    expect(second.verdict, const SoundVerdict.goOn());
  });

  test('the platform answers with the web hands', () async {
    final hands = PlatformSoundHands.forPlatform();
    expect(hands, isA<WebSoundHands>());
    await hands!.dispose();
  });
}
