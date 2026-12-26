import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/src/shared/playback_item.dart';
import 'package:mpx_player/src/shared/playback_store.dart';
import 'package:mpx_player/src/shared/shared_player_policy.dart';

/// What every [PlaybackStore] does.
abstract final class PlaybackStoreContract {
  /// Declares the tests over the stores [create] makes, which are empty.
  ///
  /// [reopen] answers with a new store over what the given one saved, as the
  /// next start of the app makes it.
  static void run(
    FutureOr<PlaybackStore> Function() create, {
    required FutureOr<PlaybackStore> Function(PlaybackStore store) reopen,
  }) {
    late PlaybackStore store;
    const a = PlaybackItemKey('here', 'a');
    const sameElsewhere = PlaybackItemKey('there', 'a');
    const voice = PlaybackSlotKind.voice;
    const music = PlaybackSlotKind.music;
    const place = Duration(minutes: 7, milliseconds: 250);

    setUp(() async => store = await create());

    test('has nothing at first', () {
      expect(store.speedOf(voice), isNull);
      expect(store.speedOf(music), isNull);
      expect(store.positionOf(a), isNull);
    });

    test('keeps a speed per slot, at once', () {
      store.keepSpeed(voice, const PlaybackKeptSpeed(1.7, other: 1.7));
      expect(store.speedOf(voice), const PlaybackKeptSpeed(1.7, other: 1.7));
      expect(store.speedOf(music), isNull);
      store
        ..keepSpeed(music, const PlaybackKeptSpeed(0.5))
        ..keepSpeed(voice, const PlaybackKeptSpeed(1, other: 1.7));
      expect(store.speedOf(voice), const PlaybackKeptSpeed(1, other: 1.7));
      expect(store.speedOf(music), const PlaybackKeptSpeed(0.5));
    });

    test('keeps a place per item of an owner, to the millisecond', () {
      store.keepPosition(a, place);
      expect(store.positionOf(a), place);
      expect(store.positionOf(sameElsewhere), isNull);
      store.keepPosition(a, place * 2);
      expect(store.positionOf(a), place * 2);
    });

    test('forgets a place, also one it does not have', () {
      store
        ..keepPosition(a, place)
        ..keepPosition(sameElsewhere, place)
        ..forgetPosition(a)
        ..forgetPosition(a);
      expect(store.positionOf(a), isNull);
      expect(store.positionOf(sameElsewhere), place);
    });

    test('has it all after a restart', () async {
      store
        ..keepSpeed(voice, const PlaybackKeptSpeed(1.2, other: 1.2))
        ..keepPosition(a, place)
        ..keepPosition(sameElsewhere, place)
        ..forgetPosition(sameElsewhere);
      await pumpEventQueue();
      final next = await reopen(store);
      expect(next.speedOf(voice), const PlaybackKeptSpeed(1.2, other: 1.2));
      expect(next.positionOf(a), place);
      expect(next.positionOf(sameElsewhere), isNull);
    });
  }
}
