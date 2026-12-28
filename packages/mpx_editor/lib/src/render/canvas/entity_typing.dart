import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/entities/entity_inline_text.dart';
import 'package:mpx_editor/src/entities/entity_text_format.dart';

/// What a field over a text edits: the text with a character of its own for
/// every picture in it, looking as the render draws it.
///
/// Equal pictures have the same character, others have another one, all from
/// the private use area. So whatever a field does with its text (deletes,
/// selects, moves, undoes) takes the pictures along, and nothing here has to
/// find out what was done. With one mark for all of them, an undo that brings
/// a mark back would not say of which picture.
///
/// A copy leaves the field as the letters the pictures stand for: no other app
/// knows the characters.
final class EntityTyping extends TextEditingController {
  /// Edits the text [entities] has under edit, whose text is [inline] now.
  factory EntityTyping(EntitiesController entities, EntityInlineText inline) {
    final marks = _Marks();
    final text = marks.write(inline);
    return EntityTyping._(entities, marks, inline, text);
  }

  EntityTyping._(this.entities, this._marks, this._inline, String text)
    : super.fromValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ),
      );

  /// Whose text it is.
  EntitiesController entities;

  /// How it looks.
  late EntityTextFormat format;

  /// What is shown in a picture's place, a square of [side].
  late InlineSpan Function(EntityInlinePicture picture, double side) pictureOf;

  final _Marks _marks;

  /// The text and its pictures.
  EntityInlineText get inline => _inline;
  EntityInlineText _inline;

  /// What is selected, in the recipe's text.
  TextRange get selectionInRecipe {
    if (!selection.isValid)
      return TextRange.collapsed(_inline.placeInRecipe(0));
    return TextRange(
      start: _inline.placeInRecipe(selection.start),
      end: _inline.placeInRecipe(selection.end),
    );
  }

  /// Takes a text that was not typed here, with [selection] of the recipe's.
  void take(EntityInlineText inline, TextRange selection) {
    final text = _marks.write(inline);
    int place(int inRecipe) => inline.placeOf(inRecipe).clamp(0, text.length);
    value = TextEditingValue(
      text: text,
      selection: TextSelection(
        baseOffset: place(selection.start),
        extentOffset: place(selection.end),
      ),
    );
  }

  @override
  set value(TextEditingValue next) {
    if (next.text != text) _inline = _marks.read(next.text);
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

  // --- The clipboard ----------------------------------------------------------

  /// Copies what is selected in [field], or cuts it.
  void copy(
    EditableTextState field,
    SelectionChangedCause cause, {
    bool cuts = false,
  }) {
    if (!selection.isValid || selection.isCollapsed) return;
    final (text, pictures) = _inline
        .part(selection.start, selection.end)
        .inRecipe;
    cuts ? field.cutSelection(cause) : field.copySelection(cause);
    entities.copied = pictures.isEmpty
        ? null
        : (text: text, pictures: pictures);
    // In place of the characters the field has just put there.
    if (pictures.isNotEmpty) {
      unawaited(Clipboard.setData(ClipboardData(text: text)));
    }
  }

  /// Pastes into [field]; letters that were copied from pictures here are the
  /// pictures again.
  Future<void> paste(
    EditableTextState field,
    SelectionChangedCause cause,
  ) async {
    final copied = entities.copied;
    if (copied == null) return field.pasteText(cause);
    if (!selection.isValid) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || !field.mounted || !selection.isValid) return;
    final piece = text == copied.text
        ? EntityInlineText.fromRecipe(copied.text, copied.pictures)
        : EntityInlineText.letters(text);
    final from = selection.start;
    field.userUpdateTextEditingValue(
      TextEditingValue(
        text: _marks.write(_inline.replaced(from, selection.end, piece)),
        selection: TextSelection.collapsed(offset: from + piece.text.length),
      ),
      cause,
    );
    if (cause == SelectionChangedCause.toolbar) field.hideToolbar();
  }
}

/// The characters that stand for pictures in one field.
final class _Marks {
  static const int _first = 0xE000;
  static const int _last = 0xF8FF;

  final Map<(HostContentKey, String), String> _markOf = {};
  final Map<String, EntityInlineText> _pictureOf = {};

  /// The characters of [inline].
  String write(EntityInlineText inline) {
    final text = StringBuffer();
    var end = 0;
    for (final EntityInlinePicture(:offset, :content, :replaces)
        in inline.pictures) {
      text
        ..write(inline.text.substring(end, offset))
        ..write(_mark(content, replaces, inline.text));
      end = offset + 1;
    }
    text.write(inline.text.substring(end));
    return '$text';
  }

  /// What the characters of [text] stand for.
  EntityInlineText read(String text) {
    if (_pictureOf.isEmpty) return EntityInlineText.letters(text);
    var inline = EntityInlineText.letters(text);
    for (var at = 0; at < text.length; at++) {
      // As long as the character it replaces, so the places hold.
      if (_pictureOf[text[at]] case final picture?) {
        inline = inline.replaced(at, at + 1, picture);
      }
    }
    return inline;
  }

  // One that the text does not have as a letter: some fonts do.
  String _mark(HostContentKey content, String replaces, String among) =>
      _markOf[(content, replaces)] ??= () {
        for (var code = _first; code <= _last; code++) {
          final mark = String.fromCharCode(code);
          if (_pictureOf.containsKey(mark) || among.contains(mark)) continue;
          _pictureOf[mark] = EntityInlineText.picture(
            replaces: replaces,
            content: content,
          );
          return mark;
        }
        throw StateError('More pictures than a text can hold');
      }();
}
