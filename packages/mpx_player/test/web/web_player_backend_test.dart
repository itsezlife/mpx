import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_player/mpx_player.dart';

void main() {
  test('there is no page outside a browser', () {
    expect(WebPlayerBackend.inBrowser(sourcesOf: (_) => const []), isNull);
    expect(
      PlayerEngineTable.of(
        TargetPlatform.macOS,
        isWeb: true,
        hasOpus: WebPlayerBackend.hasOpus,
      ),
      PlayerEngineTable.$Web,
    );
  });
}
