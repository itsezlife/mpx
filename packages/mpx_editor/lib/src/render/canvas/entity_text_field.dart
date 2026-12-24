import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/entities/entity_inline_text.dart';
import 'package:mpx_editor/src/entities/entity_text_format.dart';
import 'package:mpx_editor/src/entities/entity_text_frame.dart';
import 'package:mpx_editor/src/entities/entity_text_painter.dart';
import 'package:mpx_editor/src/render/canvas/entity_text_handles.dart';
import 'package:mpx_editor/src/render/canvas/entity_text_picture.dart';
import 'package:mpx_editor/src/render/canvas/entity_typing.dart';
import 'package:mpx_editor/src/render/host_pictures.dart';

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
///   overlay: EntityTextField(
///     controller: entities,
///     pictures: preview.pictures,
///     hint: 'Text',
///   ),
/// )
/// ```
///
/// Its lines break where the render's do. Only the text takes pointers: a tap
/// beside it is the canvas's and ends the edit. Escape drops what was typed.
///
/// The keyboard is the field's while there is an edit. When it ends the
/// keyboard closes, and whatever had the focus before does not get it back.
/// A focus lost meanwhile (to a control of the editor, say) ends nothing; a
/// tap on the text takes it again. While [EntitiesController.wantsKeyboard] is
/// false the field goes on without one, for a panel that has its place; a tap
/// on the text wants it back.
///
/// A host's picture in the text is one character of it. It plays here as it
/// does in the preview, at the same moment.
class EntityTextField extends StatelessWidget {
  /// Shows the text [controller] edits.
  const EntityTextField({
    required this.controller,
    this.pictures,
    this.hint,
    this.framesHint = false,
    this.keyboardAppearance = Brightness.dark,
    this.onEscape,
    super.key,
  });

  /// The entities. The host's to make and to dispose.
  final EntitiesController controller;

  /// The pictures inside a text: those of the preview it lies over
  /// (`EditPreview.pictures`). Without them their places stay empty.
  final HostPictures? pictures;

  /// What an empty text shows; null for nothing.
  final String? hint;

  /// Whether [hint] looks as the text will, in its colour and with its frame.
  /// Else it is white, and the frame comes with the first letter.
  final bool framesHint;

  /// How the keyboard looks where it follows the app.
  final Brightness keyboardAppearance;

  /// Has the first say when Escape is pressed: true when something else was
  /// closed by it, and the edit goes on.
  final bool Function()? onEscape;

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
            pictures: pictures,
            hint: hint,
            framesHint: framesHint,
            keyboardAppearance: keyboardAppearance,
            onEscape: onEscape,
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
    required this.pictures,
    required this.hint,
    required this.framesHint,
    required this.keyboardAppearance,
    required this.onEscape,
    super.key,
  });

  final EntitiesController entities;
  final EditEntity$Text text;
  final EntityBox box;
  final HostPictures? pictures;
  final String? hint;
  final bool framesHint;
  final Brightness keyboardAppearance;
  final bool Function()? onEscape;

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field>
    implements TextSelectionGestureDetectorBuilderDelegate {
  /// The caret's width and the least side of what takes a tap, as seen.
  static const double _caret = 2;
  static const double _least = 40;

  /// An empty text has no frame yet, and letters made for one may not be seen
  /// on the picture.
  static const Color _emptyColor = Color(0xFFFFFFFF);
  static const double _hintOpacity = 0.38;

  /// What an editable keeps free beside its lines, on top of the caret.
  static const double _editableGap = 1;

  @override
  final GlobalKey<EditableTextState> editableTextKey = GlobalKey();

  @override
  bool get forcePressEnabled => false;

  @override
  bool get selectionEnabled => true;

  late final _Gestures _gestures = _Gestures(
    delegate: this,
    onTap: () => widget.entities.showKeyboard(),
  );
  final FocusNode _focus = FocusNode(debugLabel: 'EntityTextField');
  late final EntityTyping _typing = EntityTyping(
    widget.entities,
    EntityInlineText.of(widget.text),
  );
  late final Map<Type, Action<Intent>> _clipboard = {
    CopySelectionTextIntent: CallbackAction<CopySelectionTextIntent>(
      onInvoke: (intent) {
        _copy(intent.cause, cuts: intent.collapseSelection);
        return null;
      },
    ),
    PasteTextIntent: CallbackAction<PasteTextIntent>(
      onInvoke: (intent) {
        _paste(intent.cause);
        return null;
      },
    ),
  };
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
    _listen(widget.entities);
    // Kept until the field is in the tree.
    _focus
      ..addListener(_onFocus)
      ..requestFocus();
  }

  @override
  void didUpdateWidget(_Field oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entities != widget.entities) {
      _unlisten(oldWidget.entities);
      _listen(widget.entities);
      _typing.entities = widget.entities;
    }
    if (widget.entities.source != _painters.source ||
        widget.entities.policy.typefaces != _painters.typefaces) {
      _painters.dispose();
      _painters = _newPainters();
    }
  }

  void _listen(EntitiesController entities) {
    entities.addListener(_followEntity);
    entities.wantsKeyboard.addListener(_followKeyboard);
  }

  void _unlisten(EntitiesController entities) {
    entities.removeListener(_followEntity);
    entities.wantsKeyboard.removeListener(_followKeyboard);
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
    _unlisten(widget.entities);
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
    if (entity == null) return;
    final selection = _typing.selectionInRecipe;
    if (EntityInlineText.of(entity) == _typing.inline) {
      widget.entities.editSelection = selection;
      return;
    }
    final (text, pictures) = _typing.inline.inRecipe;
    widget.entities.editText(text, pictures: pictures, selection: selection);
  }

  // Someone else changed it: a panel that puts an emoji in, say.
  void _followEntity() {
    final entity = _entity;
    if (entity == null) return;
    final inline = EntityInlineText.of(entity);
    if (inline != _typing.inline) {
      _typing.take(inline, widget.entities.editSelection);
    }
  }

  // A field that gets the focus asks for the keyboard, right after this.
  void _onFocus() {
    if (!_focus.hasFocus || widget.entities.wantsKeyboard.value) return;
    scheduleMicrotask(_followKeyboard);
  }

  // The focus stays either way, and the caret with it.
  void _followKeyboard() {
    if (!mounted || _entity == null) return;
    if (widget.entities.wantsKeyboard.value) {
      editableTextKey.currentState?.requestKeyboard();
    } else {
      unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.hide'));
    }
  }

  void _copy(SelectionChangedCause cause, {bool cuts = false}) {
    if (editableTextKey.currentState case final field?) {
      _typing.copy(field, cause, cuts: cuts);
    }
  }

  void _paste(SelectionChangedCause cause) {
    if (editableTextKey.currentState case final field?) {
      unawaited(_typing.paste(field, cause));
    }
  }

  // --- Keys and selection -----------------------------------------------------

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    // While an input method composes, Escape is its own.
    if (event.logicalKey != LogicalKeyboardKey.escape ||
        _typing.value.isComposingRangeValid &&
            !_typing.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent && !(widget.onEscape?.call() ?? false)) {
      widget.entities.cancelEdit();
    }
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
                          child: IgnorePointer(child: _hint(hint, format)),
                        ),
                      SizedBox(
                        width: format.width + _editableGap + caret,
                        child: _asInRender(
                          context,
                          Actions(
                            actions: _clipboard,
                            child: _editable(format, caret),
                          ),
                        ),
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

  Widget _hint(String hint, EntityTextFormat format) {
    final style = format.style.copyWith(
      color: _colorOf(format).withValues(alpha: _hintOpacity),
    );
    final text = Text(
      hint,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.visible,
      textAlign: format.align,
      textDirection: format.direction,
      textScaler: TextScaler.noScaling,
      strutStyle: format.strut,
      textHeightBehavior: EntityTextFormat.heights,
      style: style,
    );
    final frame = widget.framesHint ? format.frame : null;
    if (frame == null) return text;
    return CustomPaint(
      painter: _HintFramePainter(hint, format: format, fill: frame),
      child: text,
    );
  }

  Color _colorOf(EntityTextFormat format) => switch (format.style.color) {
    final color? when widget.framesHint || widget.text.text.isNotEmpty => color,
    _ => _emptyColor,
  };

  Widget _editable(EntityTextFormat format, double caret) {
    final color = _colorOf(format);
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
  Widget _menu(BuildContext context, EditableTextState state) =>
      EntityTextHandles.asOnScreen(
        state,
        AdaptiveTextSelectionToolbar.buttonItems(
          anchors: EntityTextHandles.menuAnchors(state),
          buttonItems: [
            for (final item in state.contextMenuButtonItems)
              switch (item.type) {
                ContextMenuButtonType.copy => item.copyWith(
                  onPressed: () => _copy(SelectionChangedCause.toolbar),
                ),
                ContextMenuButtonType.cut => item.copyWith(
                  onPressed: () =>
                      _copy(SelectionChangedCause.toolbar, cuts: true),
                ),
                ContextMenuButtonType.paste => item.copyWith(
                  onPressed: () => _paste(SelectionChangedCause.toolbar),
                ),
                _ => item,
              },
          ],
        ),
      );

  InlineSpan _pictureSpan(EntityInlinePicture picture, double side) =>
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: EntityTextPicture(
          key: ValueKey(picture.content.value),
          content: picture.content,
          pictures: widget.pictures,
          side: side,
          scale: widget.box.scale,
        ),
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

/// The frame of a text that is not there yet, around the hint in its place.
class _HintFramePainter extends CustomPainter {
  const _HintFramePainter(
    this.hint, {
    required this.format,
    required this.fill,
  });

  final String hint;
  final EntityTextFormat format;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final letters = TextPainter(
      text: TextSpan(text: hint, style: format.style),
      textDirection: format.direction,
      textScaler: TextScaler.noScaling,
      strutStyle: format.strut,
      textHeightBehavior: EntityTextFormat.heights,
      maxLines: 1,
    )..layout();
    final width = letters.width;
    final room = size.width - width;
    final left = switch ((format.align, format.direction)) {
      (TextAlign.center, _) => room / 2,
      (TextAlign.right, _) ||
      (TextAlign.end, TextDirection.ltr) ||
      (TextAlign.start, TextDirection.rtl) => room,
      _ => 0.0,
    };
    final line = Rect.fromLTRB(
      left - format.inset,
      0,
      left + width + format.inset,
      letters.height,
    );
    letters.dispose();
    canvas.drawPath(
      EntityTextFrame.around([line], radius: format.inset),
      Paint()..color = fill,
    );
  }

  @override
  bool shouldRepaint(_HintFramePainter oldDelegate) =>
      oldDelegate.hint != hint ||
      oldDelegate.format != format ||
      oldDelegate.fill != fill;
}

/// Tells the entities of a tap on the text: whoever took the keyboard's place
/// has to give it back.
class _Gestures extends TextSelectionGestureDetectorBuilder {
  _Gestures({required super.delegate, required this.onTap});

  final VoidCallback onTap;

  @override
  bool get onUserTapAlwaysCalled => true;

  @override
  void onUserTap() => onTap();
}
