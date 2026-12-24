import 'package:meta/meta.dart';

/// The id of a file root, distinct among the roots a host puts together and
/// the same between runs. It goes into diagnostics events, so it holds no
/// user content.
extension type const FileRootId(String value) {}

/// Which entry point a [FileRoot] is, so the host can name the stock ones in
/// its own strings and glyphs.
enum FileRootKind {
  /// The device's shared storage.
  deviceStorage,

  /// A removable volume: a memory card, a USB drive.
  removableStorage,

  /// The folder the host's app keeps its files in.
  appFolder,

  /// The media library, its items offered as files.
  gallery,

  /// The system file picker, for a platform with no storage to name.
  systemFiles,

  /// A root of the host's own; its [FileRoot.id] tells which one.
  host,
}

/// How the files of a [FileRoot] are reached.
@immutable
sealed class FileReach {
  const FileReach();

  /// The app lists the root's levels itself.
  const factory FileReach.walked() = FileReach$Walked;

  /// The root opens the system file picker; [location] is where it should
  /// open, a hint for a picker that takes one.
  const factory FileReach.systemPicker({Uri? location}) =
      FileReach$SystemPicker;

  /// The root's files are the media library's items.
  const factory FileReach.mediaLibrary() = FileReach$MediaLibrary;
}

/// The [FileReach] of a root whose levels are listed.
final class FileReach$Walked extends FileReach {
  /// Creates the reach.
  const FileReach$Walked();

  @override
  bool operator ==(Object other) => other is FileReach$Walked;

  @override
  int get hashCode => (FileReach$Walked).hashCode;

  @override
  String toString() => 'FileReach.walked()';
}

/// The [FileReach] of a root that opens the system file picker.
final class FileReach$SystemPicker extends FileReach {
  /// Creates the reach.
  const FileReach$SystemPicker({this.location});

  /// Where the picker should open; null for where it opens by itself.
  final Uri? location;

  @override
  bool operator ==(Object other) =>
      other is FileReach$SystemPicker && other.location == location;

  @override
  int get hashCode => Object.hash(FileReach$SystemPicker, location);

  @override
  String toString() => 'FileReach.systemPicker()';
}

/// The [FileReach] of the media library.
final class FileReach$MediaLibrary extends FileReach {
  /// Creates the reach.
  const FileReach$MediaLibrary();

  @override
  bool operator ==(Object other) => other is FileReach$MediaLibrary;

  @override
  int get hashCode => (FileReach$MediaLibrary).hashCode;

  @override
  String toString() => 'FileReach.mediaLibrary()';
}

/// Whether a root opens now.
///
/// A [FileReach$SystemPicker] or [FileReach$MediaLibrary] root is
/// [available] while it is offered: the picker needs no permission, and the
/// media library has an access of its own.
enum FileRootAccess {
  /// It opens.
  available,

  /// The user was not asked yet; `FileSource.requestAccess` asks.
  needsGrant,

  /// The user refused; only the system settings change it.
  denied,

  /// It is not there: a removed volume, a deleted folder.
  gone,
}

/// An entry point of a `FileSource`: a storage, a folder, the gallery or the
/// system picker.
@immutable
final class FileRoot {
  /// Describes a root.
  const FileRoot({
    required this.id,
    required this.kind,
    required this.reach,
    this.name,
  });

  /// The root's id.
  final FileRootId id;

  /// Which entry point it is.
  final FileRootKind kind;

  /// How its files are reached.
  final FileReach reach;

  /// The name the system or the host gave it (a volume's label); null when
  /// the [kind] names it.
  final String? name;

  @override
  bool operator ==(Object other) =>
      other is FileRoot &&
      other.id == id &&
      other.kind == kind &&
      other.reach == reach &&
      other.name == name;

  @override
  int get hashCode => Object.hash(id, kind, reach, name);

  @override
  String toString() => 'FileRoot(${id.value}, ${kind.name}, $reach)';
}
