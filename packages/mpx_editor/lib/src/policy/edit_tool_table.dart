import 'package:flutter/foundation.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';
import 'package:mpx_editor/src/policy/edit_reach.dart';
import 'package:mpx_editor/src/policy/edit_tool.dart';

/// The tools a scenario offers for one kind of source on one platform, as
/// data: which are on by default and which a host may turn on.
///
/// A row may name tools the engines do not have there yet; [accessOn] leaves
/// them out.
@immutable
final class EditToolRow {
  /// Creates a row.
  const EditToolRow({
    this.on = const {},
    this.off = const {},
    this.from = EditStage.photo,
  });

  /// The tools on by default.
  final Set<EditTool> on;

  /// The tools a host may turn on.
  final Set<EditTool> off;

  /// The earliest stage the row as a whole works at.
  final EditStage from;

  /// What of this row works for a [kind] of source on [platform], once the
  /// engines have reached [landed].
  EditToolAccess accessOn(
    EditPlatform platform,
    EditSourceKind kind, {
    EditStage landed = EditStage.landed,
  }) {
    bool works(EditTool tool) =>
        from.isIn(landed) &&
        (EditReach.stageOf(tool, platform, kind)?.isIn(landed) ?? false);
    final defaults = {...on.where(works)};
    return EditToolAccess(
      can: {...defaults, ...off.where(works)},
      defaults: defaults,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is EditToolRow &&
      setEquals(other.on, on) &&
      setEquals(other.off, off) &&
      other.from == from;

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(on),
    Object.hashAllUnordered(off),
    from,
  );

  @override
  String toString() =>
      'EditToolRow(on: ${_names(on)}, off: ${_names(off)}, '
      'from: ${from.name})';
}

/// The tools of one cell of a tool table, in its two layers.
@immutable
final class EditToolAccess {
  /// Creates the access. [defaults] lie inside [can].
  const EditToolAccess({required this.can, required this.defaults});

  /// No tool at all: the source is used as it is.
  static const EditToolAccess none = EditToolAccess(can: {}, defaults: {});

  /// The tools that work here. Nothing a host sets reaches outside them.
  final Set<EditTool> can;

  /// The tools that are on when a host sets nothing.
  final Set<EditTool> defaults;

  /// The tools shown to the user when a host turns [turnedOn] on and
  /// [turnedOff] off. A tool in both is off; one outside [can] stays off.
  Set<EditTool> withHost({
    Set<EditTool> turnedOn = const {},
    Set<EditTool> turnedOff = const {},
  }) => {
    for (final tool in EditTool.values)
      if (!turnedOff.contains(tool) &&
          (defaults.contains(tool) ||
              turnedOn.contains(tool) && can.contains(tool)))
        tool,
  };

  @override
  bool operator ==(Object other) =>
      other is EditToolAccess &&
      setEquals(other.can, can) &&
      setEquals(other.defaults, defaults);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(can),
    Object.hashAllUnordered(defaults),
  );

  @override
  String toString() =>
      'EditToolAccess(can: ${_names(can)}, defaults: ${_names(defaults)})';
}

/// A scenario's tools: a row for each kind of source on each platform.
///
/// macOS reads [desktop]'s rows; what differs there is how far the engines
/// reach. A kind without a row cannot be edited.
@immutable
final class EditToolTable {
  /// Creates the table.
  const EditToolTable({
    required this.android,
    required this.iOS,
    required this.desktop,
    required this.web,
  });

  /// The same [rows] on every platform.
  const EditToolTable.everywhere(Map<EditSourceKind, EditToolRow> rows)
    : this(android: rows, iOS: rows, desktop: rows, web: rows);

  /// Android's rows.
  final Map<EditSourceKind, EditToolRow> android;

  /// iOS's rows.
  final Map<EditSourceKind, EditToolRow> iOS;

  /// The rows of macOS, Windows and Linux.
  final Map<EditSourceKind, EditToolRow> desktop;

  /// The rows of a browser, on any system and at any width.
  final Map<EditSourceKind, EditToolRow> web;

  /// What works for a [kind] of source on [platform], once the engines have
  /// reached [landed].
  EditToolAccess accessOn(
    EditPlatform platform,
    EditSourceKind kind, {
    EditStage landed = EditStage.landed,
  }) {
    final rows = switch (platform) {
      EditPlatform.android => android,
      EditPlatform.iOS => iOS,
      EditPlatform.macOS || EditPlatform.desktop => desktop,
      EditPlatform.web => web,
    };
    return rows[kind]?.accessOn(platform, kind, landed: landed) ??
        EditToolAccess.none;
  }

  @override
  bool operator ==(Object other) =>
      other is EditToolTable &&
      mapEquals(other.android, android) &&
      mapEquals(other.iOS, iOS) &&
      mapEquals(other.desktop, desktop) &&
      mapEquals(other.web, web);

  @override
  int get hashCode => Object.hash(
    _hashOf(android),
    _hashOf(iOS),
    _hashOf(desktop),
    _hashOf(web),
  );

  static int _hashOf(Map<EditSourceKind, EditToolRow> rows) =>
      Object.hashAllUnordered([
        for (final MapEntry(:key, :value) in rows.entries)
          Object.hash(key, value),
      ]);
}

String _names(Set<EditTool> tools) =>
    '{${tools.map((tool) => tool.name).join(', ')}}';
