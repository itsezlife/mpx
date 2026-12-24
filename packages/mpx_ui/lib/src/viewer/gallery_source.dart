import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// What a gallery item is, as the viewer shows it.
enum GalleryMediaKind {
  /// A still picture: zoom, no playback controls.
  photo,

  /// A video with sound and controls.
  video,

  /// A silent loop without controls.
  animation,
}

/// One item of a gallery: which media, what kind, how large.
@immutable
final class GalleryItem {
  /// Creates an item.
  const GalleryItem(
    this.key, {
    this.kind = GalleryMediaKind.photo,
    this.size,
    this.hasAudio = true,
    this.descriptor,
    this.downloadContext,
    this.standIn,
    this.poster,
    this.id,
  });

  /// Which media.
  final MediaKey key;

  /// What kind of media.
  final GalleryMediaKind kind;

  /// The media's size in pixels, when known; the viewer fits the picture by
  /// its aspect ratio, and falls back to the origin's when it is null.
  final Size? size;

  /// Whether a video has a sound track; the loop rule of some policies
  /// reads it.
  final bool hasAudio;

  /// What the host knows about the media (its preview, thumbnail, size and
  /// byte size), or null. The viewer tells the cache before a page of it
  /// attaches, so the page draws the preview and the thumbnail of media the
  /// cache has not seen.
  final MediaDescriptor? descriptor;

  /// Where the item shows, for the cache's auto-download policy: the page's
  /// tag. Null uses the policy's default.
  final AutoDownloadContext? downloadContext;

  /// A sharp still of the item (a recording's first frame) the page draws
  /// under its picture until that picture, or a player's first frame,
  /// shows: a page whose player was let go never shows black while a new
  /// one starts. Null for none (the descriptor's own thumbnail stands in).
  final MediaDescriptor? standIn;

  /// The still drawn for a video in place of its own content: for one that is
  /// shown otherwise than its file has it, such as an edited one. The player's
  /// own picture is then never shown; the viewer's `ViewerVideoHost` gives the
  /// one that moves. Null for a video as it is.
  final MediaDescriptor? poster;

  /// The host's identity of the item, unique in its gallery (a message's
  /// item id), or null. The viewer follows the item it shows by it when the
  /// gallery changes ([GallerySource.indexOf]); the media [key] cannot do
  /// that, since one picture can be in a gallery twice. Without it the
  /// viewer keeps its index, whatever item is there.
  final Object? id;

  @override
  bool operator ==(Object other) =>
      other is GalleryItem &&
      other.key == key &&
      other.kind == kind &&
      other.size == size &&
      other.hasAudio == hasAudio &&
      other.descriptor == descriptor &&
      other.downloadContext == downloadContext &&
      other.standIn == standIn &&
      other.poster == poster &&
      other.id == id;

  @override
  int get hashCode => Object.hash(
    key,
    kind,
    size,
    hasAudio,
    descriptor,
    downloadContext,
    standIn,
    poster,
    id,
  );

  @override
  String toString() => 'GalleryItem($key, ${kind.name}, $size)';
}

/// The items a viewer pages through, indexed from 0 to [count].
///
/// A host's gallery is often larger than what it holds: it loads pages both
/// ways as the viewer moves ([loadAround]) and tells its listeners when
/// items arrive or the count changes. [count] is the total the host knows,
/// for "5 of 120"; items not loaded yet answer null and show a placeholder.
///
/// ## Changes
///
/// The indexes may move: a gallery learns of items before the one shown, or
/// drops some, or starts as the item alone and learns where it stands once
/// its first page arrives (a late anchor). When its items carry ids
/// ([GalleryItem.id]), the viewer finds the item it shows again after each
/// notification through [indexOf] and moves with it, at once and without a
/// page change of the reader's. The `OriginBridge` it opened with is told
/// the new indexes. A gallery whose items carry no ids keeps its indexes.
abstract interface class GallerySource implements Listenable {
  /// How many items the gallery has.
  int get count;

  /// The item at [index], or null while it is not loaded.
  GalleryItem? itemAt(int index);

  /// Asks for the items around [index], both ways. The viewer calls it for
  /// the item it shows; a source that holds everything does nothing.
  void loadAround(int index);

  /// Where the item whose [GalleryItem.id] is [id] is now, or null when the
  /// gallery no longer has it or has not loaded it.
  int? indexOf(Object id);
}

/// A run of a gallery's items that belong together, such as the pictures of
/// one message: the viewer's thumbnail strip shows the group of the item
/// shown (`ViewerChrome.groupOf`), not the whole gallery.
@immutable
final class GalleryGroup {
  /// The [length] items from [start].
  const GalleryGroup({required this.start, required this.length})
    : assert(start >= 0, 'A group starts at an index of the gallery.'),
      assert(length > 0, 'A group has an item.');

  /// The gallery index of the group's first item.
  final int start;

  /// How many items it has.
  final int length;

  /// The index after its last item.
  int get end => start + length;

  /// Whether [index] is one of its items.
  bool contains(int index) => index >= start && index < end;

  @override
  bool operator ==(Object other) =>
      other is GalleryGroup && other.start == start && other.length == length;

  @override
  int get hashCode => Object.hash(start, length);

  @override
  String toString() => 'GalleryGroup($start, $length)';
}
