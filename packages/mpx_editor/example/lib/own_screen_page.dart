import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor_example/drawn_photo.dart';

/// A host with a screen of its own over the session and the canvas: no shell
/// and no skin, its own buttons and its own way between tools.
class OwnScreenPage extends StatefulWidget {
  const OwnScreenPage({super.key});

  @override
  State<OwnScreenPage> createState() => _OwnScreenPageState();
}

class _OwnScreenPageState extends State<OwnScreenPage> {
  static final EditFiles _files = EditFiles.memory();

  EditSession? _session;
  EditCanvasController? _canvas;
  ui.Image? _photo;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void dispose() {
    _canvas?.dispose();
    _session?.dispose();
    _photo?.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final photo = await DrawnPhoto.image();
    if (!mounted) return photo.dispose();
    _photo = photo;
    final session = _session = EditSession(
      item: EditItem.photo(EditSource.image(photo)),
      brief: const EditBrief(
        tools: {EditTool.frame, EditTool.turn, EditTool.brush},
      ),
      files: _files,
      encoder: const PlatformPixelEncoder(),
    );
    await session.loaded;
    if (!mounted) return;
    final preview = session.preview!;
    setState(() => _canvas = EditCanvasController(frame: preview.frame));
    session.addListener(() => _canvas!.tool = session.canvasTool);
    final result = await session.result;
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$result')));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final (session, canvas) = (_session, _canvas);
    if (session == null || canvas == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final state = session.value;
        final tool = state is EditSessionState$Editing ? state.tool : null;
        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            title: const Text('Own screen'),
            actions: [
              if (tool == null)
                TextButton(onPressed: session.done, child: const Text('Send'))
              else ...[
                TextButton(
                  onPressed: session.cancelTool,
                  child: const Text('Drop'),
                ),
                TextButton(
                  onPressed: session.acceptTool,
                  child: const Text('Keep'),
                ),
              ],
            ],
          ),
          body: EditCanvas(
            controller: canvas,
            preview: session.preview!,
            overlay: tool == EditTool.frame
                ? IgnorePointer(
                    child: CustomPaint(
                      painter: CropFramePainter(session.crop),
                      size: Size.infinite,
                    ),
                  )
                : null,
          ),
          bottomNavigationBar: BottomAppBar(
            child: Row(
              children: [
                TextButton(
                  onPressed: () => session.enter(EditTool.frame),
                  child: const Text('Crop'),
                ),
                TextButton(
                  onPressed: () => session.enter(EditTool.brush),
                  child: const Text('Draw'),
                ),
                TextButton(onPressed: session.undo, child: const Text('Undo')),
              ],
            ),
          ),
        );
      },
    );
  }
}
