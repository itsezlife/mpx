import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/testing.dart';

void main() {
  group('FakePlaybackStore', () {
    PlaybackStoreContract.run(
      FakePlaybackStore.new,
      reopen: (store) => FakePlaybackStore.after(store as FakePlaybackStore),
    );
  });
}
