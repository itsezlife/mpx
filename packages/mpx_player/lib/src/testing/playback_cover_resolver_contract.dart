import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/shared/playback_cover_resolver.dart';
import 'package:mpx_player/src/shared/playback_item.dart';

/// What [PlaybackCoverResolverContract] tests: a resolver, an item it finds
/// [cover] for, one that has none, and one whose search fails.
final class PlaybackCoverResolverSubject {
  /// Creates a subject.
  const PlaybackCoverResolverSubject({
    required this.resolver,
    required this.covered,
    required this.cover,
    required this.bare,
    this.failing,
  });

  /// The resolver.
  final PlaybackCoverResolver resolver;

  /// An item with a cover to find.
  final PlaybackItem covered;

  /// Its cover.
  final MediaKey cover;

  /// An item with none.
  final PlaybackItem bare;

  /// An item whose search fails, for a resolver that can fail.
  final PlaybackItem? failing;
}

/// What every [PlaybackCoverResolver] does.
abstract final class PlaybackCoverResolverContract {
  /// Declares the tests over the resolvers [create] makes.
  static void run(FutureOr<PlaybackCoverResolverSubject> Function() create) {
    late PlaybackCoverResolverSubject subject;
    setUp(() async => subject = await create());

    test('finds the cover, the same one each time', () async {
      final PlaybackCoverResolverSubject(:resolver, :covered) = subject;
      expect(await resolver.coverOf(covered), subject.cover);
      expect(await resolver.coverOf(covered), subject.cover);
    });

    test('answers null without one, and when the search fails', () async {
      expect(await subject.resolver.coverOf(subject.bare), isNull);
      if (subject.failing case final failing?) {
        expect(await subject.resolver.coverOf(failing), isNull);
      }
    });
  }
}
