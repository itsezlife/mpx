import 'package:flutter/foundation.dart';
import 'package:mpx_player/src/shared/playback_item.dart';

/// Finds what the system's controls say about an item: the host's, since an
/// item has no title and no cover.
///
/// It answers at once with what it has, and notifies when it has more: a title
/// first, the cover once it is loaded, be it from a `PlaybackCoverResolver`. It
/// is listened to only while the item is shown.
typedef NowPlayingLookup =
    ValueListenable<NowPlayingDetails> Function(PlaybackItem item);

/// What the system's controls say about an item. Every text is the host's, in
/// its user's language, "unknown title" included.
@immutable
final class NowPlayingDetails {
  /// Creates details.
  const NowPlayingDetails({
    required this.title,
    this.performer,
    this.album,
    this.cover,
  });

  /// The first line: a song's title, who recorded a voice.
  final String title;

  /// The second line: a song's performer, what kind of recording it is.
  final String? performer;

  /// The album of a song.
  final String? album;

  /// The picture; null for none, and the surface shows its system's stand-in.
  final NowPlayingCover? cover;

  @override
  bool operator ==(Object other) =>
      other is NowPlayingDetails &&
      other.title == title &&
      other.performer == performer &&
      other.album == album &&
      other.cover == cover;

  @override
  int get hashCode => Object.hash(title, performer, album, cover);

  @override
  String toString() => 'NowPlayingDetails($title, $performer, $album, $cover)';
}

/// The picture beside the title. A side of 640 pixels is enough everywhere.
@immutable
sealed class NowPlayingCover {
  const NowPlayingCover();

  /// The image file at [path] on this device; not in a browser.
  const factory NowPlayingCover.file(String path) = NowPlayingCover$File;

  /// The encoded image [bytes] of type [mimeType]. Two covers are equal when
  /// they have the same list, so keep it.
  const factory NowPlayingCover.bytes(
    Uint8List bytes, {
    required String mimeType,
  }) = NowPlayingCover$Bytes;

  /// The image the system fetches from [uri] by itself.
  const factory NowPlayingCover.uri(Uri uri) = NowPlayingCover$Uri;

  Object get _value => switch (this) {
    NowPlayingCover$File(:final path) => path,
    NowPlayingCover$Bytes(:final bytes) => bytes,
    NowPlayingCover$Uri(:final uri) => uri,
  };

  @override
  bool operator ==(Object other) =>
      other is NowPlayingCover &&
      other.runtimeType == runtimeType &&
      other._value == _value;

  @override
  int get hashCode => Object.hash(runtimeType, _value);
}

/// See [NowPlayingCover.file].
final class NowPlayingCover$File extends NowPlayingCover {
  /// Creates the cover.
  const NowPlayingCover$File(this.path);

  /// Where the file is.
  final String path;

  @override
  String toString() => 'NowPlayingCover.file($path)';
}

/// See [NowPlayingCover.bytes].
final class NowPlayingCover$Bytes extends NowPlayingCover {
  /// Creates the cover.
  const NowPlayingCover$Bytes(this.bytes, {required this.mimeType});

  /// The encoded image.
  final Uint8List bytes;

  /// Its type.
  final String mimeType;

  @override
  String toString() =>
      'NowPlayingCover.bytes(${bytes.lengthInBytes}, $mimeType)';
}

/// See [NowPlayingCover.uri].
final class NowPlayingCover$Uri extends NowPlayingCover {
  /// Creates the cover.
  const NowPlayingCover$Uri(this.uri);

  /// Where the image is.
  final Uri uri;

  @override
  String toString() => 'NowPlayingCover.uri($uri)';
}
