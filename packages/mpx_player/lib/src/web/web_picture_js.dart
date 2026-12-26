import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui' as ui show Image;
import 'dart:ui_web' as ui_web;

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

/// The frame a video element shows, as an image. Frames are taken only while
/// someone listens.
final class WebPicture$JS extends ChangeNotifier
    implements ValueListenable<ui.Image?> {
  /// Creates the picture of [_video], found by [id].
  WebPicture$JS(this.id, this._video) {
    _all[id] = this;
  }

  static final Map<int, WebPicture$JS> _all = {};

  /// The picture with [id], while it is there.
  static WebPicture$JS? of(int id) => _all[id];

  /// The id of the texture that stands for it.
  final int id;

  final web.HTMLVideoElement _video;
  ui.Image? _image;
  int? _callback;
  double _seen = -1;
  // Which media the frames are of.
  int _media = 0;
  bool _isTaking = false;
  bool _isDue = false;

  @override
  ui.Image? get value => _image;

  @override
  void addListener(VoidCallback listener) {
    final isFirst = !hasListeners;
    super.addListener(listener);
    if (!isFirst) return;
    unawaited(_take());
    _wait();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (hasListeners) return;
    if (_callback case final callback?) _cancel(callback);
    _callback = null;
    clear();
  }

  /// Forgets the frame: the element is to show something else.
  void clear() {
    _media++;
    _show(null);
  }

  void _show(ui.Image? image) {
    final before = _image;
    if (image == null && before == null) return;
    _image = image;
    if (hasListeners) notifyListeners();
    before?.dispose();
  }

  bool get _hasFrameCallback =>
      (_video as JSObject).has('requestVideoFrameCallback');

  void _wait() => _callback = _hasFrameCallback
      ? _video.requestVideoFrameCallback(
          ((JSAny? _, JSAny? _) => _arrived()).toJS,
        )
      : web.window.requestAnimationFrame(
          ((JSAny? _) {
            if (_video.currentTime == _seen) return _wait();
            _seen = _video.currentTime;
            _arrived();
          }).toJS,
        );

  void _cancel(int callback) => _hasFrameCallback
      ? _video.cancelVideoFrameCallback(callback)
      : web.window.cancelAnimationFrame(callback);

  void _arrived() {
    _wait();
    unawaited(_take());
  }

  // Of the frames that come while one is taken, only the last is.
  Future<void> _take() async {
    if (_isTaking) {
      _isDue = true;
      return;
    }
    if (_video.readyState < web.HTMLMediaElement.HAVE_CURRENT_DATA) {
      return;
    }
    _isTaking = true;
    final media = _media;
    try {
      final image = await ui_web.createImageFromTextureSource(
        _video,
        width: _video.videoWidth,
        height: _video.videoHeight,
      );
      if (media == _media && hasListeners) {
        _show(image);
      } else {
        image.dispose();
      }
    } on Object {
      // The element let go of its media meanwhile; its next frame comes.
    } finally {
      _isTaking = false;
    }
    if (!_isDue) return;
    _isDue = false;
    if (hasListeners) unawaited(_take());
  }

  @override
  void dispose() {
    _all.remove(id);
    if (_callback case final callback?) _cancel(callback);
    _callback = null;
    _show(null);
    super.dispose();
  }
}
