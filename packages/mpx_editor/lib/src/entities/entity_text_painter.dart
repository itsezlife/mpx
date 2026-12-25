import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entity_inline_text.dart';
import 'package:mpx_editor/src/entities/entity_text_format.dart';
import 'package:mpx_editor/src/entities/entity_text_frame.dart';
import 'package:mpx_editor/src/entities/entity_typeface.dart';

/// One text laid out and drawn: the only place that knows how a text entity
/// looks, for the engine, which needs its size, for the render, and for the
/// field, which takes the [format] and the frame.
final class EntityTextPainter {
  /// Lays [text] out for a picture of [source] size.
  EntityTextPainter(
    EditEntity$Text text, {
    required MediaDimensions source,
    EntityTypefaces typefaces = EntityTypefaces.system,
  }) : format = EntityTextFormat(text, source: source, typefaces: typefaces) {
    final side = Size.square(format.pictureSide);
    _letters =
        TextPainter(
            text: format.span(pictureOf: (_) => const _PictureSpan()),
            textAlign: format.align,
            textDirection: format.direction,
            locale: format.locale,
            textScaler: TextScaler.noScaling,
            strutStyle: format.strut,
            textHeightBehavior: EntityTextFormat.heights,
          )
          ..setPlaceholderDimensions([
            for (final _ in format.inline.pictures)
              PlaceholderDimensions(
                size: side,
                alignment: ui.PlaceholderAlignment.middle,
              ),
          ])
          ..layout(minWidth: format.width, maxWidth: format.width);
    final lines = _linesOf(_letters);
    final widest = lines.reduce((all, line) => all.expandToInclude(line));
    box = Rect.fromLTRB(
      widest.left - format.inset,
      0,
      widest.right + format.inset,
      math.max(widest.bottom, _letters.height),
    );
    _frame = format.frame == null
        ? null
        : EntityTextFrame.around([
            for (final line in lines)
              line.width > 0
                  ? Rect.fromLTRB(
                      line.left - format.inset,
                      line.top,
                      line.right + format.inset,
                      line.bottom,
                    )
                  : line,
          ], radius: format.inset);
  }

  /// What it was laid out with.
  final EntityTextFormat format;

  late final TextPainter _letters;
  late final Path? _frame;

  /// Where the text and its frame, or the room for one, lie in what was laid
  /// out: lines line up in a paragraph as wide as they may get, and the box is
  /// around the ones there are.
  late final Rect box;

  /// The laid out letters, to compare a field's with.
  @visibleForTesting
  TextPainter get letters => _letters;

  /// The space it takes.
  SourceSize get size => SourceSize(box.width, box.height);

  /// The host's pictures among the letters and where each is, from the middle
  /// of the [box].
  late final List<(HostContentKey content, Rect place)> pictures = [
    for (final (i, place)
        in (_letters.inlinePlaceholderBoxes ?? const <TextBox>[]).indexed)
      (format.inline.pictures[i].content, place.toRect().shift(-box.center)),
  ];

  /// Whether nothing is left to see of it without its [pictures].
  bool get hasOnlyPictures =>
      _frame == null &&
      format.inline.text
          .replaceAll(EntityInlineText.placeholder, '')
          .trim()
          .isEmpty;

  /// Draws it with its middle at the canvas's origin. [paintPicture] draws the
  /// host's picture for a place among the letters.
  void paint(
    Canvas canvas, {
    required void Function(HostContentKey content, Rect place) paintPicture,
  }) {
    canvas
      ..save()
      ..translate(-box.center.dx, -box.center.dy);
    paintFrame(canvas);
    _letters.paint(canvas, Offset.zero);
    canvas.restore();
    for (final (content, place) in pictures) {
      paintPicture(content, place);
    }
  }

  /// Draws only the frame, in the coordinates of the [box].
  void paintFrame(Canvas canvas) {
    if (_frame case final frame?) {
      canvas.drawPath(frame, Paint()..color = format.frame!);
    }
  }

  /// Lets it go.
  void dispose() => _letters.dispose();

  // Each from where it begins to where the next one does; not empty.
  static List<Rect> _linesOf(TextPainter letters) {
    final metrics = letters.computeLineMetrics();
    if (metrics.isEmpty) {
      final x = letters
          .getOffsetForCaret(const TextPosition(offset: 0), Rect.zero)
          .dx;
      return [Rect.fromLTRB(x, 0, x, letters.height)];
    }
    final tops = [for (final line in metrics) line.baseline - line.ascent];
    return [
      for (final (i, line) in metrics.indexed)
        Rect.fromLTRB(
          line.left,
          tops[i],
          line.left + line.width,
          i + 1 < metrics.length ? tops[i + 1] : line.baseline + line.descent,
        ),
    ];
  }
}

/// The place of a host's picture among the letters. The field has a widget
/// there, which an engine cannot.
final class _PictureSpan extends PlaceholderSpan {
  const _PictureSpan() : super(alignment: ui.PlaceholderAlignment.middle);

  @override
  void build(
    ui.ParagraphBuilder builder, {
    TextScaler textScaler = TextScaler.noScaling,
    List<PlaceholderDimensions>? dimensions,
  }) {
    final size = dimensions![builder.placeholderCount].size;
    builder.addPlaceholder(size.width, size.height, alignment);
  }

  // The base class wants a widget's span here.
  @override
  bool debugAssertIsValid() => true;

  @override
  bool visitChildren(InlineSpanVisitor visitor) => visitor(this);

  @override
  bool visitDirectChildren(InlineSpanVisitor visitor) => true;

  @override
  InlineSpan? getSpanForPositionVisitor(
    TextPosition position,
    Accumulator offset,
  ) {
    offset.increment(1);
    return null;
  }

  @override
  int? codeUnitAtVisitor(int index, Accumulator offset) {
    final local = index - offset.value;
    offset.increment(1);
    return local == 0 ? PlaceholderSpan.placeholderCodeUnit : null;
  }

  @override
  RenderComparison compareTo(InlineSpan other) => identical(this, other)
      ? RenderComparison.identical
      : RenderComparison.layout;
}

/// The layouts of the texts of one picture, one kept for each text.
final class EntityTextPainters {
  /// Creates the layouts for a picture of [source] size.
  EntityTextPainters(this.source, {this.typefaces = EntityTypefaces.system});

  /// The picture's size.
  final MediaDimensions source;

  /// What the texts' typefaces are.
  final EntityTypefaces typefaces;

  final Map<EntityId, (EditEntity$Text, EntityTextPainter)> _held = {};

  /// The layout of [text]: the one there is unless something but its place
  /// changed. Kept here: not the caller's to dispose.
  EntityTextPainter of(EditEntity$Text text) {
    if (_held[text.id] case (final laid, final painter)?) {
      if (laid.withPlacement(text.placement) == text) return painter;
      painter.dispose();
    }
    final painter = EntityTextPainter(
      text,
      source: source,
      typefaces: typefaces,
    );
    _held[text.id] = (text, painter);
    return painter;
  }

  /// Lets every layout go.
  void dispose() {
    for (final (_, painter) in _held.values) {
      painter.dispose();
    }
    _held.clear();
  }
}
