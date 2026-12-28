import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:mpx_capture/src/voice/pcm_capture_hand.dart';
import 'package:mpx_capture/src/voice/web_capture_hand.dart';
import 'package:web/web.dart' as web;

/// The page's microphone in the hands of a browser test, which
/// does not export since no other platform compiles it: the browser's own, with its
/// answers about access replaced and its tracks at hand.
final class PageMicrophone {
  /// Takes the page's microphone until [restore].
  PageMicrophone() {
    final media = web.window.navigator.mediaDevices as JSObject;
    final permissions = web.window.navigator.permissions as JSObject;
    final getUserMedia = media['getUserMedia']! as JSFunction;
    media['getUserMedia'] = ((JSAny constraints) {
      asked++;
      final stream = _browserGives
          ? (getUserMedia.callAsFunction(media, constraints)!
                    as JSPromise<web.MediaStream>)
                .toDart
          : Future.value(_madeUp());
      return stream.then((stream) {
        tracks.addAll(stream.getTracks().toDart);
        return stream;
      }).toJS;
    }).toJS;
    final query = permissions['query']! as JSFunction;
    permissions['query'] = ((JSAny descriptor) {
      final answer = access ?? (_browserGives ? null : 'granted');
      if (answer == null) return query.callAsFunction(permissions, descriptor);
      final status = JSObject()..['state'] = answer.toJS;
      return Future.value(status).toJS;
    }).toJS;
    final enumerate = media['enumerateDevices']! as JSFunction;
    if (!_browserGives) {
      media['enumerateDevices'] = (() {
        final devices = [
          for (final id in ['default', 'other'])
            {'kind': 'audioinput', 'deviceId': id, 'label': 'Microphone $id'},
          {'kind': 'videoinput', 'deviceId': 'camera', 'label': 'Camera'},
        ].jsify();
        return Future.value(devices).toJS;
      }).toJS;
    }
    final contexts =
        (globalContext['AudioContext']! as JSObject)['prototype']! as JSObject;
    final createSource = contexts['createMediaStreamSource']! as JSFunction;
    contexts['createMediaStreamSource'] = ((JSObject context, JSAny stream) {
      if (refuseRates && refused == 0) {
        refused++;
        throw StateError('two rates');
      }
      return createSource.callAsFunction(context, stream);
    }).toJSCaptureThis;
    _restore = () {
      contexts['createMediaStreamSource'] = createSource;
      media['enumerateDevices'] = enumerate;
      media['getUserMedia'] = getUserMedia.callMethod('bind'.toJS, media);
      permissions['query'] = query.callMethod('bind'.toJS, permissions);
    };
  }

  static bool _browserGives = false;

  /// Whether the browser gives a made-up device, which its flags in
  /// `tool/chrome.sh` say by granting access. Without them the page makes a
  /// stream of its own, and the real microphone is never asked for.
  static Future<bool> probe() async {
    final status = await web.window.navigator.permissions
        .query({'name': 'microphone'}.jsify()! as JSObject)
        .toDart;
    return _browserGives = status.state == 'granted';
  }

  static final web.AudioContext _maker = web.AudioContext();

  static web.MediaStream _madeUp() {
    final out = _maker.createMediaStreamDestination();
    web.OscillatorNode(_maker)
      ..connect(out)
      ..start();
    return out.stream;
  }

  late final void Function() _restore;

  /// What the browser says of access; null for its own answer.
  String? access;

  /// Whether the browser refuses a context of another rate than the device's.
  bool refuseRates = false;

  /// How often it did.
  int refused = 0;

  /// How often the page asked for sound.
  int asked = 0;

  /// Every track given, oldest first.
  final List<web.MediaStreamTrack> tracks = [];

  /// Unplugs the open microphone.
  void unplug() => tracks.last.dispatchEvent(web.Event('ended'));

  /// Gives the page its own back.
  void restore() => _restore();

  /// The hand, with the worklet where a test server has it: it serves a
  /// package's lib, and no assets of a built app.
  static PcmCaptureHand hand() => WebCaptureHand.create(
    worklet: Uri(path: '/packages/mpx_capture/assets/mpx_capture_worklet.js'),
  )!;

  /// Whether the object URL [path] has a file.
  static bool exists(String path) {
    if (!path.startsWith('blob:')) return false;
    final request = web.XMLHttpRequest();
    try {
      request
        ..open('GET', path, false)
        ..send();
      return request.status == 200;
    } on Object {
      return false;
    }
  }
}
