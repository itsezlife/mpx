import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/render/motion/frame_loop_writer.dart';

/// The web hook behind [FrameLoopWriter.open]: a browser has no files.
Future<FrameLoopWriter> $openFrameLoopWriter(String path, FrameLoop loop) =>
    throw UnsupportedError('There are no files in a browser.');
