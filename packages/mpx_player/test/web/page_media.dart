import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:web/web.dart' as web;

/// Media for the browser tests, made by the page.
abstract final class PageMedia {
  /// The length of [tone].
  static const Duration length = Duration(seconds: 12);

  static const int _rate = 8000;

  /// A WAV file of a tone far too low to hear, [length] long.
  static Uint8List tone({Duration length = length}) {
    final samples = _rate * length.inMilliseconds ~/ 1000;
    final data = ByteData(44 + samples * 2);
    void word(int at, String text) {
      for (final (i, code) in text.codeUnits.indexed) {
        data.setUint8(at + i, code);
      }
    }

    word(0, 'RIFF');
    word(8, 'WAVE');
    word(12, 'fmt ');
    word(36, 'data');
    data
      ..setUint32(4, 36 + samples * 2, Endian.little)
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, 1, Endian.little)
      ..setUint32(24, _rate, Endian.little)
      ..setUint32(28, _rate * 2, Endian.little)
      ..setUint16(32, 2, Endian.little)
      ..setUint16(34, 16, Endian.little)
      ..setUint32(40, samples * 2, Endian.little);
    for (var i = 0; i < samples; i++) {
      data.setInt16(44 + i * 2, (i ~/ 10).isEven ? 8 : -8, Endian.little);
    }
    return data.buffer.asUint8List();
  }

  /// [bytes] at a URL of the page.
  static Uri urlOf(Uint8List bytes, {String type = 'audio/wav'}) => Uri.parse(
    web.URL.createObjectURL(
      web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: type)),
    ),
  );

  /// The bytes at [url].
  static Future<Uint8List> read(String url) async {
    final answer = await web.window.fetch(url.toJS).toDart;
    return (await answer.arrayBuffer().toDart).toDart.asUint8List();
  }

  /// The browser refuses the next play, as it does before the first touch.
  static void refuseNextPlay() {
    final type = globalContext['HTMLMediaElement']! as JSObject;
    final prototype = type['prototype']! as JSObject;
    final play = prototype['play'];
    prototype['play'] = (() {
      prototype['play'] = play;
      final error = (globalContext['DOMException']! as JSFunction)
          .callAsConstructor<JSObject>(
            'no touch yet'.toJS,
            'NotAllowedError'.toJS,
          );
      return (globalContext['Promise']! as JSObject).callMethod<JSAny?>(
        'reject'.toJS,
        error,
      );
    }).toJS;
  }

  /// The file at [path] of a server that does not let this page read it.
  static Uri elsewhere(String path) {
    final here = Uri.base;
    return here
        .replace(host: here.host == 'localhost' ? '127.0.0.1' : 'localhost')
        .resolve(path);
  }

  /// Reads the values of every gain made in the page from now on.
  static List<double> Function() gains() {
    final type = globalContext['AudioContext']! as JSObject;
    final prototype = type['prototype']! as JSObject;
    final create = prototype['createGain']! as JSFunction;
    final made = <web.GainNode>[];
    addTearDown(() => prototype['createGain'] = create);
    prototype['createGain'] = ((JSObject self) {
      final node = create.callAsFunction(self)! as web.GainNode;
      made.add(node);
      return node;
    }).toJSCaptureThis;
    return () => [for (final node in made) node.gain.value];
  }

  /// The elements of [tag] in the page.
  static List<web.HTMLMediaElement> elements(String tag) {
    final found = web.document.querySelectorAll(tag);
    return [
      for (var i = 0; i < found.length; i++)
        found.item(i)! as web.HTMLMediaElement,
    ];
  }

  /// A [mimeType] source at [url].
  static PlayerSource source(Uri url, String mimeType) => PlayerSource(
    RangedRequest(url: url, cacheKey: BytesCacheKey('$url')),
    mimeType: mimeType,
  );
}
