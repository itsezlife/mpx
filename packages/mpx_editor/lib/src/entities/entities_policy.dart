import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/canvas/canvas_snapping.dart';
import 'package:mpx_editor/src/entities/entities_state.dart';
import 'package:mpx_editor/src/entities/entity_typeface.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';

/// What opens the menu of an entity.
enum EntityMenuTrigger {
  /// A tap on the entity that is selected already.
  tap,

  /// A long press on any.
  hold,

  /// The right button on any.
  secondary,
}

/// How a text that was pasted is made to fit: its letters get smaller, down to
/// the smallest the policy has, never a word less.
@immutable
final class EntityPasteFit {
  /// Creates the rule.
  const EntityPasteFit({
    this.heightShare = 1 / 3,
    this.leastLetters = 4,
    this.step,
  });

  /// The most of the height in view a text may take after a paste.
  final double heightShare;

  /// How many more letters at once are a paste, not typing.
  final int leastLetters;

  /// What the font size is multiplied by, over and over until the text fits;
  /// null to take it down once, by as much as the text is too high.
  final double? step;

  @override
  bool operator ==(Object other) =>
      other is EntityPasteFit &&
      other.heightShare == heightShare &&
      other.leastLetters == leastLetters &&
      other.step == step;

  @override
  int get hashCode => Object.hash(heightShare, leastLetters, step);
}

/// How the entities answer to the user. Every cell is a host's to change.
///
/// | | [$Android] | [$IOS] | [$Desktop] | [$Web] |
/// | --- | --- | --- | --- | --- |
/// | [menuOn] | tap on selected, hold | tap on selected, hold | right click | right click, or hold |
/// | [menu] | the common ones | and move forward | the common ones | and a text's look |
/// | [textMenu] | as [menu] | as [menu] | its look, then the common ones | as [menu] |
/// | [doubleTapEdits] | no | no | yes | with a mouse |
/// | [raisesOnSelect] | yes | no | yes | yes |
/// | [snapping] | 12 px, 90° | 2 %, 45° | Android's | Android's |
/// | [dragSlop] | 16 | 16 | 4 | 4 with a mouse |
/// | [frameInset] | 12 | 12 | 0 | 12 |
/// | [handleStep]: Shift on a handle | nothing | nothing | turns by 45° | nothing |
/// | [pasteFit] | at once | at once | by tenths | by tenths |
/// | [textSize] | 1/9 of the width | 1/9 of the width | 1/15 of the shorter side | 1/9 of the width |
@immutable
final class EntitiesPolicy {
  /// Creates a policy; the defaults are [$Android]'s.
  const EntitiesPolicy({
    this.dragSlop = 16,
    this.handleSlop = 2,
    this.handleExtent = 40,
    this.frameInset = 12,
    this.handleStep,
    this.menuOn = const {EntityMenuTrigger.tap, EntityMenuTrigger.hold},
    this.menu = const [
      EntityCommand.delete,
      EntityCommand.edit,
      EntityCommand.flip,
      EntityCommand.duplicate,
    ],
    this.textMenu,
    this.longPress = const Duration(milliseconds: 500),
    this.doubleTapEdits = false,
    this.raisesOnSelect = true,
    this.snapping = const CanvasSnapping(),
    this.minScale = 0.1,
    this.maxScale = 100,
    this.textStyles = EntityTextStyle.values,
    this.minTextSize = 0.5 / 9,
    this.maxTextSize = 2 / 9,
    this.textSize = 1 / 9,
    this.textByShorterSide = false,
    this.textMargin = 20,
    this.pasteFit = const EntityPasteFit(),
    this.typefaces = EntityTypefaces.system,
    this.contentShare = 0.5,
    this.contentScale = 0.75,
    this.contentByHeight = false,
    this.stepShare = 0.1,
    this.maxEntities,
  });

  /// Android's behaviour.
  static const EntitiesPolicy $Android = EntitiesPolicy();

  /// iOS's behaviour.
  static const EntitiesPolicy $IOS = EntitiesPolicy(
    handleExtent: 44,
    menu: [
      EntityCommand.delete,
      EntityCommand.edit,
      EntityCommand.flip,
      EntityCommand.bringForward,
      EntityCommand.duplicate,
    ],
    raisesOnSelect: false,
    snapping: CanvasSnapping.$IOS,
  );

  /// The behaviour of macOS, Windows and Linux.
  static const EntitiesPolicy $Desktop = EntitiesPolicy(
    dragSlop: 4,
    handleExtent: 20,
    frameInset: 0,
    contentScale: 1,
    contentByHeight: true,
    handleStep: 45,
    minTextSize: 1 / 50,
    textSize: 1 / 15,
    textByShorterSide: true,
    menuOn: {EntityMenuTrigger.secondary},
    textMenu: [
      EntityCommand.style,
      EntityCommand.typeface,
      EntityCommand.align,
      EntityCommand.edit,
      EntityCommand.duplicate,
      EntityCommand.delete,
    ],
    doubleTapEdits: true,
    pasteFit: EntityPasteFit(step: 0.9),
  );

  /// A browser's behaviour with a mouse; [forEnvironment] gives a finger a
  /// long press, a longer slop and larger handles.
  static const EntitiesPolicy $Web = EntitiesPolicy(
    dragSlop: 4,
    handleExtent: 20,
    menuOn: {EntityMenuTrigger.secondary},
    menu: [
      EntityCommand.delete,
      EntityCommand.edit,
      EntityCommand.flip,
      EntityCommand.duplicate,
      EntityCommand.style,
      EntityCommand.typeface,
      EntityCommand.align,
    ],
    doubleTapEdits: true,
    pasteFit: EntityPasteFit(step: 0.9),
  );

  /// The preset for [environment].
  static EntitiesPolicy forEnvironment(EditEnvironment environment) =>
      switch (environment.platform) {
        EditPlatform.android => $Android,
        EditPlatform.iOS => $IOS,
        EditPlatform.macOS || EditPlatform.desktop => $Desktop,
        EditPlatform.web => switch (environment.input) {
          EditInputClass.pointer => $Web,
          EditInputClass.touch => $Web.copyWith(
            dragSlop: 16,
            handleExtent: 40,
            menuOn: const {EntityMenuTrigger.hold, EntityMenuTrigger.secondary},
            doubleTapEdits: false,
          ),
        },
      };

  /// How far a finger goes before it drags an entity, in logical pixels.
  final double dragSlop;

  /// How far it goes before it turns one by a handle, in logical pixels.
  final double handleSlop;

  /// The side of the box that takes a handle, in logical pixels. An entity
  /// smaller than it is held as if it were that large.
  final double handleExtent;

  /// How far the selection's frame lies outside the entity, in logical
  /// pixels.
  final double frameInset;

  /// At which angles a handle stops while Shift is held, in degrees between
  /// them as seen; the entity only turns then, and keeps its size. Null where
  /// the key says nothing.
  final double? handleStep;

  /// What opens the menu.
  final Set<EntityMenuTrigger> menuOn;

  /// What the menu offers, in order; what the entity cannot do is left out.
  final List<EntityCommand> menu;

  /// What it offers for a text; null for [menu].
  final List<EntityCommand>? textMenu;

  /// How long a press is long.
  final Duration longPress;

  /// Whether a double click on a text edits it.
  final bool doubleTapEdits;

  /// Whether a selected entity comes to the front.
  final bool raisesOnSelect;

  /// How an entity snaps to places and angles.
  final CanvasSnapping snapping;

  /// The smallest scale.
  final double minScale;

  /// The largest scale.
  final double maxScale;

  /// The styles a text may have, in the order one button cycles them.
  final List<EntityTextStyle> textStyles;

  /// The smallest font size, as a fraction of the source's side that
  /// [textByShorterSide] says.
  final double minTextSize;

  /// The largest font size, as a fraction of the same side.
  final double maxTextSize;

  /// The font size a new text starts at, as a fraction of the same side.
  final double textSize;

  /// Whether the font sizes are shares of the source's shorter side instead of
  /// its width: a text is then as large on a picture that lies as on one that
  /// stands.
  final bool textByShorterSide;

  /// The font sizes on [source], as fractions of its width, as a text has
  /// them.
  ({double least, double most, double first}) textSizesOn(
    MediaDimensions source,
  ) {
    final share = textByShorterSide
        ? math.min(source.width, source.height) / source.width
        : 1.0;
    return (
      least: minTextSize * share,
      most: maxTextSize * share,
      first: textSize * share,
    );
  }

  /// How much narrower than the source a text with its frame stays, in source
  /// pixels.
  final double textMargin;

  /// How a large paste is made to fit.
  final EntityPasteFit pasteFit;

  /// The typefaces a text may have. The render needs the same:
  /// `RenderContent.typefaces`.
  final EntityTypefaces typefaces;

  /// The side of the box new content is fitted into, as a share of the
  /// source's width.
  final double contentShare;

  /// Whether content that is no wider than it is high is fitted by its height
  /// instead, into [contentShare] of the source's height.
  final bool contentByHeight;

  /// The scale new content starts at.
  final double contentScale;

  /// How far a copy, or a new entity whose place is taken, stands to the
  /// right and below, as a share of the width in view.
  final double stepShare;

  /// The most entities there may be; null for no limit.
  final int? maxEntities;

  /// This policy with the given fields replaced.
  EntitiesPolicy copyWith({
    double? dragSlop,
    double? handleSlop,
    double? handleExtent,
    double? frameInset,
    double? Function()? handleStep,
    Set<EntityMenuTrigger>? menuOn,
    List<EntityCommand>? menu,
    List<EntityCommand>? Function()? textMenu,
    Duration? longPress,
    bool? doubleTapEdits,
    bool? raisesOnSelect,
    CanvasSnapping? snapping,
    double? minScale,
    double? maxScale,
    List<EntityTextStyle>? textStyles,
    double? minTextSize,
    double? maxTextSize,
    double? textSize,
    bool? textByShorterSide,
    double? textMargin,
    EntityPasteFit? pasteFit,
    EntityTypefaces? typefaces,
    double? contentShare,
    double? contentScale,
    bool? contentByHeight,
    double? stepShare,
    int? maxEntities,
  }) => EntitiesPolicy(
    dragSlop: dragSlop ?? this.dragSlop,
    handleSlop: handleSlop ?? this.handleSlop,
    handleExtent: handleExtent ?? this.handleExtent,
    frameInset: frameInset ?? this.frameInset,
    handleStep: handleStep == null ? this.handleStep : handleStep(),
    menuOn: menuOn ?? this.menuOn,
    menu: menu ?? this.menu,
    textMenu: textMenu == null ? this.textMenu : textMenu(),
    longPress: longPress ?? this.longPress,
    doubleTapEdits: doubleTapEdits ?? this.doubleTapEdits,
    raisesOnSelect: raisesOnSelect ?? this.raisesOnSelect,
    snapping: snapping ?? this.snapping,
    minScale: minScale ?? this.minScale,
    maxScale: maxScale ?? this.maxScale,
    textStyles: textStyles ?? this.textStyles,
    minTextSize: minTextSize ?? this.minTextSize,
    maxTextSize: maxTextSize ?? this.maxTextSize,
    textSize: textSize ?? this.textSize,
    textByShorterSide: textByShorterSide ?? this.textByShorterSide,
    textMargin: textMargin ?? this.textMargin,
    pasteFit: pasteFit ?? this.pasteFit,
    typefaces: typefaces ?? this.typefaces,
    contentShare: contentShare ?? this.contentShare,
    contentScale: contentScale ?? this.contentScale,
    contentByHeight: contentByHeight ?? this.contentByHeight,
    stepShare: stepShare ?? this.stepShare,
    maxEntities: maxEntities ?? this.maxEntities,
  );

  @override
  bool operator ==(Object other) =>
      other is EntitiesPolicy &&
      other.dragSlop == dragSlop &&
      other.handleSlop == handleSlop &&
      other.handleExtent == handleExtent &&
      other.frameInset == frameInset &&
      other.handleStep == handleStep &&
      setEquals(other.menuOn, menuOn) &&
      listEquals(other.menu, menu) &&
      listEquals(other.textMenu, textMenu) &&
      other.longPress == longPress &&
      other.doubleTapEdits == doubleTapEdits &&
      other.raisesOnSelect == raisesOnSelect &&
      other.snapping == snapping &&
      other.minScale == minScale &&
      other.maxScale == maxScale &&
      listEquals(other.textStyles, textStyles) &&
      other.minTextSize == minTextSize &&
      other.maxTextSize == maxTextSize &&
      other.textSize == textSize &&
      other.textByShorterSide == textByShorterSide &&
      other.textMargin == textMargin &&
      other.pasteFit == pasteFit &&
      other.typefaces == typefaces &&
      other.contentShare == contentShare &&
      other.contentScale == contentScale &&
      other.contentByHeight == contentByHeight &&
      other.stepShare == stepShare &&
      other.maxEntities == maxEntities;

  @override
  int get hashCode => Object.hashAll([
    dragSlop,
    handleSlop,
    handleExtent,
    frameInset,
    handleStep,
    Object.hashAllUnordered(menuOn),
    Object.hashAll(menu),
    Object.hashAll(textMenu ?? const []),
    longPress,
    doubleTapEdits,
    raisesOnSelect,
    snapping,
    minScale,
    maxScale,
    Object.hashAll(textStyles),
    minTextSize,
    maxTextSize,
    textSize,
    textByShorterSide,
    textMargin,
    pasteFit,
    typefaces,
    contentShare,
    contentScale,
    contentByHeight,
    stepShare,
    maxEntities,
  ]);
}
