import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/mpx_player.dart';

/// What the browser makes of it is in `test/web/`.
void main() {
  test('there is none off the web', () {
    expect(WebNowPlayingSurface.inBrowser(), isNull);
  });
}
