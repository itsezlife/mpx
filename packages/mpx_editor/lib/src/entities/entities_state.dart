import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entity_text_look.dart';

/// What the entities are at: for the picture, which draws the [part], and for
/// the controls around it.
@immutable
final class EntitiesState {
  /// Creates the state.
  const EntitiesState({
    required this.part,
    required this.selected,
    required this.phase,
    this.look = const EntityTextLook(),
    this.isPicking = false,
  });

  /// The entities as the recipe keeps them, or null when there are none. It
  /// follows a gesture and a text being typed; a text still empty is not in
  /// it.
  final EntitiesPart? part;

  /// The selected entity. It may be a text still empty, so not in [part].
  final EntityId? selected;

  /// What is going on.
  final EntitiesPhase phase;

  /// How the next text looks.
  final EntityTextLook look;

  /// Whether the host was asked for content and has not answered; another
  /// request is dropped until it has.
  final bool isPicking;

  /// Whether nothing moves. Finishing waits for it.
  bool get isReady =>
      phase is! EntitiesPhase$Moving && phase is! EntitiesPhase$Settling;

  /// The [part] without the text being edited: what to draw under a field
  /// that shows the text itself.
  EntitiesPart? get partUnderEdit {
    final entities = part?.entities;
    if (phase case EntitiesPhase$Editing(:final id) when entities != null) {
      final rest = entities.where((entity) => entity.id != id);
      return rest.isEmpty ? null : EntitiesPart(rest);
    }
    return part;
  }

  @override
  bool operator ==(Object other) =>
      other is EntitiesState &&
      other.part == part &&
      other.selected == selected &&
      other.phase == phase &&
      other.look == look &&
      other.isPicking == isPicking;

  @override
  int get hashCode => Object.hash(part, selected, phase, look, isPicking);

  @override
  String toString() =>
      'EntitiesState($phase, $part, selected: $selected, '
      'isPicking: $isPicking)';
}

/// What goes on with the entities. All but [EntitiesPhase$Idle] concern the
/// selected one.
@immutable
sealed class EntitiesPhase {
  const EntitiesPhase();
}

/// Nothing.
final class EntitiesPhase$Idle extends EntitiesPhase {
  /// Creates the phase.
  const EntitiesPhase$Idle();

  @override
  bool operator ==(Object other) => other is EntitiesPhase$Idle;

  @override
  int get hashCode => (EntitiesPhase$Idle).hashCode;

  @override
  String toString() => 'idle';
}

/// How the user holds an entity.
enum EntityGrip {
  /// With one finger or the mouse: it moves.
  drag,

  /// With two fingers or on a trackpad: it moves, scales and turns.
  pinch,

  /// By a handle of its frame: it scales and turns about its middle.
  handle,
}

/// The user moves the entity.
final class EntitiesPhase$Moving extends EntitiesPhase {
  /// Creates the phase.
  const EntitiesPhase$Moving(this.grip);

  /// How it is held.
  final EntityGrip grip;

  @override
  bool operator ==(Object other) =>
      other is EntitiesPhase$Moving && other.grip == grip;

  @override
  int get hashCode => Object.hash(EntitiesPhase$Moving, grip);

  @override
  String toString() => 'moving(${grip.name})';
}

/// The entity was let go and is on its last pixels to where it snapped. Any
/// input puts it there.
final class EntitiesPhase$Settling extends EntitiesPhase {
  /// Creates the phase.
  const EntitiesPhase$Settling();

  @override
  bool operator ==(Object other) => other is EntitiesPhase$Settling;

  @override
  int get hashCode => (EntitiesPhase$Settling).hashCode;

  @override
  String toString() => 'settling';
}

/// The menu of the entity is open.
final class EntitiesPhase$Menu extends EntitiesPhase {
  /// Creates the phase.
  const EntitiesPhase$Menu(this.menu);

  /// What it offers.
  final EntityMenu menu;

  @override
  bool operator ==(Object other) =>
      other is EntitiesPhase$Menu && other.menu == menu;

  @override
  int get hashCode => Object.hash(EntitiesPhase$Menu, menu);

  @override
  String toString() => 'menu($menu)';
}

/// The text is being edited in place.
final class EntitiesPhase$Editing extends EntitiesPhase {
  /// Creates the phase.
  const EntitiesPhase$Editing(this.text, {required this.isNew});

  /// The text as typed so far, also while it is empty.
  final EditEntity$Text text;

  /// Its identity.
  EntityId get id => text.id;

  /// Whether it is not in the recipe yet: a cancelled edit leaves nothing.
  final bool isNew;

  @override
  bool operator ==(Object other) =>
      other is EntitiesPhase$Editing &&
      other.text == text &&
      other.isNew == isNew;

  @override
  int get hashCode => Object.hash(EntitiesPhase$Editing, text, isNew);

  @override
  String toString() => 'editing(${id.value}, isNew: $isNew)';
}

/// What the menu of an entity may offer.
enum EntityCommand {
  /// Takes it away.
  delete,

  /// Edits a text in place.
  edit,

  /// Flips host content left to right.
  flip,

  /// Brings it in front of the others.
  bringForward,

  /// Adds a copy of a text or of host content.
  duplicate,

  /// Chooses a text's style: opens a choice of the skin's.
  style,

  /// Chooses a text's typeface: opens a choice of the skin's.
  typeface,

  /// Chooses the side a text's lines line up on: opens a choice of the
  /// skin's.
  align;

  /// Whether it means anything for [entity].
  bool isFor(EditEntity entity) => switch (this) {
    delete || bringForward => true,
    edit || style || typeface || align => entity is EditEntity$Text,
    flip => entity is EditEntity$Host,
    duplicate => entity is! EditEntity$Photo,
  };
}

/// The open menu of an entity.
@immutable
final class EntityMenu {
  /// Creates the menu.
  const EntityMenu({required this.entity, required this.commands, this.at});

  /// Whose menu it is.
  final EntityId entity;

  /// What it offers, in order.
  final List<EntityCommand> commands;

  /// Where on the canvas the user asked for it, for a menu that opens at the
  /// cursor; null when it belongs to the selection's frame.
  final Offset? at;

  @override
  bool operator ==(Object other) =>
      other is EntityMenu &&
      other.entity == entity &&
      listEquals(other.commands, commands) &&
      other.at == at;

  @override
  int get hashCode => Object.hash(entity, Object.hashAll(commands), at);

  @override
  String toString() =>
      '${entity.value}: ${commands.map((command) => command.name).join(', ')}';
}

/// Something the entities tell once, unlike the states they pass through.
@immutable
sealed class EntitiesEvent {
  const EntitiesEvent();
}

/// A gesture or a command ended with other entities: one step of a history.
final class EntitiesEvent$Step extends EntitiesEvent {
  /// Creates the event.
  const EntitiesEvent$Step(this.part);

  /// The new entities; null when there are none left.
  final EntitiesPart? part;

  @override
  bool operator ==(Object other) =>
      other is EntitiesEvent$Step && other.part == part;

  @override
  int get hashCode => Object.hash(EntitiesEvent$Step, part);

  @override
  String toString() => 'EntitiesEvent.step($part)';
}

/// The moments a device may let the user feel.
enum EntityHaptic {
  /// A place or an angle caught the entity.
  snap,

  /// The entity got as small or as large as it can.
  limit,

  /// A long press was long enough.
  longPress,
}

/// A moment for a haptic.
final class EntitiesEvent$Haptic extends EntitiesEvent {
  /// Creates the event.
  const EntitiesEvent$Haptic(this.haptic);

  /// Which.
  final EntityHaptic haptic;

  @override
  bool operator ==(Object other) =>
      other is EntitiesEvent$Haptic && other.haptic == haptic;

  @override
  int get hashCode => Object.hash(EntitiesEvent$Haptic, haptic);

  @override
  String toString() => 'EntitiesEvent.haptic(${haptic.name})';
}
