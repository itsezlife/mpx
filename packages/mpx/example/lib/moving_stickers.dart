import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_lottie/mpx_lottie.dart';

/// The host's side of content that moves in the editor: the Lottie files among
/// the app's assets, drawn by `mpx_lottie`. The editor is only given pictures;
/// that they come from a Lottie file stays here.
final class MovingStickers {
  Future<LottieEngine>? _engine;

  // The pictures the editor has. It may give one back after its own end, once
  // the last frame asked for has come: only then is the renderer closed.
  int _open = 0;
  bool _isDisposed = false;

  static const String _folder = 'assets/media/';

  /// Asks the user for one of them: `EditSlots.pickEntity`.
  Future<EntityPick?> pick(EditContentRequest request) async {
    final files = await this.files();
    if (!request.context.mounted) return null;
    return EditorSheet.show<EntityPick>(
      request.context,
      barrierLabel: 'Close',
      builder: (context) => Wrap(
        alignment: WrapAlignment.center,
        children: [
          for (final path in files)
            TextButton(
              onPressed: () {
                if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
                Navigator.of(context).pop(
                  EntityPick.host(
                    content: HostContentKey(path),
                    size: SourceSize(1, 1),
                    animated: true,
                  ),
                );
              },
              child: Text(path.substring(_folder.length)),
            ),
        ],
      ),
    );
  }

  /// The Lottie files there are, by their asset's path.
  Future<List<String>> files() async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    return [
      for (final path in manifest.listAssets())
        if (path.startsWith(_folder) &&
            (path.endsWith('.json') || path.endsWith('.tgs')))
          path,
    ];
  }

  /// The picture of [key], with the frames the editor asks for:
  /// `PickerEditor.entityPicture`. Null for a file that cannot be drawn.
  Future<HostPicture?> pictureOf(HostContentKey key, int maxSide) async {
    final data = await rootBundle.load(key.value);
    final engine = await (_engine ??= IsolateLottieEngine.spawn());
    final loaded = await engine.load(data.buffer.asUint8List());
    if (loaded is! LottieLoaded) return null;
    final LottieLoaded(:handle, :info) = loaded;
    _open++;
    final longest = math.max(info.width, info.height);
    return HostPicture.animated(
      duration: Duration(
        microseconds:
            info.frameCount * Duration.microsecondsPerSecond ~/ info.frameRate,
      ),
      frameRate: info.frameRate,
      frameAt: (time, maxSide) async {
        // A still asks for more than the renderer draws; less will do.
        final side = math.min(maxSide, LottiePixelJob.maxEdge);
        final width = math.max(1, info.width * side ~/ longest);
        final height = math.max(1, info.height * side ~/ longest);
        final frame =
            time.inMicroseconds *
            info.frameRate /
            Duration.microsecondsPerSecond;
        final [pixels] = await engine.renderPixels([
          LottiePixelJob(
            handle: handle,
            frame: frame.clamp(0, info.frameCount - 1),
            width: width,
            height: height,
          ),
        ]);
        if (pixels == null) throw StateError('${key.value} was not drawn');
        final image = Completer<ui.Image>();
        ui.decodeImageFromPixels(
          pixels,
          width,
          height,
          ui.PixelFormat.rgba8888,
          image.complete,
        );
        return image.future;
      },
      onDispose: () {
        _open--;
        unawaited(engine.dispose(handle));
        _closeIfLast();
      },
    );
  }

  /// Lets go of the renderer, after the editor.
  void dispose() {
    _isDisposed = true;
    _closeIfLast();
  }

  void _closeIfLast() {
    if (!_isDisposed || _open > 0) return;
    unawaited(_engine?.then((engine) => engine.close()));
    _engine = null;
  }
}
