import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/src/entities/entity_inline_text.dart';
import 'package:mpx_editor/src/entities/entity_text_format.dart';
import 'package:mpx_editor/src/entities/entity_text_frame.dart';
import 'package:mpx_editor/src/entities/entity_text_painter.dart';

// The test font's letters are squares of the font size: 90 here.
const _source = MediaDimensions(900, 600);

EditEntity$Text _text(
  String says, {
  List<InlinePicture> pictures = const [],
  EntityTextStyle style = EntityTextStyle.filled,
  int color = 0xFFFFFFFF,
  String typeface = 'default',
  EntityTextAlign align = EntityTextAlign.center,
  double maxWidth = 880,
}) => EditEntity$Text(
  id: const EntityId('text'),
  placement: EntityPlacement(center: SourcePoint(450, 300)),
  text: says,
  pictures: pictures,
  style: style,
  color: EditColor(color),
  typeface: TypefaceKey(typeface),
  align: align,
  size: 0.1,
  maxWidth: maxWidth,
);

EntityTextPainter _laid(EditEntity$Text text) {
  final painter = EntityTextPainter(text, source: _source);
  addTearDown(painter.dispose);
  return painter;
}

InlinePicture _picture(int start, int end, String key) =>
    InlinePicture(start: start, end: end, content: HostContentKey(key));

void main() {
  group('the colours of a style', () {
    const black = 0xFF000000;
    const white = 0xFFFFFFFF;
    const red = 0xFFFF0000;
    const yellow = 0xFFFFFF00;
    const navy = 0xFF000080;
    for (final (style, color, letters, frame) in [
      (EntityTextStyle.filled, white, black, white),
      (EntityTextStyle.filled, yellow, black, yellow),
      (EntityTextStyle.filled, red, white, red),
      (EntityTextStyle.filled, navy, white, navy),
      (EntityTextStyle.semi, white, white, 0x99000000),
      (EntityTextStyle.semi, red, red, 0x99FFFFFF),
      (EntityTextStyle.semi, navy, navy, 0x99FFFFFF),
      (EntityTextStyle.framed, white, white, black),
      (EntityTextStyle.framed, navy, navy, white),
      (EntityTextStyle.plain, red, red, null),
    ]) {
      test('${style.name} in ${color.toRadixString(16)}', () {
        final format = EntityTextFormat(
          _text('a', style: style, color: color),
          source: _source,
        );
        expect(format.style.color, Color(letters));
        expect(format.frame, frame == null ? null : Color(frame));
      });
    }
  });

  test('no style moves a word, and the text with its frame keeps in its '
      'width', () {
    final sizes = {
      for (final style in EntityTextStyle.values)
        // 8 letters and the frame's 2 x 30 take 780; a ninth does not fit.
        _laid(_text('aaaa aaaa', style: style, maxWidth: 780)).size,
    };
    expect(sizes, hasLength(1));
    expect(sizes.single.width, 4 * 90 + 60);
    expect(sizes.single.height, 180);
  });

  test('an empty text is as high as a line', () {
    final size = _laid(_text('')).size;
    expect(size.width, 60);
    expect(size.height, 90);
  });

  test('lines start at the side the text is read from', () {
    for (final (says, align, isLeft) in [
      ('a', EntityTextAlign.start, true),
      ('a', EntityTextAlign.end, false),
      ('ש', EntityTextAlign.start, false),
      ('ש', EntityTextAlign.end, true),
      // What has no direction does not count.
      ('12. ש a', EntityTextAlign.start, false),
      ('🌞 12', EntityTextAlign.start, true),
    ]) {
      final painter = _laid(_text(says, align: align));
      expect(
        painter.box.center.dx < painter.format.width / 2,
        isLeft,
        reason: '$says $align',
      );
    }
  });

  test('a typeface that is not known is the first one', () {
    const faces = EntityTypefaces({
      TypefaceKey('mine'): EntityTypeface(families: ['Mine', 'Other']),
      TypefaceKey('lean'): EntityTypeface(isItalic: true),
    });
    TextStyle style(String key) => EntityTextFormat(
      _text('a', typeface: key),
      source: _source,
      typefaces: faces,
    ).style;
    expect(style('gone').fontFamily, 'Mine');
    expect(style('gone').fontFamilyFallback, ['Other']);
    expect(style('lean').fontStyle, FontStyle.italic);
  });

  group('the frame', () {
    const first = Rect.fromLTRB(100, 0, 300, 40);
    const second = Rect.fromLTRB(0, 40, 400, 80);

    test('goes around the lines, not between them', () {
      final path = EntityTextFrame.around([first, second], radius: 12);
      expect(path.getBounds(), const Rect.fromLTRB(0, 0, 400, 80));
      expect(path.contains(const Offset(200, 40)), isTrue);
      expect(path.contains(const Offset(50, 20)), isFalse);
      // Rounded outwards, and filled where two lines meet.
      expect(path.contains(const Offset(101, 1)), isFalse);
      expect(path.contains(const Offset(1, 79)), isFalse);
      expect(path.contains(const Offset(99, 39)), isTrue);
    });

    test('draws edges that nearly meet out to one', () {
      final path = EntityTextFrame.around(const [
        Rect.fromLTRB(20, 0, 300, 40),
        Rect.fromLTRB(10, 40, 200, 80),
        Rect.fromLTRB(0, 80, 210, 120),
      ], radius: 12);
      expect(path.contains(const Offset(1, 30)), isTrue);
      expect(path.contains(const Offset(1, 60)), isTrue);
      expect(path.contains(const Offset(209, 60)), isTrue);
      expect(path.contains(const Offset(250, 60)), isFalse);
    });

    test('has a gap at an empty line', () {
      final path = EntityTextFrame.around(const [
        first,
        Rect.fromLTRB(200, 40, 200, 80),
        Rect.fromLTRB(0, 80, 400, 120),
      ], radius: 12);
      expect(path.contains(const Offset(200, 60)), isFalse);
      expect(path.contains(const Offset(200, 100)), isTrue);
    });

    test('is nothing for a text without letters', () {
      final path = EntityTextFrame.around(const [
        Rect.fromLTRB(200, 0, 200, 40),
      ], radius: 12);
      expect(path.getBounds().isEmpty, isTrue);
    });
  });

  group('pictures inside a text', () {
    const mark = EntityInlineText.placeholder;
    final entity = _text(
      'a(one)(two)b',
      pictures: [_picture(1, 6, '1'), _picture(6, 11, '2')],
    );

    test('are one character each, and come back as they were', () {
      final inline = EntityInlineText.of(entity);
      expect(inline.text, 'a$mark${mark}b');
      expect(inline.inRecipe.$1, entity.text);
      expect(inline.inRecipe.$2, entity.pictures);
      // Two letters of 90, two pictures of 108 and the frame's room.
      expect(_laid(entity).size.width, 2 * 90 + 2 * 108 + 60);
    });

    test('stay with the text around them while it is typed', () {
      final inline = EntityInlineText.of(entity);
      for (final (next, caret, text, keys) in [
        ('xa$mark${mark}b', 1, 'xa(one)(two)b', ['1', '2']),
        ('a${mark}x${mark}b', 3, 'a(one)x(two)b', ['1', '2']),
        ('a$mark${mark}bx', 5, 'a(one)(two)bx', ['1', '2']),
        // Which of the two went is known by the caret.
        ('a${mark}b', 1, 'a(two)b', ['2']),
        ('a${mark}b', 2, 'a(one)b', ['1']),
        ('ab', 1, 'ab', <String>[]),
        ('', 0, '', <String>[]),
        ('new', 3, 'new', <String>[]),
      ]) {
        final (says, pictures) = inline.change(next, caret: caret).inRecipe;
        expect(says, text, reason: '$next at $caret');
        expect([for (final one in pictures) one.content.value], keys);
      }
    });

    test('a pasted mark is a letter, not a picture', () {
      final (text, pictures) = EntityInlineText.of(
        _text('ab'),
      ).change('a${mark}b').inRecipe;
      expect(text, 'a${mark}b');
      expect(pictures, isEmpty);
    });
  });
}
