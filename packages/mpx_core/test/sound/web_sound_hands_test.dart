import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

const _rest = SoundDecision.rest(SoundResting.unchanged);

SoundDecision _hold(List<SoundKind> kinds, {bool tabs = true}) =>
    SoundDecision.hold(
      kinds: kinds,
      stance: SoundStance.mix,
      pausesOtherTabs: tabs,
    );

/// One tab of an app: its arbiter over the web's preset.
({PolicySoundArbiter arbiter, FakeSoundTabs tabs}) _tab([FakeSoundTabs? by]) {
  final tabs = by == null ? FakeSoundTabs() : FakeSoundTabs.beside(by);
  final arbiter = PolicySoundArbiter(
    policy: SoundPolicies.web,
    hands: WebSoundHands(tabs),
  );
  addTearDown(arbiter.dispose);
  return (arbiter: arbiter, tabs: tabs);
}

void main() {
  SoundHandsContract.run(() {
    final tabs = FakeSoundTabs();
    final other = FakeSoundTabs.beside(tabs);
    var refusals = 0;
    return SoundHandsHarness(
      hands: WebSoundHands(tabs, mayStart: () => refusals-- <= 0),
      events: const {SoundSystemEvent.anotherTab},
      begin: (_) => other.tellStart(),
      refuseNext: () => refusals = 1,
    );
  });

  group('tells the other tabs', () {
    late FakeSoundTabs tabs;
    late WebSoundHands hands;

    setUp(() {
      tabs = FakeSoundTabs();
      hands = WebSoundHands(tabs);
    });
    tearDown(() => hands.dispose());

    test('of a start, not of what goes on', () async {
      await hands.apply(_hold([SoundKind.music]));
      expect(tabs.starts, 1);
      await hands.apply(_hold([SoundKind.music, SoundKind.videoSound]));
      expect(tabs.starts, 2);
      await hands.apply(_hold([SoundKind.music]));
      expect(tabs.starts, 2);
    });

    test('of a recording', () async {
      await hands.apply(_hold([SoundKind.voiceRecording]));
      expect(tabs.starts, 1);
    });

    test('again after a rest and after another tab started', () async {
      await hands.apply(_hold([SoundKind.music]));
      await hands.apply(_rest);
      await hands.apply(_hold([SoundKind.music]));
      expect(tabs.starts, 2);
      FakeSoundTabs.beside(tabs).tellStart();
      await hands.apply(_hold([SoundKind.music]));
      expect(tabs.starts, 3);
    });

    test('of nothing when the policy leaves them alone', () async {
      await hands.apply(_hold([SoundKind.music], tabs: false));
      expect(tabs.starts, 0);
    });
  });

  group('a page that may not start', () {
    test('is a refused claim, and no other tab hears of it', () async {
      final tab = _tab();
      tab.tabs.allowsStart = false;
      final verdicts = <SoundVerdict>[];
      final refused = tab.arbiter.file(
        const SoundClaim(SoundKind.music),
        onVerdict: verdicts.add,
      );
      await pumpEventQueue();
      expect(verdicts, [
        const SoundVerdict.refused(SoundRefusal.activationFailed),
      ]);
      expect(refused.isOver, isTrue);
      expect(tab.tabs.starts, 0);

      tab.tabs.allowsStart = true;
      final given = tab.arbiter.file(const SoundClaim(SoundKind.music));
      await pumpEventQueue();
      expect(given.verdict, const SoundVerdict.goOn());
    });

    test('may record: the browser asks its user', () async {
      final tabs = FakeSoundTabs()..allowsStart = false;
      final hands = WebSoundHands(tabs);
      addTearDown(hands.dispose);
      expect(
        await hands.apply(_hold([SoundKind.voiceRecording])),
        SoundApplied.done,
      );
    });

    test('is the answer of a host that knows better', () async {
      final hands = WebSoundHands(
        FakeSoundTabs()..allowsStart = false,
        mayStart: () => true,
      );
      addTearDown(hands.dispose);
      expect(await hands.apply(_hold([SoundKind.music])), SoundApplied.done);
    });
  });

  group('two tabs with the web preset (A-27, B-90)', () {
    test('pause each other and nothing resumes', () async {
      final here = _tab();
      final there = _tab(here.tabs);
      final first = here.arbiter.file(const SoundClaim(SoundKind.music));
      await pumpEventQueue();
      expect(first.verdict, const SoundVerdict.goOn());

      final second = there.arbiter.file(
        const SoundClaim(SoundKind.voiceMessage),
      );
      await pumpEventQueue();
      expect(first.verdict, const SoundVerdict.pause());
      expect(second.verdict, const SoundVerdict.goOn());
      first
        ..answer(SoundAnswer.done)
        ..dispose();
      second.dispose();
      await pumpEventQueue();

      final third = there.arbiter.file(const SoundClaim(SoundKind.music));
      await pumpEventQueue();
      here.arbiter.file(const SoundClaim(SoundKind.music));
      await pumpEventQueue();
      expect(third.verdict, const SoundVerdict.pause());
    });

    test('a recording goes on, and leaves the other tab alone after', () async {
      final here = _tab();
      final there = _tab(here.tabs);
      final recording = here.arbiter.file(
        const SoundClaim(SoundKind.voiceRecording),
      );
      await pumpEventQueue();
      final music = there.arbiter.file(const SoundClaim(SoundKind.music));
      await pumpEventQueue();
      expect(recording.verdict, const SoundVerdict.goOn());
      here.arbiter.inputsChanged();
      await pumpEventQueue();
      expect(music.verdict, const SoundVerdict.goOn());
    });
  });

  test('there is none off the web', () {
    expect(WebSoundHands.inBrowser(), isNull);
  });
}
