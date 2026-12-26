import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/source/player_source.dart';
import 'package:mpx_player/src/web/web_player_backend.dart';

/// There is no page outside a browser.
WebPlayerBackend? $webPlayerBackend({
  required PlayerSourcesOf sourcesOf,
  IBytesResolver? bytes,
  OggOpusCodec? codec,
}) => null;

/// Whoever plays there plays it.
bool get $hasOpus => true;
