import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/entities/entity_inline_text.dart';
import 'package:mpx_editor/src/entities/entity_text_format.dart';
import 'package:mpx_editor/src/entities/entity_text_painter.dart';
import 'package:mpx_editor/src/render/canvas/entity_text_handles.dart';
import 'package:mpx_editor/src/render/edit_render_failed.dart';
import 'package:mpx_editor/src/render/render_content.dart';

/// The field over a text that is edited in place: it appears when [controller]
/// starts to edit one, where the text stands, turned and as large as it is,
/// and goes when the edit ends.
///
/// Give it to `EditCanvas.overlay`, over the canvas [controller] is the tool
/// of, and draw [EntitiesState.partUnderEdit] in the preview meanwhile:
///
/// ```dart
/// EditCanvas(
///   controller: canvas,
///   preview: preview,
///   overlay: EntityTextField(controller: entities, hint: 'Text'),
/// )
/// ```
///
/// Its lines break where the render's do. Only the text takes pointers: a tap
/// beside it is the canvas's and ends the edit. Escape drops what was typed.
///
/// The keyboard is the field's while there is an edit. When it ends the
/// keyboard closes, and whatever had the focus before does not get it back.
/// A focus lost meanwhile (to a control of the editor, say) ends nothing; a
/// tap on the text takes it again.
class EntityTextField extends StatelessWidget {
  /// Shows the text [controller] edits.
  const EntityTextField({
    required this.controller,
    this.content = const RenderContent(),
    this.hint,
    this.keyboardAppearance = Brightness.dark,
    super.key,
  });

  /// The entities. The host's to make and to dispose.
  final EntitiesController controller;

  /// Where the pictures inside a text come from: the same as the preview's.
  final RenderContent content;

  /// What an empty text shows; null for nothing.
  final String? hint;

  /// How the keyboard looks where it follows the app.
  final Brightness keyboardAppearance;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, controller.scene]),
    builder: (context, _) =>
        switch ((controller.value.phase, controller.scene.value?.selection)) {
          (EntitiesPhase$Editing(:final text), final box?) => _Field(
            key: ValueKey(text.id),
            entities: controller,
            text: text,
            box: box,
            content: content,
            hint: hint,
            keyboardAppearance: keyboardAppearance,
          ),
          _ => const SizedBox.shrink(),
        },
  );
}

class _Field extends StatefulWidget {
  const _Field({
    required this.entities,
    required this.text,
    required this.box,
    required this.content,
    required this.hint,
    required this.keyboardAppearance,
    super.key,
  });

  final EntitiesController entities;
  final EditEntity$Text text;
  final EntityBox box;
  final RenderContent content;
  final String? hint;
  final Brightness keyboardAppearance;

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field>
    implements TextSelectionGestureDetectorBuilderDelegate {
  /// The caret's width and the least side of what takes a tap, as seen.
  static const double _caret = 2;
  static const double _least = 40;

  /// What an editable keeps free beside its lines, on top of the caret.
  static const double _editableGap = 1;

  @override
  final GlobalKey<EditableTextState> editableTextKey = GlobalKey();

  @override
  bool get forcePressEnabled => false;

  @override
  bool get selectionEnabled => true;

  late final TextSelectionGestureDetectorBuilder _gestures =
      TextSelectionGestureDetectorBuilder(delegate: this);
  final FocusNode _focus = FocusNode(debugLabel: 'EntityTextField');
  late final _Typing _typing = _Typing(EntityInlineText.of(widget.text));
  late EntityTextPainters _painters = _newPainters();
  bool _showsHandles = false;

  EntityTextPainters _newPainters() => EntityTextPainters(
    widget.entities.source,
    typefaces: widget.entities.policy.typefaces,
  );

  @override
  void initState() {
    super.initState();
    _typing.addListener(_tellEntity);
    widget.entities.addListener(_followEntity);
    // Kept until the field is in the tree.
    _focus.requestFocus();
  }

  @override
  void didUpdateWidget(_Field oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entities != widget.entities) {
      oldWidget.entities.removeListener(_followEntity);
      widget.entities.addListener(_followEntity);
    }
    if (widget.entities.source != _painters.source ||
        widget.entities.policy.typefaces != _painters.typefaces) {
      _painters.dispose();
      _painters = _newPainters();
    }
  }

  // Before the focus node leaves the tree: a node that goes with the focus
  // gives it to the one before, and that opens the keyboard again.
  @override
  void deactivate() {
    if (_focus.hasFocus) _focus.unfocus();
    super.deactivate();
  }

  // Moved to another place of the tree in the middle of the edit.
  @override
  void activate() {
    super.activate();
    _focus.requestFocus();
  }

  @override
  void dispose() {
    widget.entities.removeListener(_followEntity);
    _typing.dispose();
    _focus.dispose();
    _painters.dispose();
    super.dispose();
  }

  // --- The text, there and back -----------------------------------------------

  EditEntity$Text? get _entity => switch (widget.entities.value.phase) {
    EntitiesPhase$Editing(:final text) when text.id == widget.text.id => text,
    _ => null,
  };

  void _tellEntity() {
    final entity = _entity;
    if (entity == null || EntityInlineText.of(entity) == _typing.inline) return;
    final (text, pictures) = _typing.inline.inRecipe;
    widget.entities.editText(text, pictures: pictures);
  }

  // Someone else changed it: a picker that puts an emoji in, say.
  void _followEntity() {
    final entity = _entity;
    if (entity == null) return;
    final inline = EntityInlineText.of(entity);
    if (inline != _typing.inline) _typing.inline = inline;
  }

  // --- Keys and selection -----------------------------------------------------

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    // While an input method composes, Escape is its own.
    if (event.logicalKey != LogicalKeyboardKey.escape ||
        _typing.value.isComposingRangeValid &&
            !_typing.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) widget.entities.cancelEdit();
    return KeyEventResult.handled;
  }

  void _onSelectionChanged(
    TextSelection selection,
    SelectionChangedCause? cause,
  ) {
    final shows =
        _gestures.shouldShowSelectionToolbar &&
        cause != SelectionChangedCause.keyboard &&
        (cause == SelectionChangedCause.longPress || _typing.text.isNotEmpty);
    if (shows != _showsHandles) setState(() => _showsHandles = shows);
  }

  // Not a closure in the build: an editable makes its menu anew for another.
  void _onHandleTapped() => editableTextKey.currentState?.toggleToolbar();

  // --- The field --------------------------------------------------------------

  // A sixteenth, as the format's width: their sums are exact.
  static double _grid(double value) => (value * 16).ceilToDouble() / 16;

  @override
  Widget build(BuildContext context) {
    final box = widget.box;
    final painter = _painters.of(widget.text);
    final format = painter.format;
    _typing
      ..format = format
      ..pictureOf = _pictureSpan;
    final caret = _grid(_caret / box.scale);
    final least = _least / box.scale;
    // Around the lines, so that a tap on the frame is one on the text.
    final around = _grid(math.max(format.inset, least));
    final seen = painter.box.shift(Offset(around, around));
    final area = Rect.fromCenter(
      center: seen.center,
      width: math.max(seen.width, least),
      height: math.max(seen.height, least),
    );
    final side = switch (format.align) {
      TextAlign.center => Alignment.topCenter,
      TextAlign.start => AlignmentDirectional.topStart,
      _ => AlignmentDirectional.topEnd,
    }.resolve(format.direction);
    final toCanvas = Matrix4.identity()
      ..translateByDouble(box.center.dx, box.center.dy, 0, 1)
      ..rotateZ(box.degrees * math.pi / 180)
      ..scaleByDouble(box.isMirrored ? -box.scale : box.scale, box.scale, 1, 1)
      ..translateByDouble(-seen.center.dx, -seen.center.dy, 0, 1);

    return OverflowBox(
      alignment: Alignment.topLeft,
      minWidth: 0,
      maxWidth: double.infinity,
      minHeight: 0,
      maxHeight: double.infinity,
      child: Transform(
        transform: toCanvas,
        // Not to clip: what is beside the text is the canvas's to take.
        child: ClipRect(
          clipBehavior: Clip.none,
          clipper: _Area(area),
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onKey,
            child: _gestures.buildGestureDetector(
              behavior: HitTestBehavior.translucent,
              child: Padding(
                padding: EdgeInsets.all(around),
                child: CustomPaint(
                  painter: _FramePainter(painter),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      if (widget.hint case final hint?
                          when widget.text.text.isEmpty)
                        Positioned(
                          left: 0,
                          top: 0,
                          width: format.width,
                          child: IgnorePointer(
                            child: OverflowBox(
                              fit: OverflowBoxFit.deferToChild,
                              alignment: side,
                              maxWidth: double.infinity,
                              child: Text(
                                hint,
                                maxLines: 1,
                                softWrap: false,
                                textScaler: TextScaler.noScaling,
                                strutStyle: format.strut,
                                style: format.style.copyWith(
                                  color: format.style.color!.withValues(
                                    alpha: 0.38,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      SizedBox(
                        width: format.width + _editableGap + caret,
                        child: _asInRender(context, _editable(format, caret)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // The device's settings for reading an interface change a field's letters,
  // and the picture knows nothing of them.
  static Widget _asInRender(BuildContext context, Widget child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(boldText: false),
    child: MediaQuery.applyTextStyleOverrides(
      lineHeightScaleFactorOverride: null,
      letterSpacingOverride: null,
      wordSpacingOverride: null,
      paragraphSpacingOverride: null,
      child: child,
    ),
  );

  Widget _editable(EntityTextFormat format, double caret) {
    final color = format.style.color!;
    return EditableText(
      key: editableTextKey,
      controller: _typing,
      focusNode: _focus,
      style: format.style,
      strutStyle: StrutStyle.disabled,
      textHeightBehavior: EntityTextFormat.heights,
      textScaler: TextScaler.noScaling,
      textAlign: format.align,
      textDirection: format.direction,
      locale: format.locale,
      maxLines: null,
      cursorColor: color,
      cursorWidth: caret,
      cursorRadius: Radius.circular(caret / 2),
      backgroundCursorColor: color.withValues(alpha: 0.4),
      selectionColor: color.withValues(alpha: 0.4),
      paintCursorAboveText: true,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      textCapitalization: TextCapitalization.sentences,
      keyboardAppearance: widget.keyboardAppearance,
      enableIMEPersonalizedLearning: false,
      rendererIgnoresPointer: true,
      clipBehavior: Clip.none,
      scrollPhysics: const NeverScrollableScrollPhysics(),
      scrollPadding: EdgeInsets.zero,
      showSelectionHandles: _showsHandles,
      selectionControls: EntityTextHandles(
        of: _platformHandles(Theme.of(context).platform),
        scale: widget.box.scale,
        editable: editableTextKey,
      ),
      onSelectionChanged: _onSelectionChanged,
      onSelectionHandleTapped: _onHandleTapped,
      contextMenuBuilder: _menu,
      // The canvas ends the edit; a control of the editor beside it does not.
      onTapOutside: (_) {},
    );
  }

  static TextSelectionControls _platformHandles(TargetPlatform platform) =>
      switch (platform) {
        TargetPlatform.iOS => cupertinoTextSelectionHandleControls,
        TargetPlatform.macOS => cupertinoDesktopTextSelectionHandleControls,
        TargetPlatform.android ||
        TargetPlatform.fuchsia => materialTextSelectionHandleControls,
        TargetPlatform.linux ||
        TargetPlatform.windows => desktopTextSelectionHandleControls,
      };

  // The platform's own, which brings its text styles with it.
  static Widget _menu(BuildContext context, EditableTextState state) =>
      EntityTextHandles.asOnScreen(
        state,
        AdaptiveTextSelectionToolbar.buttonItems(
          anchors: EntityTextHandles.menuAnchors(state),
          buttonItems: state.contextMenuButtonItems,
        ),
      );

  InlineSpan _pictureSpan(EntityInlinePicture picture, double side) =>
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: _InlinePicture(
          key: ValueKey(picture.content.value),
          picture: picture.content,
          side: side,
          pixels:
              (side * widget.box.scale * MediaQuery.devicePixelRatioOf(context))
                  .ceil(),
          content: widget.content,
        ),
      );
}

/// The field's text, which knows its pictures and looks as the render draws
/// it.
final class _Typing extends TextEditingController {
  _Typing(this._inline)
    : super.fromValue(
        TextEditingValue(
          text: _inline.text,
          selection: TextSelection.collapsed(offset: _inline.text.length),
        ),
      );

  late EntityTextFormat format;
  late InlineSpan Function(EntityInlinePicture picture, double side) pictureOf;

  EntityInlineText _inline;
  EntityInlineText get inline => _inline;

  /// Takes a text that was not typed here; the caret goes where it changed.
  set inline(EntityInlineText inline) {
    final (from, to) = (_inline.text, inline.text);
    var after = 0;
    while (after < math.min(from.length, to.length) &&
        from[from.length - 1 - after] == to[to.length - 1 - after]) {
      after++;
    }
    _inline = inline;
    super.value = TextEditingValue(
      text: to,
      selection: TextSelection.collapsed(
        offset: from == to
            ? value.selection.end.clamp(0, to.length)
            : to.length - after,
      ),
    );
  }

  @override
  set value(TextEditingValue next) {
    if (next.text != _inline.text) {
      _inline = _inline.change(
        next.text,
        caret: next.selection.isValid ? next.selection.end : null,
      );
    }
    super.value = next;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    required bool withComposing,
    TextStyle? style,
  }) => format.span(
    typed: _inline,
    composing: withComposing ? value.composing : TextRange.empty,
    pictureOf: (picture) => pictureOf(picture, format.pictureSide),
  );
}

/// The place of the text in its box: what takes a tap.
class _Area extends CustomClipper<Rect> {
  const _Area(this.area);

  final Rect area;

  @override
  Rect getClip(Size size) => area;

  @override
  bool shouldReclip(_Area oldClipper) => oldClipper.area != area;
}

class _FramePainter extends CustomPainter {
  const _FramePainter(this.text);

  final EntityTextPainter text;

  @override
  void paint(Canvas canvas, Size size) => text.paintFrame(canvas);

  @override
  bool shouldRepaint(_FramePainter oldDelegate) => oldDelegate.text != text;
}

/// A host's picture among the letters; its place stays empty until it is
/// there, or when the host has none, which the render is to report.
class _InlinePicture extends StatefulWidget {
  const _InlinePicture({
    required this.picture,
    required this.side,
    required this.pixels,
    required this.content,
    super.key,
  });

  final HostContentKey picture;
  final double side;
  final int pixels;
  final RenderContent content;

  @override
  State<_InlinePicture> createState() => _InlinePictureState();
}

class _InlinePictureState extends State<_InlinePicture> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final ui.Image image;
    try {
      image = await widget.content.loadEntity(widget.picture, widget.pixels);
    } on EditRenderFailed {
      return;
    }
    if (!mounted) return image.dispose();
    setState(() => _image = image);
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: widget.side,
    child: _image == null
        ? null
        : RawImage(
            image: _image,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
          ),
  );
}
