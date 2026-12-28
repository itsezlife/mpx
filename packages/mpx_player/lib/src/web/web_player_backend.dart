import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/backend/player_backend.dart';
import 'package:mpx_player/src/source/player_source.dart';
import 'package:mpx_player/src/web/web_player_backend_vm.dart'
    if (dart.library.js_interop) 'package:mpx_player/src/web/web_player_backend_js.dart'
    as environment_specific;

/// The browser's own player: one `<audio>` element for everything that is
/// sound alone and one `<video>` element for what has a picture, made once and
/// kept for the life of the page.
///
/// A browser lets an element sound once its user has touched the page, and
/// some only the very element that was started by the touch. So every engine
/// plays on the one element of its sort, one after another: [PlayerEngine.play]
/// takes it, and the engine that had it stands where it was, ready to take it
/// back. An engine that only prepares waits while another plays.
///
/// A source without request headers goes to the element as its URL, which the
/// browser streams. An element can send no header, so a source with some is
/// fetched whole and played from memory. A picture, and a volume above 1, need
/// a server that lets the page read its files (CORS) when it is another one.
///
/// A play the browser refuses is told as `PlayerState.isRefused`.
///
/// It neither lowers the pitch at speed nor chooses a device.
abstract interface class WebPlayerBackend implements PlayerBackend {
  /// The backend of this page, or null off the web.
  ///
  /// [sourcesOf] says where a key's bytes are; the first source this browser
  /// may play counts. Whatever has to be here whole is fetched through [bytes],
  /// [BytesResolver.shared] when null. [codec] is what [decoded] reads
  /// Ogg/Opus with.
  static WebPlayerBackend? inBrowser({
    required PlayerSourcesOf sourcesOf,
    IBytesResolver? bytes,
    OggOpusCodec? codec,
  }) => environment_specific.$webPlayerBackend(
    sourcesOf: sourcesOf,
    bytes: bytes,
    codec: codec,
  );

  /// Whether this browser plays Ogg/Opus by itself, for
  /// `PlayerEngineTable.of`. True off the web.
  static bool get hasOpus => environment_specific.$hasOpus;

  /// The same player for Ogg/Opus files it cannot open: the codec decodes them
  /// first, whole. For `PlayerEngineKind.decodedElement`.
  PlayerBackend get decoded;

  /// Disposes every engine and takes the elements out of the page. Idempotent.
  void dispose();
}
