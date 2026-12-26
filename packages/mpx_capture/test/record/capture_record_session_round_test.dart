import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

import '../support/file_work.dart';

/// A session of one platform whose next recording is a round video, over fakes
/// that write real files.
final class _Rig {
  _Rig(this.platform, {this.hasRound = true, RecordSessionPolicy? policy})
    : directory = Directory.systemTemp.createTempSync('mpx_round_session_') {
    session = CaptureRecordSession(
      voice: voice,
      round: hasRound
          ? RoundTakeRecorder(
              recorder: recorder,
              arbiter: arbiter,
              transcoder: _Cutter(transcoder),
            )
          : null,
      preview: RecordPreviewPlayer(engine: pictures, arbiter: arbiter),
      store: host.store,
      sender: host.sender,
      policy: policy ?? RecordSessionPolicy.of(platform),
      createPath: (_) => '${directory.path}/${_files++}.mp4',
      rules: host.rules,
      lifecycle: lifecycle,
    );
  }

  static const String owner = 'owner';
  static const int texture = 7;

  final SoundPlatform platform;
  final bool hasRound;
  final Directory directory;
  final RecordSessionHost host = RecordSessionHost();
  final FakeVoiceRecorder voice = FakeVoiceRecorder();
  final FakeRoundVideoRecorder recorder = FakeRoundVideoRecorder(
    tick: null,
    textureId: texture,
  );
  final FakeSoundArbiter arbiter = FakeSoundArbiter();
  final FakeTranscoder transcoder = FakeTranscoder();
  final FakeRecordPreviewEngine pictures = FakeRecordPreviewEngine();
  final ManualPlaybackLifecycleSource lifecycle = ManualPlaybackLifecycleSource(
    initial: AppLifecycleState.resumed,
  );
  late final CaptureRecordSession session;
  final List<RecordPhase> phases = [];
  final List<RecordCue> cues = [];
  int _files = 0;

  RecordPhase get phase => session.phase.value;
  RoundRecordPolicy get limits => RoundRecordPolicy.of(platform);
  bool get isPhone =>
      platform == SoundPlatform.android || platform == SoundPlatform.ios;

  static late FileWork _work;

  /// Before each test.
  static void watchFiles() => _work = FileWork.watch();

  static Future<void> settle() => _work.settle();

  /// Makes a round the next kind; what follows is watched.
  Future<void> begin() async {
    session.switchKind(owner, RecordKind.round);
    await settle();
    session.phase.addListener(() => phases.add(phase));
    session.cues.listen(cues.add);
  }

  void record(Duration time) => recorder.recordings.last.record(time);

  Future<void> reach(
    String state, {
    Duration time = const Duration(seconds: 3),
  }) async {
    session.start(owner);
    await settle();
    record(time);
    if (state == 'held') return;
    session.lock();
    if (state == 'locked') return;
    if (state == 'paused') session.pause();
    if (state == 'preview') session.stopToPreview();
    await settle();
  }

  LiveRecording? get recording => switch (phase) {
    RecordPhase$RecordingHeld(:final recording) ||
    RecordPhase$RecordingLocked(:final recording) ||
    RecordPhase$Paused(:final recording) => recording,
    RecordPhase() => null,
  };

  RecordRefusal? get refusal =>
      phases.whereType<RecordPhase$Refused>().lastOrNull?.reason;

  List<String> get files => [
    for (final file in directory.listSync()) file.path,
  ];

  Future<void> dispose() async {
    await session.dispose();
    lifecycle.dispose();
    directory.deleteSync(recursive: true);
  }
}

/// Knows every file as a round video of three seconds.
final class _Cutter implements Transcoder {
  _Cutter(this.fake);

  final FakeTranscoder fake;

  @override
  Future<SourceVideo> probe(String path) async =>
      fake.sources[path] = const SourceVideo(
        dimensions: MediaDimensions(400, 400),
        duration: Duration(seconds: 3),
        codec: SourceCodec.h264,
        videoBitrate: 1000000,
      );

  @override
  CaptureJob compress(TranscodeRequest request) => fake.compress(request);
}

void main() {
  setUp(_Rig.watchFiles);

  group('RoundRecordPolicy (V-12, R-45, R-46)', () {
    test('limits', () {
      expect(
        [
          for (final platform in SoundPlatform.values)
            switch (RecordSessionPolicy.of(platform).round) {
              RoundRecordPolicy(
                :final shortest,
                :final longest,
                :final atLongest,
              ) =>
                (
                  platform,
                  shortest.inMilliseconds,
                  longest.inMilliseconds,
                  atLongest,
                ),
            },
        ],
        unorderedEquals([
          (SoundPlatform.android, 800, 59500, RecordAtLongest.preview),
          (SoundPlatform.ios, 1000, 59500, RecordAtLongest.preview),
          (SoundPlatform.desktop, 200, 60000, RecordAtLongest.preview),
          (SoundPlatform.web, 500, 60000, RecordAtLongest.preview),
        ]),
      );
    });

    test('the camera', () {
      expect(
        [
          for (final platform in SoundPlatform.values)
            switch (RoundRecordPolicy.of(platform)) {
              RoundRecordPolicy(:final switchesCamera, :final lightsScreen) => (
                platform,
                switchesCamera,
                lightsScreen,
              ),
            },
        ],
        unorderedEquals([
          (SoundPlatform.android, true, true),
          (SoundPlatform.ios, true, true),
          (SoundPlatform.desktop, false, false),
          (SoundPlatform.web, false, false),
        ]),
      );
    });

    test('encode', () {
      expect(
        [
          for (final platform in SoundPlatform.values)
            switch (RoundRecordPolicy.of(platform).config) {
              RoundVideoConfig(
                :final side,
                :final videoBitrate,
                :final audioBitrate,
                :final frameRate,
              ) =>
                (platform, side, videoBitrate, audioBitrate, frameRate),
            },
        ],
        unorderedEquals([
          (SoundPlatform.android, 480, 1200000, 64000, 30),
          (SoundPlatform.ios, 400, 1000000, 64000, 30),
          (SoundPlatform.desktop, 400, 2000000, 64000, 30),
          (SoundPlatform.web, 400, 1200000, 64000, 30),
        ]),
      );
    });

    test('a growing output is off everywhere (R-71, R1)', () {
      for (final platform in SoundPlatform.values) {
        expect(RoundRecordPolicy.of(platform).offersGrowingOutput, isFalse);
      }
    });
  });

  for (final platform in SoundPlatform.values) {
    group('CaptureRecordSession, a round, ${platform.name}', () {
      RecordSessionContract.run((host) async {
        final directory = Directory.systemTemp.createTempSync('mpx_round_');
        final recorder = FakeRoundVideoRecorder(tick: null);
        late Completer<void> answered;
        var files = 0;
        final session = CaptureRecordSession(
          voice: FakeVoiceRecorder(),
          round: RoundTakeRecorder(
            recorder: recorder,
            arbiter: FakeSoundArbiter(),
            transcoder: _Cutter(FakeTranscoder()),
          ),
          store: host.store,
          sender: host.sender,
          policy: RecordSessionPolicy.of(platform),
          createPath: (_) => '${directory.path}/${files++}.mp4',
          rules: host.rules,
        )..switchKind('somebody', RecordKind.round);
        await _Rig.settle();
        return RecordSessionHarness(
          session: session,
          record: (time) => recorder.recordings.last.record(time),
          refuseNext: () => recorder.failNext = const CaptureFailed('refused'),
          askNext: () => recorder
            ..asks = true
            ..answersAfter = (answered = Completer<void>()).future,
          answer: ({required allowed}) {
            recorder.permitted = allowed;
            answered.complete();
          },
          knowsCamera: true,
          settle: _Rig.settle,
          shortest: RoundRecordPolicy.of(platform).shortest,
          dispose: () async => directory.deleteSync(recursive: true),
        );
      });
    });
  }

  for (final platform in SoundPlatform.values) {
    late _Rig rig;

    void row(String id, String what, Future<void> Function() body) {
      test('$id ${platform.name}: $what', () async {
        rig = _Rig(platform);
        addTearDown(rig.dispose);
        await rig.begin();
        await body();
      });
    }

    group('table', () {
      for (final state in ['held', 'locked', 'paused', 'preview']) {
        row('S-70 (R-18, R-20)', 'no switch from $state', () async {
          await rig.reach(state);
          final before = rig.phase;
          rig.session.switchKind(_Rig.owner, RecordKind.voice);
          await _Rig.settle();
          expect(rig.phase, before);
          expect(rig.host.store.kinds[_Rig.owner], RecordKind.round);
          expect(rig.cues, isNot(contains(RecordCue.kindSwitched)));
        });
      }

      row('S-72 (R-20)', 'the sound first, then the camera', () async {
        final camera = Completer<void>();
        rig.recorder.opens = camera.future;
        rig.session.start(_Rig.owner);
        await _Rig.settle();
        expect(rig.phase, isA<RecordPhase$Starting>());
        expect(
          rig.arbiter.last.claim,
          const SoundClaim(SoundKind.roundRecording),
        );
        expect(rig.arbiter.last.claim.needsMicrophone, isTrue);
        camera.complete();
        await _Rig.settle();
        expect(rig.phase, isA<RecordPhase$RecordingHeld>());
        expect(
          rig.recording!.picture,
          const RecordPicture(
            textureId: _Rig.texture,
            size: MediaDimensions(480, 640),
          ),
        );
        expect(rig.recorder.recordings.single.config, rig.limits.config);
        expect(rig.voice.recordings, isEmpty);
      });

      row('S-73 (R-26)', 'the arbiter refuses', () async {
        rig.arbiter.refuseNext = SoundRefusal.callInProgress;
        rig.session.start(_Rig.owner);
        await _Rig.settle();
        expect(
          rig.refusal,
          const RecordRefusal.sound(SoundRefusal.callInProgress),
        );
        expect(rig.phase, const RecordPhase.idle(kind: RecordKind.round));
        expect(rig.recorder.recordings, isEmpty);
      });

      for (final (name, intent) in [
        ('cancel', (RecordSession session) => session.cancel()),
        ('send', (RecordSession session) => session.send()),
      ]) {
        row('S-74 (R-21, R-30)', '$name while the camera opens', () async {
          final camera = Completer<void>();
          rig.recorder.opens = camera.future;
          rig.session.start(_Rig.owner);
          await _Rig.settle();
          intent(rig.session);
          expect(rig.phase, isA<RecordPhase$Idle>());
          expect(rig.arbiter.holding, hasLength(1), reason: 'still opening');
          // The next one waits for the camera of this one.
          rig.session
            ..switchKind(_Rig.owner, RecordKind.voice)
            ..start(_Rig.owner);
          await _Rig.settle();
          expect(rig.voice.recordings, isEmpty);
          camera.complete();
          await _Rig.settle();
          expect(rig.recorder.recordings.single.job.isDone, isTrue);
          expect(rig.recorder.camera.owner, isNull);
          expect(rig.arbiter.holding, isEmpty);
          expect(rig.files, isEmpty);
          expect(rig.voice.recordings, hasLength(1));
        });
      }

      for (final state in ['held', 'locked', 'paused', 'preview']) {
        row('S-75 (R-71, R1)', 'one finished take from $state', () async {
          await rig.reach(state);
          rig.session
            ..send()
            ..send();
          await _Rig.settle();
          final (owner, take) = rig.host.sender.sent.single;
          expect(owner, _Rig.owner);
          expect(take.kind, RecordKind.round);
          expect(take.duration, const Duration(seconds: 3));
          expect(take.waveform, isEmpty);
          expect(rig.files, [take.path]);
          expect(rig.host.sender.readOf(take.path), 0);
          expect(rig.arbiter.holding, isEmpty);
          expect(rig.recorder.camera.owner, isNull);
        });
      }

      for (final (id, isKept) in [('S-76', false), ('S-76', true)]) {
        row('$id (V-12, R-45)', 'the shortest, kept: $isKept', () async {
          await rig.reach(
            'held',
            time:
                rig.limits.shortest -
                (isKept ? Duration.zero : const Duration(milliseconds: 34)),
          );
          rig.session.send();
          await _Rig.settle();
          expect(rig.host.sender.sent, hasLength(isKept ? 1 : 0));
          expect(rig.cues.last, isKept ? RecordCue.sent : RecordCue.tooShort);
          expect(rig.files, hasLength(isKept ? 1 : 0));
        });
      }

      for (final state in ['held', 'locked']) {
        row('S-77 (V-12, R-45)', 'the longest, $state', () async {
          await rig.reach(state);
          rig.record(rig.limits.longest);
          await _Rig.settle();
          expect(rig.host.sender.sent, isEmpty);
          expect(rig.phase, isA<RecordPhase$Preview>());
        });

        test(
          'S-77 ${platform.name}: a host sends the longest, $state',
          () async {
            final policy = RecordSessionPolicy.of(platform);
            rig = _Rig(
              platform,
              policy: policy.copyWith(
                round: policy.round.copyWith(atLongest: RecordAtLongest.send),
              ),
            );
            addTearDown(rig.dispose);
            await rig.begin();
            await rig.reach(state);
            rig.record(rig.limits.longest);
            await _Rig.settle();
            expect(rig.host.sender.sent, hasLength(1));
            expect(rig.phase, isA<RecordPhase$Idle>());
          },
        );
      }

      row('S-90d (V-12, R-45)', 'the longest is read in idle', () async {
        expect(
          rig.session.longestOf(RecordKind.round),
          RoundRecordPolicy.of(platform).longest,
        );
        expect(
          rig.session.longestOf(RecordKind.voice),
          RecordSessionPolicy.of(platform).longest,
        );
      });

      row('S-86 to S-89', 'what the camera can do, and does', () async {
        await rig.reach('held');
        RecordCamera camera() => rig.recording!.camera!;
        if (!rig.isPhone) {
          expect(camera(), const RecordCamera());
          rig.session
            ..switchCamera()
            ..setFlash(on: true);
          await _Rig.settle();
          expect(camera(), const RecordCamera());
          expect(rig.recorder.recordings.single.switches, 0);
          return;
        }
        const front = RecordCamera(
          canSwitch: true,
          hasFlash: true,
          lightsScreen: true,
        );
        expect(camera(), front);
        rig.session.setFlash(on: true);
        expect(camera(), front.copyWith(isFlashOn: true));

        final moves = Completer<void>();
        rig.recorder.switching = moves.future;
        rig.session
          ..switchCamera()
          ..switchCamera();
        await _Rig.settle();
        expect(camera(), front.copyWith(isSwitching: true));
        expect(rig.recording!.picture!.isStill, isTrue);
        moves.complete();
        await _Rig.settle();
        // The recorder has no light for it.
        expect(camera(), const RecordCamera(canSwitch: true));
        expect(rig.recording!.picture!.isStill, isFalse);
        expect(rig.recorder.recordings.single.switches, 1);
        rig.session.setFlash(on: true);
        expect(camera().isFlashOn, isFalse);
      });

      if (platform == SoundPlatform.android) {
        row('S-86, S-89', 'a pause while the camera changes', () async {
          await rig.reach('locked');
          final moves = Completer<void>();
          rig.recorder.switching = moves.future;
          rig.session
            ..switchCamera()
            ..pause();
          await _Rig.settle();
          expect(rig.phase, isA<RecordPhase$Paused>());
          moves.complete();
          await _Rig.settle();
          expect(rig.phase, isA<RecordPhase$Paused>());
          expect(rig.recording!.camera, const RecordCamera(canSwitch: true));
        });

        row('S-86', 'a stop while the camera changes', () async {
          await rig.reach('locked');
          final moves = Completer<void>();
          rig.recorder.switching = moves.future;
          rig.session
            ..switchCamera()
            ..stopToPreview();
          await _Rig.settle();
          final before = rig.phase;
          expect(before, isA<RecordPhase$Preview>());
          moves.complete();
          await _Rig.settle();
          expect(rig.phase, before);
        });

        for (final state in ['paused', 'stopped']) {
          row('S-89', 'the light is out when $state', () async {
            await rig.reach('held');
            rig.session.setFlash(on: true);
            rig.phases.clear();
            state == 'paused'
                ? rig.session.pause()
                : rig.session.stopToPreview();
            await _Rig.settle();
            final still = rig.phases.whereType<RecordPhase$Paused>();
            expect(still, isNotEmpty);
            for (final phase in still) {
              expect(phase.recording.camera!.isFlashOn, isFalse);
            }
          });
        }

        row('S-86', 'the camera is described while it opens', () async {
          final open = Completer<void>();
          rig.recorder.opens = open.future;
          rig.session.start(_Rig.owner);
          await _Rig.settle();
          RecordCamera? told() => (rig.phase as RecordPhase$Starting).camera;
          const both = RecordCamera(
            canSwitch: true,
            hasFlash: true,
            lightsScreen: true,
          );
          expect(told(), both);
          rig.session.cancel();
          open.complete();
          await _Rig.settle();

          rig.recorder.cameras = const {CameraFacing.back};
          rig.recorder.opens = null;
          rig.phases.clear();
          await rig.reach('held');
          expect(
            rig.phases.whereType<RecordPhase$Starting>().last.camera,
            const RecordCamera(),
          );
          expect(rig.recording!.camera, const RecordCamera());
        });

        row(
          'S-86',
          'a camera nobody knows is absent until it is open',
          () async {
            rig.recorder.tellsFacts = false;
            await rig.reach('held');
            final starts = rig.phases.whereType<RecordPhase$Starting>();
            expect(starts.map((phase) => phase.camera), everyElement(isNull));
            expect(starts.map((phase) => phase.step), [
              RecordStartStep.checking,
              RecordStartStep.opening,
            ]);
            expect(rig.recording!.camera!.canSwitch, isTrue);
          },
        );

        row('S-86', 'the look at the cameras holds nothing back', () async {
          final looked = Completer<void>();
          final open = Completer<void>();
          rig.recorder
            ..cameras = const {CameraFacing.front}
            ..listing = looked.future
            ..opens = open.future;
          rig.session.start(_Rig.owner);
          await _Rig.settle();
          final waiting = rig.phase as RecordPhase$Starting;
          expect(waiting.step, RecordStartStep.opening);
          expect(waiting.camera, isNull);
          looked.complete();
          await _Rig.settle();
          const front = RecordCamera(hasFlash: true, lightsScreen: true);
          expect(rig.phase, waiting.copyWith(camera: front));
          open.complete();
          await _Rig.settle();
          expect(rig.recording!.camera, front);
        });

        row('S-86', 'cameras told of only while it records', () async {
          final looked = Completer<void>();
          rig.recorder
            ..cameras = const {CameraFacing.front}
            ..listing = looked.future;
          await rig.reach('held');
          expect(rig.recording!.camera!.canSwitch, isTrue);
          looked.complete();
          await _Rig.settle();
          expect(rig.recording!.camera!.canSwitch, isFalse);
        });

        row('S-90a', 'a device with one camera', () async {
          rig.recorder.cameras = const {CameraFacing.front};
          await rig.reach('held');
          rig.session.switchCamera();
          await _Rig.settle();
          expect(
            rig.recording!.camera,
            const RecordCamera(hasFlash: true, lightsScreen: true),
          );
        });

        row('S-90b', 'a change that fails', () async {
          await rig.reach('held');
          final before = rig.recording!.camera;
          rig.recorder.switching = Future<void>.delayed(
            Duration.zero,
            () => throw const CaptureFailed('camera'),
          );
          rig.session.switchCamera();
          await _Rig.settle();
          expect(rig.phase, isA<RecordPhase$RecordingHeld>());
          expect(rig.recording!.camera, before);
        });

        test('a host turns the buttons of the camera off', () async {
          const policy = RecordSessionPolicy.android;
          rig = _Rig(
            platform,
            policy: policy.copyWith(
              round: policy.round.copyWith(
                switchesCamera: false,
                lightsScreen: false,
              ),
            ),
          );
          addTearDown(rig.dispose);
          await rig.begin();
          await rig.reach('held');
          expect(rig.recording!.camera, const RecordCamera());
        });
      }

      test('S-77 ${platform.name}: the longest is to be sent, and the host '
          'says no', () async {
        final policy = RecordSessionPolicy.of(platform);
        rig = _Rig(
          platform,
          policy: policy.copyWith(
            round: policy.round.copyWith(atLongest: RecordAtLongest.send),
          ),
        );
        addTearDown(rig.dispose);
        await rig.begin();
        rig.host.sendAnswer = const RecordSendAnswer.no();
        await rig.reach('locked');
        rig.record(rig.limits.longest);
        await _Rig.settle();
        expect(rig.phase, isA<RecordPhase$Preview>());
      });

      row('S-78 (R-47)', 'a pause keeps the camera', () async {
        await rig.reach('held');
        rig.session.pause();
        await _Rig.settle();
        expect(rig.recording!.picture?.textureId, _Rig.texture);
        expect(rig.arbiter.holding, hasLength(1));
        rig.record(const Duration(seconds: 1));
        rig.session.resume();
        await _Rig.settle();
        rig.record(const Duration(seconds: 1));
        expect(rig.phase, isA<RecordPhase$RecordingLocked>());
        expect(rig.recording!.elapsed, const Duration(seconds: 4));
        expect(rig.recorder.recordings, hasLength(1));
      });

      row('S-78 (R-21)', 'a pause while it resumes holds', () async {
        await rig.reach('paused');
        rig.session
          ..resume()
          ..pause();
        await _Rig.settle();
        expect(rig.phase, isA<RecordPhase$Paused>());
        expect(rig.recorder.recordings.single.isPaused, isTrue);
      });

      for (final state in ['held', 'locked', 'paused']) {
        row('S-79 (V-07)', 'the sound is taken, $state', () async {
          await rig.reach(state);
          final handle = rig.arbiter.last..give(const SoundVerdict.stop());
          await _Rig.settle();
          expect(rig.phase, isA<RecordPhase$Preview>());
          expect(handle.answers, [SoundAnswer.done]);
          expect(rig.host.store.takes, hasLength(rig.isPhone ? 1 : 0));
        });

        row('S-80', 'the camera is taken, $state', () async {
          await rig.reach(state);
          rig.recorder.camera.take(Object(), () {});
          await _Rig.settle();
          expect(rig.refusal, const RecordRefusal.failed());
          expect(rig.phase, const RecordPhase.idle(kind: RecordKind.round));
          expect(rig.arbiter.holding, isEmpty);
          expect(rig.files, isEmpty);
        });
      }

      row('S-79 (V-07, V-12)', 'the sound is taken too early', () async {
        await rig.reach('held', time: const Duration(milliseconds: 100));
        rig.arbiter.last.give(const SoundVerdict.stop());
        await _Rig.settle();
        expect(rig.phase, isA<RecordPhase$Idle>());
        expect(rig.cues.last, RecordCue.tooShort);
      });

      row('S-81 (R-47, R-48)', 'nothing goes on from a preview', () async {
        await rig.reach('locked');
        rig.session
          ..stopToPreview()
          ..resume();
        await _Rig.settle();
        final preview = rig.phase as RecordPhase$Preview;
        expect(preview.canRecordOn, isFalse);
        rig.session.resume();
        await _Rig.settle();
        expect(rig.phase, preview);
        expect(rig.cues, isNot(contains(RecordCue.refused)));
      });

      row('S-82 (R19)', 'the pictures of a round', () async {
        await rig.reach('locked');
        rig.session.stopToPreview();
        await _Rig.settle();
        RecordPicture? shown() => (rig.phase as RecordPhase$Preview).picture;
        expect(shown(), isNull, reason: 'the camera is closed');
        final pictures = rig.pictures.last;
        const picture = RecordPicture(
          textureId: 9,
          size: MediaDimensions(400, 400),
        );
        pictures.show(picture);
        expect(shown(), picture);
        rig.session.trim(const RecordTrim(Duration.zero, Duration(seconds: 1)));
        expect(shown(), picture);
        expect(rig.pictures.opened, hasLength(1));
        rig.session.cancel();
        expect(pictures.isClosed, isTrue);
        expect(rig.phase, isA<RecordPhase$Idle>());
      });

      row('S-83 (R-55)', 'a trimmed take is sent cut', () async {
        await rig.reach('preview');
        rig.session
          ..setViewOnce(viewOnce: true)
          ..trim(const RecordTrim(Duration(seconds: 1), Duration(seconds: 2)))
          ..send();
        await _Rig.settle();
        final take = rig.host.sender.sent.single.$2;
        // S-140 (R-51): a desktop and the web cut no round.
        expect(take.duration, Duration(seconds: rig.isPhone ? 1 : 3));
        expect(take.trim, isNull);
        expect(take.viewOnce, isTrue);
        expect(rig.files, [take.path]);
      });

      row('S-84 (R-19)', 'the kind stays', () async {
        await rig.reach('locked');
        rig.session.cancel();
        await _Rig.settle();
        expect(rig.phase, const RecordPhase.idle(kind: RecordKind.round));
        await rig.session.restore('new');
        rig.host.store.kinds['new'] = RecordKind.voice;
        await rig.session.restore('new');
        expect(rig.phase, const RecordPhase.idle());
        await rig.session.restore(_Rig.owner);
        expect(rig.phase, const RecordPhase.idle(kind: RecordKind.round));
      });

      row('S-85 (V-18, R-24)', 'access asked and given', () async {
        rig.voice.permission = MicrophonePermission.undecided;
        rig.recorder.asks = true;
        rig.session.start(_Rig.owner);
        await _Rig.settle();
        expect(rig.recorder.asked, 1);
        expect(rig.voice.asked, 0);
        expect(
          rig.phase,
          platform == SoundPlatform.android
              ? isA<RecordPhase$Idle>()
              : isA<RecordPhase$RecordingHeld>(),
        );
        expect(rig.refusal, isNull);
      });

      row('S-85 (V-18, R-24)', 'no camera', () async {
        rig.recorder.permitted = false;
        rig.session.start(_Rig.owner);
        await _Rig.settle();
        expect(rig.refusal, const RecordRefusal.permission());
      });
    });
  }

  test('S-71 (R-20): without a recorder a round is refused', () async {
    final rig = _Rig(SoundPlatform.android, hasRound: false);
    addTearDown(rig.dispose);
    await rig.begin();
    rig.session.start(_Rig.owner);
    await _Rig.settle();
    expect(rig.refusal, const RecordRefusal.failed());
    expect(rig.phase, const RecordPhase.idle(kind: RecordKind.round));
    expect(rig.voice.recordings, isEmpty);
  });

  test('a host sets its own limits and encoding', () async {
    final rig = _Rig(
      SoundPlatform.android,
      policy: RecordSessionPolicy.android.copyWith(
        round: RoundRecordPolicy.android.copyWith(
          longest: const Duration(seconds: 5),
          atLongest: RecordAtLongest.preview,
          config: const RoundVideoConfig(side: 240, camera: CameraFacing.back),
        ),
      ),
    );
    addTearDown(rig.dispose);
    await rig.begin();
    await rig.reach('held', time: const Duration(seconds: 5));
    await _Rig.settle();
    expect(rig.phase, isA<RecordPhase$Preview>());
    expect(rig.recorder.recordings.single.config.side, 240);
    expect(rig.recorder.recordings.single.camera, CameraFacing.back);
  });

  test('a round that cannot be stopped is told and lets go', () async {
    final rig = _Rig(SoundPlatform.android);
    addTearDown(rig.dispose);
    await rig.begin();
    await rig.reach('locked');
    rig.recorder.failNext = const CaptureFailed('broken');
    rig.session.stopToPreview();
    await _Rig.settle();
    expect(rig.refusal, const RecordRefusal.failed());
    expect(rig.arbiter.holding, isEmpty);
    expect(rig.recorder.camera.owner, isNull);
    expect(rig.files, isEmpty);
  });

  test('a round that ends by itself is not lost', () async {
    // The recorder stops at its own longest, before the session's.
    final rig = _Rig(
      SoundPlatform.android,
      policy: RecordSessionPolicy.android.copyWith(
        round: RoundRecordPolicy.android.copyWith(
          config: const RoundVideoConfig(maxDuration: Duration(seconds: 2)),
        ),
      ),
    );
    addTearDown(rig.dispose);
    await rig.begin();
    await rig.reach('held');
    await _Rig.settle();
    final preview = rig.phase as RecordPhase$Preview;
    expect(preview.take.duration, const Duration(seconds: 2));
  });

  test('disposed, it frees the camera and the preview', () async {
    final rig = _Rig(SoundPlatform.desktop);
    addTearDown(rig.dispose);
    await rig.begin();
    await rig.reach('preview');
    await rig.session.dispose();
    expect(rig.pictures.last.isClosed, isTrue);
    expect(rig.files, isEmpty);
  });
}
