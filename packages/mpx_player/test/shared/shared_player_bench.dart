import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

/// A shared player over fakes, driven by a test inside a fake clock.
final class SharedPlayerBench {
  SharedPlayerBench(
    this.async, {
    this.policy = const SharedPlayerPolicy(),
    SoundRoutePolicy routes = const SoundRoutePolicy(),
    SoundArbiter? arbiter,
    bool hasPictures = true,
    Duration duration = length,
    this.store,
  }) : backend = FakePlayerBackend(duration: duration) {
    player = PolicySharedPlayer(
      backends: PlayerBackends(
        table: hasPictures
            ? PlayerEngineTable.$Android
            : PlayerEngineTable.$Desktop,
        backends: {
          PlayerEngineKind.system: backend,
          PlayerEngineKind.pcm: backend,
        },
      ),
      arbiter: arbiter ?? sound,
      policy: policy,
      routes: routes,
      transfers: transfers,
      listened: listened,
      heard: heard,
      store: store,
      mayFetchAhead: (_) => mayFetchAhead,
      isInForeground: () => isInForeground,
    );
  }

  /// Runs [body] with a bench of its own and ends the player after it.
  static void run(
    void Function(SharedPlayerBench bench) body, {
    SharedPlayerPolicy policy = const SharedPlayerPolicy(),
    SoundRoutePolicy routes = const SoundRoutePolicy(),
    SoundArbiter Function()? arbiter,
    bool hasPictures = true,
    Duration duration = length,
    PlaybackStore? store,
  }) => fakeAsync((async) {
    final bench = SharedPlayerBench(
      async,
      policy: policy,
      routes: routes,
      arbiter: arbiter?.call(),
      hasPictures: hasPictures,
      duration: duration,
      store: store,
    );
    body(bench);
    bench.player.dispose();
    async.flushMicrotasks();
    expect(bench.backend.live, isEmpty, reason: 'every engine is released');
    expect(bench.transfers.leasesHeld, 0, reason: 'every file is given back');
  });

  final FakeAsync async;
  final SharedPlayerPolicy policy;
  final PlaybackStore? store;
  final FakePlayerBackend backend;
  final FakeSoundArbiter sound = FakeSoundArbiter(pausesOthers: false);
  final FakeTrackedTransfers transfers = FakeTrackedTransfers();
  final FakePlaybackListenedSink listened = FakePlaybackListenedSink();
  final FakePlaybackHeardSink heard = FakePlaybackHeardSink();
  bool isInForeground = true;
  bool mayFetchAhead = true;

  /// The moments told, oldest first.
  List<(String, PlaybackMoment)> get moments => [
    for (final (item, moment) in listened.told) (item.key.id, moment),
  ];
  late final PolicySharedPlayer player;

  static const Duration length = Duration(seconds: 60);

  static PlaybackItem voiceItem(
    String id, {
    String owner = 'chat',
    bool needsWhole = false,
    bool isListened = false,
  }) => _item(
    id,
    SoundKind.voiceMessage,
    'audio/ogg',
    owner,
    needsWhole,
    isListened: isListened,
  );

  static PlaybackItem roundItem(String id, {String owner = 'chat'}) =>
      _item(id, SoundKind.roundMessage, 'video/mp4', owner, false);

  static PlaybackItem musicItem(String id, {String owner = 'chat'}) =>
      _item(id, SoundKind.music, 'audio/mpeg', owner, false);

  static PlaybackItem _item(
    String id,
    SoundKind kind,
    String mimeType,
    String owner,
    bool needsWhole, {
    bool isListened = false,
  }) => PlaybackItem(
    key: PlaybackItemKey(owner, id),
    kind: kind,
    media: MediaKey.remote(id),
    mimeType: mimeType,
    needsWhole: needsWhole,
    isListened: isListened,
  );

  PlaybackSlotState get voice => player.voice.state.value;
  PlaybackSlotState get music => player.music.state.value;

  void settle() => async.flushMicrotasks();

  void elapse(int milliseconds) =>
      async.elapse(Duration(milliseconds: milliseconds));

  FakePlayerEngine engineOf(PlaybackItem item) =>
      backend.latestFor(item.media)!;

  /// Plays [item] and lets it come to sound.
  FakePlayerEngine start(PlaybackItem item, {PlaybackQueue? queue}) {
    player.play(item, queue: queue);
    settle();
    return engineOf(item);
  }

  /// Every refusal told, oldest first.
  late final List<(String, PlaybackProblem)> refusals = () {
    final told = <(String, PlaybackProblem)>[];
    final refusal = player.refusal;
    refusal.addListener(() {
      if (refusal.value case PlaybackRefusal(:final item, :final problem)) {
        told.add((item.key.id, problem));
      }
    });
    return told;
  }();
}

/// Matches a slot's state by its type and the name of its item.
Matcher holds<T extends PlaybackSlotState>(PlaybackItem item) =>
    isA<T>().having((state) => state.item, 'item', item);

/// Every value of [listenable] told, oldest first.
List<T> valuesOf<T>(ValueListenable<T> listenable) {
  final told = <T>[];
  listenable.addListener(() => told.add(listenable.value));
  return told;
}
