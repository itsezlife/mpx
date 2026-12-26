import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

void main() {
  PlaybackLibrarySourceContract.run(() {
    final top = [
      PlaybackFolder(
        id: 'songs',
        title: 'Songs',
        source: FakePlaybackQueueSource(const []),
      ),
      const PlaybackFolder(id: 'more', title: 'More'),
    ];
    final source = FakePlaybackLibrarySource({'': top});
    return PlaybackLibrarySourceSubject(
      source: source,
      change: () => source.tree = {'': top.reversed.toList()},
    );
  });
}
