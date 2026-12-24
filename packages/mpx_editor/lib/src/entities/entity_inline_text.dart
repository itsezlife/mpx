import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// A text as it is laid out and typed in: every host picture is one
/// character, whatever it stands for in the recipe.
///
/// A line breaker and a text field count a picture as one place. In the
/// recipe it replaces a range of any length, which is kept here to be put
/// back.
@immutable
final class EntityInlineText {
  const EntityInlineText._(this.text, this.pictures);

  /// The text of [entity].
  factory EntityInlineText.of(EditEntity$Text entity) {
    final text = StringBuffer();
    final pictures = <EntityInlinePicture>[];
    var end = 0;
    for (final picture in entity.pictures) {
      text.write(entity.text.substring(end, picture.start));
      pictures.add(
        EntityInlinePicture(
          offset: text.length,
          replaces: entity.text.substring(picture.start, picture.end),
          content: picture.content,
        ),
      );
      text.write(placeholder);
      end = picture.end;
    }
    text.write(entity.text.substring(end));
    return EntityInlineText._('$text', List.unmodifiable(pictures));
  }

  /// The character that holds a picture's place.
  static const String placeholder = '\uFFFC';

  /// What is laid out.
  final String text;

  /// The pictures, in the order of the [text].
  final List<EntityInlinePicture> pictures;

  /// This text after an edit made it say [next], with the pictures the edit
  /// left alone. [caret] is where the caret was put, which tells two pictures
  /// side by side apart when one is deleted.
  EntityInlineText change(String next, {int? caret}) {
    if (next == text) return this;
    final most = math.min(text.length, next.length);
    var after = 0;
    if (caret != null &&
        caret >= 0 &&
        next.length - caret <= most &&
        text.endsWith(next.substring(math.min(caret, next.length)))) {
      after = math.max(0, next.length - caret);
    }
    var before = 0;
    while (before < most - after && text[before] == next[before]) {
      before++;
    }
    while (after < most - before &&
        text[text.length - 1 - after] == next[next.length - 1 - after]) {
      after++;
    }
    final by = next.length - text.length;
    return EntityInlineText._(
      next,
      List.unmodifiable([
        for (final picture in pictures)
          if (picture.offset < before)
            picture
          else if (picture.offset >= text.length - after)
            picture._movedBy(by),
      ]),
    );
  }

  /// The text and its pictures as a recipe keeps them.
  (String, List<InlinePicture>) get inRecipe {
    final whole = StringBuffer();
    final ranges = <InlinePicture>[];
    var end = 0;
    for (final EntityInlinePicture(:offset, :replaces, :content) in pictures) {
      whole.write(text.substring(end, offset));
      ranges.add(
        InlinePicture(
          start: whole.length,
          end: whole.length + replaces.length,
          content: content,
        ),
      );
      whole.write(replaces);
      end = offset + 1;
    }
    whole.write(text.substring(end));
    return ('$whole', ranges);
  }

  @override
  bool operator ==(Object other) =>
      other is EntityInlineText &&
      other.text == text &&
      listEquals(other.pictures, pictures);

  @override
  int get hashCode => Object.hash(text, Object.hashAll(pictures));
}

/// One picture of an [EntityInlineText].
@immutable
final class EntityInlinePicture {
  /// Creates the picture.
  const EntityInlinePicture({
    required this.offset,
    required this.replaces,
    required this.content,
  });

  /// Where its character is.
  final int offset;

  /// What the recipe has in its place.
  final String replaces;

  /// The host's name for it.
  final HostContentKey content;

  EntityInlinePicture _movedBy(int by) => EntityInlinePicture(
    offset: offset + by,
    replaces: replaces,
    content: content,
  );

  @override
  bool operator ==(Object other) =>
      other is EntityInlinePicture &&
      other.offset == offset &&
      other.replaces == replaces &&
      other.content == content;

  @override
  int get hashCode => Object.hash(offset, replaces, content);
}
