// Compiled to JavaScript by web_compile_test.dart, never run: a web host
// imports the barrel, which must not reach `dart:ffi` or `dart:io` there.
import 'package:mpx_player/mpx_player.dart';

void main() {
  // ignore: avoid_print
  print(WebPlayerBackend.inBrowser(sourcesOf: (_) => const [])?.effects);
  // ignore: avoid_print
  print(WebNowPlayingSurface.inBrowser()?.controls);
}
