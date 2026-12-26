import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

/// A session of one platform over fakes, with a voice of four seconds in its
/// preview.
final class _Rig {
  _Rig(this.platform, {this.hasPlayer = true});

  static const String owner = 'owner';

  final SoundPlatform platform;
  final bool hasPlayer;
  final FakeSoundArbiter arbiter = FakeSoundArbiter();
  final FakeRecordPreviewEngine engine = FakeRecordPreviewEngine();
  final List<RecordCue> cues = [];
  final RecordSessionHost host = RecordSessionHost();
  final FakeVoiceRecorder voice = FakeVoiceRecorder();
  final ManualPlaybackLifecycleSource lifecycle = ManualPlaybackLifecycleSource(
    initial: AppLifecycleState.resumed,
  );
  late final CaptureRecordSession session = CaptureRecordSession(
    voice: voice,
    store: host.store,
    sender: host.sender,
    policy: RecordSessionPolicy.of(platform),
    createPath: (_) => '/takes/${_files++}',
    rules: host.rules,
    lifecycle: lifecycle,
    preview: hasPlayer
        ? RecordPreviewPlayer(engine: engine, arbiter: arbiter)
        : null,
  );
  int _files = 0;

  RecordPhase$Preview get preview => session.phase.value as RecordPhase$Preview;
  RecordTrim? get trim => preview.take.trim;
  RecordPlayback get playback => preview.playback!;
  int get at => playback.position.inMilliseconds;

  void pass(int milliseconds) =>
      engine.pass(Duration(milliseconds: milliseconds));

  void seek(int milliseconds, {bool settled = true}) => session.seekPreview(
    Duration(milliseconds: milliseconds),
    settled: settled,
  );

  /// A preview that has played for [milliseconds].
  Future<void> play(int milliseconds) async {
    await reach();
    session.playPreview();
    await pumpEventQueue();
    pass(milliseconds);
  }

  Future<void> reach({int milliseconds = 4000}) async {
    session.start(owner);
    await pumpEventQueue();
    voice.last.record(Duration(milliseconds: milliseconds));
    session
      ..lock()
      ..stopToPreview();
    await pumpEventQueue();
  }

  Future<void> dispose() async {
    await session.dispose();
    lifecycle.dispose();
  }
}

RecordTrim _range(int from, int to) =>
    RecordTrim(Duration(milliseconds: from), Duration(milliseconds: to));

void main() {
  for (final platform in SoundPlatform.values) {
    late _Rig rig;

    /// The cell of [platform] in a row.
    T cell<T>(T android, T ios, T desktop, T web) => switch (platform) {
      SoundPlatform.android => android,
      SoundPlatform.ios => ios,
      SoundPlatform.desktop => desktop,
      SoundPlatform.web => web,
    };

    void row(String id, String what, Future<void> Function() body) {
      test('$id ${platform.name}: $what', () async {
        rig = _Rig(platform);
        addTearDown(rig.dispose);
        await body();
      });
    }

    group('trim', () {
      row('S-140 (V-15, R-51)', 'which take can be cut', () async {
        await rig.reach(milliseconds: 1999);
        expect(
          rig.preview.trimRules,
          cell(RecordTrimRules.android, null, RecordTrimRules.desktop, null),
        );
        rig.session.trim(_range(500, 1700));
        expect(
          rig.trim,
          cell(_range(500, 1700), null, _range(500, 1700), null),
        );
        rig.session.cancel();
        await rig.reach(milliseconds: 2000);
        expect(rig.preview.trimRules != null, cell(true, true, true, false));
      });

      row('S-141 (V-15, R-52)', 'one too short is widened', () async {
        await rig.reach();
        rig.session.trim(_range(1000, 1100));
        expect(
          rig.trim,
          cell(
            _range(1000, 2000),
            _range(1000, 2000),
            _range(1000, 1200),
            null,
          ),
        );
        // The left handle against the right one, which stays.
        rig.session
          ..trim(_range(1000, 3000))
          ..trim(_range(2950, 3000));
        expect(
          rig.trim,
          cell(
            _range(2000, 3000),
            _range(2000, 3000),
            _range(2800, 3000),
            null,
          ),
        );
      });

      row('S-142 (V-15, R-52)', 'all of it is no cut', () async {
        await rig.reach();
        rig.session.trim(_range(0, 4000));
        expect(rig.trim, isNull);
      });

      row('S-143 (V-15)', 'held inside the take', () async {
        await rig.reach();
        rig.session.trim(_range(2000, 9000));
        final held = _range(2000, 4000);
        expect(rig.trim, cell(held, held, held, null));
      });

      row('S-144 (R-53)', 'stored once the handle is let go', () async {
        await rig.reach();
        RecordTrim? stored() => rig.host.store.takes[_Rig.owner]?.trim;
        rig.session.trim(_range(1000, 3000), settled: false);
        await pumpEventQueue();
        expect(stored(), isNull);
        rig.session.trim(_range(1000, 2500));
        await pumpEventQueue();
        final range = _range(1000, 2500);
        expect(stored(), cell(range, range, null, null));
      });
    });

    group('playback', () {
      for (final played in [true, false]) {
        for (final handle in ['left', 'right']) {
          row(
            '${played ? 'S-145' : 'S-146'} (V-15, R-53)',
            'the $handle handle let go, it was '
                '${played ? 'playing' : 'paused'}',
            () async {
              await rig.play(2500);
              if (!played) rig.session.pausePreview();
              final range = handle == 'left'
                  ? _range(1000, 4000)
                  : _range(0, 3000);
              rig.session.trim(range, settled: false);
              if (platform == SoundPlatform.web) {
                return expect(rig.playback.isPlaying, played);
              }
              expect(rig.playback.isPlaying, isFalse);
              rig.session.trim(range);
              await pumpEventQueue();
              expect(rig.playback.isPlaying, cell(played, true, false, null));
              expect(rig.at, handle == 'left' ? 1000 : cell(0, 2000, 0, null));
            },
          );
        }
      }

      row('S-150 (V-16, R-49, A-10)', 'plays under its own claim', () async {
        await rig.reach();
        expect(rig.playback, const RecordPlayback());
        expect(rig.arbiter.handles, isEmpty);
        expect(rig.engine.opened, isEmpty, reason: 'no decoder for nothing');
        rig.session.playPreview();
        expect(rig.playback.isPlaying, isTrue);
        await pumpEventQueue();
        expect(
          rig.arbiter.last.claim,
          const SoundClaim(SoundKind.recordedPreview),
        );
        expect(rig.engine.last.isPlaying, isTrue);
        expect(rig.engine.last.take.path, rig.preview.take.path);
        rig.session.playPreview();
        expect(rig.arbiter.handles, hasLength(1));
        rig.pass(700);
        expect(rig.at, 700);
      });

      row('S-150 (A-10)', 'waits for its claim', () async {
        await rig.reach();
        final other = rig.arbiter.file(const SoundClaim(SoundKind.music));
        rig.session.playPreview();
        await pumpEventQueue();
        expect(rig.playback.isPlaying, isTrue);
        expect(rig.engine.opened.any((track) => track.isPlaying), isFalse);
        other.answer(SoundAnswer.done);
        expect(rig.engine.last.isPlaying, isTrue);
      });

      row('S-151 (R-50)', 'a pause while it waits', () async {
        await rig.reach();
        final other = rig.arbiter.file(const SoundClaim(SoundKind.music));
        rig.session
          ..playPreview()
          ..pausePreview();
        other.answer(SoundAnswer.done);
        await pumpEventQueue();
        expect(rig.playback.isPlaying, isFalse);
        expect(rig.engine.opened.any((track) => track.isPlaying), isFalse);
        expect(rig.arbiter.last.isOver, isTrue);
      });

      row('S-151 S-152 (R-50)', 'pause and play, one claim', () async {
        await rig.play(1000);
        rig.session.pausePreview();
        expect(rig.engine.last.isPlaying, isFalse);
        expect(rig.arbiter.last.answers, [SoundAnswer.silent]);
        expect(rig.arbiter.last.isOver, isFalse);
        rig.session.playPreview();
        expect(rig.arbiter.last.answers, [
          SoundAnswer.silent,
          SoundAnswer.done,
        ]);
        expect(rig.arbiter.handles, hasLength(1));
        rig.pass(500);
        expect(rig.at, 1500);
      });

      row('S-153 (R-50, R-54)', 'sought before it ever played', () async {
        await rig.reach();
        rig.seek(9000);
        expect(rig.at, 4000);
        rig.seek(2000);
        expect(rig.at, 2000);
        rig.session.playPreview();
        await pumpEventQueue();
        rig.pass(100);
        expect(rig.at, 2100);
      });

      row('S-154 (R-50)', 'a finger moves it while it plays', () async {
        await rig.play(1000);
        rig.seek(3000, settled: false);
        expect(rig.playback.isPlaying, isFalse);
        expect(rig.engine.last.isPlaying, isFalse);
        rig.seek(2000, settled: false);
        expect(rig.engine.last.state.value.position.inMilliseconds, 2000);
        rig.seek(2500);
        expect(rig.playback.isPlaying, isTrue);
        expect(rig.arbiter.handles, hasLength(1));
      });

      row('S-155 (R-50)', 'a finger moves it while it is paused', () async {
        await rig.play(1000);
        rig.session.pausePreview();
        rig
          ..seek(3000, settled: false)
          ..seek(2500);
        expect(rig.playback.isPlaying, isFalse);
        expect(rig.at, 2500);
      });

      row('S-154 (R-50)', 'a play ends the hold of a finger', () async {
        await rig.play(1000);
        rig
          ..seek(3000, settled: false)
          ..session.playPreview()
          ..session.pausePreview()
          ..seek(2000);
        expect(rig.playback.isPlaying, isFalse);
      });

      row('S-156 (R-54)', 'the end of the take', () async {
        await rig.play(4100);
        expect(rig.playback.isPlaying, isFalse);
        expect(rig.at, cell(4000, 0, 0, 0));
        expect(rig.arbiter.last.isOver, isTrue);
        rig.session.playPreview();
        await pumpEventQueue();
        rig.pass(300);
        expect(rig.at, 300);
      });

      row('S-156 (R-54)', 'the end of the kept part', () async {
        if (platform == SoundPlatform.web) return;
        await rig.reach();
        rig.session
          ..trim(_range(1000, 3000))
          ..pausePreview()
          ..seekPreview(Duration.zero)
          ..playPreview();
        await pumpEventQueue();
        rig.pass(1990);
        expect(rig.playback.isPlaying, isTrue);
        expect(rig.at, 2990);
        rig.pass(20);
        expect(rig.playback.isPlaying, isFalse);
        expect(rig.engine.last.isPlaying, isFalse);
        expect(rig.at, cell(3000, 1000, 1000, null));
      });

      row('S-157 (R-54)', 'a play just before the end', () async {
        await rig.play(1000);
        rig.session.pausePreview();
        rig
          ..seek(3940)
          ..session.playPreview();
        expect(rig.at, 0);
        rig.session.pausePreview();
        rig
          ..seek(3930)
          ..session.playPreview();
        expect(rig.at, 3930);
      });

      row('S-160 (V-16)', 'a refused claim', () async {
        await rig.reach();
        final phases = <RecordPhase>[];
        rig.session.phase.addListener(() => phases.add(rig.preview));
        rig.arbiter.refuseNext = SoundRefusal.callInProgress;
        rig.session.playPreview();
        await pumpEventQueue();
        const refusal = RecordRefusal.sound(SoundRefusal.callInProgress);
        expect(rig.playback, const RecordPlayback(refusal: refusal));
        expect(phases, isNotEmpty);
        expect(rig.engine.opened.any((track) => track.isPlaying), isFalse);
        rig.session.playPreview();
        expect(rig.playback, const RecordPlayback(isPlaying: true));
      });

      row('S-160 (V-16)', 'a claim refused after it waited', () async {
        await rig.reach();
        rig.arbiter.file(const SoundClaim(SoundKind.music));
        rig.session.playPreview();
        rig.arbiter.last.give(
          const SoundVerdict.refused(SoundRefusal.activationFailed),
        );
        expect(rig.playback.isPlaying, isFalse);
        expect(
          rig.playback.refusal,
          const RecordRefusal.sound(SoundRefusal.activationFailed),
        );
      });

      for (final verdict in const [SoundVerdict.pause(), SoundVerdict.stop()]) {
        row('S-161 (A-10)', '$verdict', () async {
          await rig.play(1000);
          rig.arbiter.last.give(verdict);
          expect(rig.playback.isPlaying, isFalse);
          expect(rig.at, 1000);
          expect(rig.engine.last.isPlaying, isFalse);
          expect(rig.arbiter.last.answers, [SoundAnswer.done]);
          rig.session.playPreview();
          expect(rig.arbiter.handles, hasLength(2));
          expect(rig.arbiter.handles.first.isOver, isTrue);
          expect(rig.playback.isPlaying, isTrue);
          rig.pass(100);
          expect(rig.at, 1100);
        });
      }

      row('S-161 (A-10)', 'taken while the user had paused it', () async {
        await rig.play(1000);
        rig.session.pausePreview();
        rig.arbiter.last
          ..answers.clear()
          ..give(const SoundVerdict.pause());
        expect(rig.arbiter.last.answers, [SoundAnswer.silent]);
      });

      row('S-162 (A-19, A-22)', 'ducked, and back', () async {
        await rig.play(1000);
        const fade = Duration(milliseconds: 150);
        rig.arbiter.last.give(const SoundVerdict.goOnAtLevel(.2, fade: fade));
        expect(rig.engine.last.volumes.last, (.2, fade));
        expect(rig.playback.isPlaying, isTrue);
        rig.arbiter.last.give(const SoundVerdict.goOn(fade: fade));
        expect(rig.engine.last.volumes.last, (1.0, fade));
      });

      row('S-163 (A-10)', 'it may play again', () async {
        await rig.play(1000);
        rig.arbiter.last
          ..give(const SoundVerdict.pause(after: SoundAfter.comesBackPlaying))
          ..give(const SoundVerdict.goOn());
        expect(rig.playback.isPlaying, isTrue);
        expect(rig.engine.last.isPlaying, isTrue);
        rig.arbiter.last
          ..give(const SoundVerdict.pause(after: SoundAfter.comesBackPaused))
          ..give(const SoundVerdict.goOn(playing: false));
        expect(rig.playback.isPlaying, isFalse);
        rig.session.playPreview();
        expect(rig.arbiter.handles, hasLength(1), reason: 'it has its place');
        expect(rig.engine.last.isPlaying, isTrue);
      });

      row('S-164', 'a file that cannot be played', () async {
        await rig.play(1000);
        rig.engine.last.fail();
        expect(rig.playback.isPlaying, isFalse);
        expect(rig.playback.refusal, const RecordRefusal.failed());
        await pumpEventQueue();
        expect(rig.arbiter.last.isOver, isTrue);
        rig.session.playPreview();
        await pumpEventQueue();
        expect(rig.engine.opened, hasLength(2));
        rig.pass(100);
        expect(rig.at, 1100);
      });

      final ends = <String, void Function(RecordSession session)>{
        'sent': (session) => session.send(),
        'thrown away': (session) => session.cancel(),
        'recorded on': (session) => session.resume(),
        'left': (session) => session.leave(_Rig.owner, mayAsk: false),
        'disposed': (session) => unawaited(session.dispose()),
      };
      for (final MapEntry(key: how, value: end) in ends.entries) {
        row('S-165 (V-16, R-49)', '$how while it plays', () async {
          await rig.play(1000);
          final (track, claim) = (rig.engine.last, rig.arbiter.last);
          final closed = Completer<void>();
          track.closesAfter = closed.future;
          end(rig.session);
          expect(track.isPlaying, isFalse);
          expect(track.isClosed, isTrue);
          await pumpEventQueue();
          expect(claim.isOver, isFalse, reason: 'the player is not closed yet');
          closed.complete();
          await pumpEventQueue();
          expect(claim.isOver, isTrue);
        });
      }

      row('S-167 (R-39)', 'out of sight', () async {
        await rig.play(1000);
        rig.lifecycle.emit(AppLifecycleState.hidden);
        expect(rig.playback.isPlaying, cell(false, false, true, true));
        expect(rig.at, 1000);
      });

      row('S-168 (A-25)', 'the platform set its sound up again', () async {
        await rig.play(1000);
        rig.arbiter.reset();
        await pumpEventQueue();
        expect(rig.engine.opened, hasLength(2));
        expect(rig.engine.opened.first.isClosed, isTrue);
        expect(rig.engine.last.isPlaying, isTrue);
        rig.pass(100);
        expect(rig.at, 1100);
      });

      row('S-169 (R-49, B-80)', 'nothing plays it', () async {
        rig = _Rig(platform, hasPlayer: false);
        addTearDown(rig.dispose);
        await rig.reach();
        expect(rig.preview.playback, isNull);
        rig
          ..seek(1000)
          ..session.playPreview()
          ..session.pausePreview();
        expect(rig.preview.playback, isNull);
      });

      row('S-42 (R-26)', 'a resume refused leaves it where it was', () async {
        await rig.play(1000);
        rig.voice.failNext = const CaptureRefused(SoundRefusal.callInProgress);
        rig.session.resume();
        await pumpEventQueue();
        expect(rig.playback.position, const Duration(seconds: 1));
        expect(rig.playback.isPlaying, isFalse);
      });
    });
  }

  test('a host changes what a handle let go does (V-15)', () {
    final policy = RecordSessionPolicy.android.copyWith(
      preview: const RecordPreviewPolicy(
        release: RecordTrimRelease.stops,
        rewindsAtEnd: false,
      ),
      trim: () => null,
    );
    expect(policy.preview.release, RecordTrimRelease.stops);
    expect(policy.trim, isNull);
  });
}
