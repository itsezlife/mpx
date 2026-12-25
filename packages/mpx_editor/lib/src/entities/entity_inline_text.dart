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
  EntityInlineText._(this.text, List<EntityInlinePicture> pictures)
    : pictures = List.unmodifiable(pictures);

  /// The text of [entity].
  factory EntityInlineText.of(EditEntity$Text entity) =>
      EntityInlineText.fromRecipe(entity.text, entity.pictures);

  /// [whole] with [ranges] of it shown as pictures, in their order.
  factory EntityInlineText.fromRecipe(
    String whole,
    List<InlinePicture> ranges,
  ) {
    final text = StringBuffer();
    final pictures = <EntityInlinePicture>[];
    var end = 0;
    for (final picture in ranges) {
      text.write(whole.substring(end, picture.start));
      pictures.add(
        EntityInlinePicture(
          offset: text.length,
          replaces: whole.substring(picture.start, picture.end),
          content: picture.content,
        ),
      );
      text.write(placeholder);
      end = picture.end;
    }
    text.write(whole.substring(end));
    return EntityInlineText._('$text', pictures);
  }

  /// Letters alone.
  factory EntityInlineText.letters(String text) =>
      EntityInlineText._(text, const []);

  /// One picture alone.
  factory EntityInlineText.picture({
    required String replaces,
    required HostContentKey content,
  }) => EntityInlineText._(placeholder, [
    EntityInlinePicture(offset: 0, replaces: replaces, content: content),
  ]);

  /// The character that holds a picture's place.
  static const String placeholder = '\uFFFC';

  /// What is laid out.
  final String text;

  /// The pictures, in the order of the [text].
  final List<EntityInlinePicture> pictures;

  /// What is from [start] to before [end].
  EntityInlineText part(int start, int end) =>
      EntityInlineText._(text.substring(start, end), [
        for (final picture in pictures)
          if (picture.offset >= start && picture.offset < end)
            picture._movedBy(-start),
      ]);

  /// This text with [piece] in place of what is from [start] to before [end].
  EntityInlineText replaced(int start, int end, EntityInlineText piece) =>
      EntityInlineText._(text.replaceRange(start, end, piece.text), [
        for (final picture in pictures)
          if (picture.offset < start) picture,
        for (final picture in piece.pictures) picture._movedBy(start),
        for (final picture in pictures)
          if (picture.offset >= end)
            picture._movedBy(piece.text.length - (end - start)),
      ]);

  /// Where the recipe's text has what is at [place] here.
  int placeInRecipe(int place) {
    var moved = place;
    for (final picture in pictures) {
      if (picture.offset < place) moved += picture.replaces.length - 1;
    }
    return moved;
  }

  /// Where this has what is at [place] of the recipe's text. A place inside of
  /// a picture's range is the one before the picture.
  int placeOf(int place) {
    var moved = place;
    for (final picture in pictures) {
      final length = picture.replaces.length;
      if (moved <= picture.offset) break;
      moved = moved < picture.offset + length
          ? picture.offset
          : moved - (length - 1);
    }
    return moved;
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
