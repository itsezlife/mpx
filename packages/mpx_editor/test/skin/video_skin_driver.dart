import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

import '../video/video_driver.dart';

/// Shows a video's quick controls over a grey page, on a screen of a given
/// width.
extension VideoSkinTester on WidgetTester {
  static const Key shot = ValueKey('shot');

  static const Set<EditTool> all = {
    EditTool.trim,
    EditTool.mute,
    EditTool.quality,
    EditTool.cover,
  };

  /// What the controls told the user, in order.
  Future<List<EditNotice>> openControls(
    VideoDriver driver, {
    double width = 390,
    double text = 1,
    double pixelRatio = 1,
    TextDirection direction = TextDirection.ltr,
    bool disableAnimations = false,
    Set<EditTool> tools = all,
    Future<RecipeAssetId?> Function(BuildContext context)? pickCover,
    EditorSkin skin = const EditorSkin(),
    Widget Function(Widget controls)? around,
  }) async {
    view
      ..physicalSize = Size(width, 300) * pixelRatio
      ..devicePixelRatio = pixelRatio;
    addTearDown(view.reset);
    addTearDown(driver.tools.dispose);
    final notices = <EditNotice>[];
    final controls = Builder(
      builder: (context) => skin.buildVideoControls(
        context,
        EditVideoControls(
          video: driver.tools,
          tools: tools,
          onNotice: notices.add,
          pickCover: pickCover,
        ),
      ),
    );
    await pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(text),
            disableAnimations: disableAnimations,
          ),
          child: Directionality(textDirection: direction, child: child!),
        ),
        home: EditorTextCheck.unrooted(
          Builder(
            builder: (context) => EditorTextRoot.wrap(
              context,
              RepaintBoundary(
                key: shot,
                child: ColoredBox(
                  color: const Color(0xFF607080),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: around?.call(controls) ?? controls,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settle();
    return notices;
  }

  /// Lets every movement end; a video that plays would never settle.
  Future<void> settle() async {
    for (var i = 0; i < 12; i++) {
      await pump(const Duration(milliseconds: 50));
    }
  }

  /// The top left corner of the controls.
  Offset get controlsAt => getTopLeft(find.byType(EditorVideoControls));
}
