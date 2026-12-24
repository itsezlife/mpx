import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/policy/policy.dart';

/// How the entries of a menu lie.
enum EditorMenuForm {
  /// Words beside each other.
  row,

  /// One under the other, each with its glyph.
  column,
}

/// Where the menu of something selected on the picture opens.
enum EditorMenuPlace {
  /// Over it, a little above its middle.
  middle,

  /// Above its frame, or under it where there is no room.
  frame,

  /// Where the pointer is.
  pointer,
}

/// How the menus of the editor behave on a platform.
@immutable
final class EditorMenuPolicy {
  /// Creates a policy; the defaults are those of [$Android].
  const EditorMenuPolicy({
    this.form = EditorMenuForm.row,
    this.place = EditorMenuPlace.middle,
    this.rowExtent = 48,
    this.holdsToFill = true,
  });

  /// Android: a row of words over what is selected.
  static const EditorMenuPolicy $Android = EditorMenuPolicy();

  /// iOS: a row of words above the frame.
  static const EditorMenuPolicy $IOS = EditorMenuPolicy(
    place: EditorMenuPlace.frame,
    holdsToFill: false,
  );

  /// Desktop: a list at the pointer.
  static const EditorMenuPolicy $Desktop = EditorMenuPolicy(
    form: EditorMenuForm.column,
    place: EditorMenuPlace.pointer,
    rowExtent: 33,
    holdsToFill: false,
  );

  /// The browser: a list at the pointer or the finger, high enough for
  /// either.
  static const EditorMenuPolicy $Web = EditorMenuPolicy(
    form: EditorMenuForm.column,
    place: EditorMenuPlace.pointer,
    holdsToFill: false,
  );

  /// The preset for [environment].
  static EditorMenuPolicy forEnvironment(EditEnvironment environment) =>
      switch (environment.platform) {
        EditPlatform.android => $Android,
        EditPlatform.iOS => $IOS,
        EditPlatform.macOS || EditPlatform.desktop => $Desktop,
        EditPlatform.web => $Web,
      };

  /// The form of the menu of something selected. A menu a button opens is
  /// always a column.
  final EditorMenuForm form;

  /// Where that menu opens. Without a pointer's place it is
  /// [EditorMenuPlace.frame].
  final EditorMenuPlace place;

  /// The least height of an entry.
  final double rowExtent;

  /// Whether holding a shape in the list of shapes fills the shapes, or
  /// empties them. Else the list has an entry for it.
  final bool holdsToFill;

  @override
  bool operator ==(Object other) =>
      other is EditorMenuPolicy &&
      other.form == form &&
      other.place == place &&
      other.rowExtent == rowExtent &&
      other.holdsToFill == holdsToFill;

  @override
  int get hashCode => Object.hash(form, place, rowExtent, holdsToFill);
}
