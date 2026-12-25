import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/policy/policy.dart';
import 'package:mpx_editor/src/render/render.dart';

/// What a session edits.
@immutable
sealed class EditItem {
  const EditItem();

  /// The picture of [source]; [kind] is a cover's when it is one.
  const factory EditItem.photo(EditSource source, {EditSourceKind kind}) =
      EditItem$Photo;

  /// The video on [surface], which stays its maker's.
  ///
  /// [source] is what a transcoder read from the file: a recipe is written in
  /// its pixels and its time, so a guess will not do. [sourceBytes] is the
  /// file's size.
  const factory EditItem.video({
    required VideoSurface surface,
    required SourceVideo source,
    int? sourceBytes,
    EditSourceKind kind,
  }) = EditItem$Video;

  /// What it is for the tools.
  EditSourceKind get kind;
}

/// See [EditItem.photo].
final class EditItem$Photo extends EditItem {
  /// Creates the item.
  const EditItem$Photo(this.source, {this.kind = EditSourceKind.photo})
    : assert(
        kind == EditSourceKind.photo || kind == EditSourceKind.cover,
        'A video goes in with its surface.',
      );

  /// The untouched original.
  final EditSource source;

  @override
  final EditSourceKind kind;
}

/// See [EditItem.video].
final class EditItem$Video extends EditItem {
  /// Creates the item.
  const EditItem$Video({
    required this.surface,
    required this.source,
    this.sourceBytes,
    this.kind = EditSourceKind.video,
  }) : assert(
         kind == EditSourceKind.video || kind == EditSourceKind.animation,
         'A still has no surface.',
       );

  /// The video as it plays.
  final VideoSurface surface;

  /// The file, as a transcoder reads it.
  final SourceVideo source;

  /// The file's size, when it is known.
  final int? sourceBytes;

  @override
  final EditSourceKind kind;
}
