import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/skin/menu/editor_popover.dart';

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

/// Where a column marks the entry that is on.
enum EditorMenuCheck {
  /// At its end.
  end,

  /// In the place of its sign.
  start,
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
    this.check = EditorMenuCheck.end,
    this.opensBeside = false,
    this.buttonSide = EditorPopoverSide.above,
    this.showsAll = false,
  });

  /// Android: a row of words over what is selected.
  static const EditorMenuPolicy $Android = EditorMenuPolicy();

  /// iOS: a row of words above the frame.
  static const EditorMenuPolicy $IOS = EditorMenuPolicy(
    place: EditorMenuPlace.frame,
    holdsToFill: false,
  );

  /// Desktop: a list at the pointer, its groups beside it.
  static const EditorMenuPolicy $Desktop = EditorMenuPolicy(
    form: EditorMenuForm.column,
    place: EditorMenuPlace.pointer,
    rowExtent: 33,
    holdsToFill: false,
    check: EditorMenuCheck.start,
    opensBeside: true,
    buttonSide: EditorPopoverSide.aboveEnd,
    showsAll: true,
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

  /// Where an entry that is on has its mark.
  final EditorMenuCheck check;

  /// Whether a group opens in a menu beside this one, under a pointer too;
  /// else it takes the place of the entries.
  final bool opensBeside;

  /// Where the menu of a button opens.
  final EditorPopoverSide buttonSide;

  /// Whether the menu of something selected has everything in sight: a sign
  /// for each entry, the styles of a text one under the other, its alignment
  /// as one entry that goes to the next while the menu stays, and a line
  /// between the look and the rest. Else the look is in groups.
  final bool showsAll;

  /// This policy with the given fields replaced.
  EditorMenuPolicy copyWith({
    EditorMenuForm? form,
    EditorMenuPlace? place,
    double? rowExtent,
    bool? holdsToFill,
    EditorMenuCheck? check,
    bool? opensBeside,
    EditorPopoverSide? buttonSide,
    bool? showsAll,
  }) => EditorMenuPolicy(
    form: form ?? this.form,
    place: place ?? this.place,
    rowExtent: rowExtent ?? this.rowExtent,
    holdsToFill: holdsToFill ?? this.holdsToFill,
    check: check ?? this.check,
    opensBeside: opensBeside ?? this.opensBeside,
    buttonSide: buttonSide ?? this.buttonSide,
    showsAll: showsAll ?? this.showsAll,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorMenuPolicy &&
      other.form == form &&
      other.place == place &&
      other.rowExtent == rowExtent &&
      other.holdsToFill == holdsToFill &&
      other.check == check &&
      other.opensBeside == opensBeside &&
      other.buttonSide == buttonSide &&
      other.showsAll == showsAll;

  @override
  int get hashCode => Object.hash(
    form,
    place,
    rowExtent,
    holdsToFill,
    check,
    opensBeside,
    buttonSide,
    showsAll,
  );
}
