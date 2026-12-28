import 'dart:typed_data';

import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/motion/frame_loop_writer_vm.dart'
    if (dart.library.js_interop) 'package:mpx_editor/src/render/motion/frame_loop_writer_js.dart';

/// Writes the file of a [FrameLoop], one frame at a time, off the UI isolate.
///
/// The file is there under its name once [close] has completed, whole, and at
/// no time before.
abstract interface class FrameLoopWriter {
  /// Begins the file at [path], in a directory that is there.
  static Future<FrameLoopWriter> open(String path, FrameLoop loop) =>
      $openFrameLoopWriter(path, loop);

  /// The length of the file so far.
  int get bytes;

  /// Packs and writes the next frame, premultiplied RGBA; done when it is
  /// written. One at a time.
  Future<void> add(Uint8List pixels);

  /// Ends the file after its last frame and puts it under its name.
  Future<void> close();

  /// Leaves no file; also after a failure.
  Future<void> abort();
}
