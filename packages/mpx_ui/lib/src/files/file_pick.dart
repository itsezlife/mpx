import 'package:flutter/foundation.dart';
import 'package:mpx_library/mpx_library.dart';

/// Something picked in a file browser, to be taken as a file: a file, or an
/// item of the media library whose original is meant, not the picture.
///
/// Two picks are equal when they are of the same thing, whatever is known
/// about it: a file by its [IntakeFile.source], an item by its id. So a file
/// found by search is the one selected in its folder.
@immutable
sealed class FilePick {
  const FilePick();

  /// A [file], from a level, the recent files, a search or the system
  /// picker.
  const factory FilePick.file(IntakeFile file) = FilePick$File;

  /// An item of the media library, picked on the gallery level.
  const factory FilePick.asset(LibraryAsset asset) = FilePick$Asset;

  /// The file's name, when it is known.
  String? get name;

  /// The size in bytes, when it is known.
  int? get size;

  /// The MIME type, by the name when the platform tells none; null when
  /// neither says.
  String? get mimeType;

  static String? _mimeOf(String? told, String? name) =>
      switch (told?.toLowerCase()) {
        null || '' || 'application/octet-stream' =>
          name == null ? null : IntakeKind.mimeOf(name),
        final mime => mime,
      };
}

/// [FilePick.file].
final class FilePick$File extends FilePick {
  /// Creates the pick.
  const FilePick$File(this.file);

  /// The file.
  final IntakeFile file;

  @override
  String get name => file.name;

  @override
  int get size => file.size;

  @override
  String? get mimeType => FilePick._mimeOf(file.mimeType, file.name);

  @override
  bool operator ==(Object other) =>
      other is FilePick$File && other.file.source == file.source;

  @override
  int get hashCode => Object.hash(FilePick$File, file.source);

  // A name is user content, and a value's string ends up in logs.
  @override
  String toString() => 'FilePick.file($size B)';
}

/// [FilePick.asset].
final class FilePick$Asset extends FilePick {
  /// Creates the pick.
  const FilePick$Asset(this.asset);

  /// The item.
  final LibraryAsset asset;

  @override
  String? get name => asset.name;

  @override
  int? get size => asset.byteSize;

  @override
  String? get mimeType =>
      FilePick._mimeOf(asset.mimeType, asset.name) ??
      switch (asset.kind) {
        LibraryAssetKind.photo => 'image/*',
        LibraryAssetKind.video => 'video/*',
      };

  @override
  bool operator ==(Object other) =>
      other is FilePick$Asset && other.asset.id == asset.id;

  @override
  int get hashCode => Object.hash(FilePick$Asset, asset.id);

  @override
  String toString() => 'FilePick.asset(${asset.id.value})';
}

/// Which files a browser lets the user pick. A file outside it still shows;
/// picking it is refused with [FileRefusal.filtered].
@immutable
sealed class FileFilter {
  const FileFilter();

  /// Any file.
  const factory FileFilter.any() = FileFilter$Any;

  /// Pictures.
  const factory FileFilter.images() = FileFilter$Images;

  /// Sound.
  const factory FileFilter.audio() = FileFilter$Audio;

  /// The files [test] answers true for.
  const factory FileFilter.where(bool Function(FilePick pick) test) =
      FileFilter$Where;

  /// Whether [pick] may be picked.
  bool takes(FilePick pick) => switch (this) {
    FileFilter$Any() => true,
    FileFilter$Images() => pick.mimeType?.startsWith('image/') ?? false,
    FileFilter$Audio() => pick.mimeType?.startsWith('audio/') ?? false,
    FileFilter$Where(:final test) => test(pick),
  };

  /// What the system picker is opened on: the filter where that picker can
  /// name it, else any file. What it returns is still filtered.
  IntakeFilter get intake => switch (this) {
    FileFilter$Images() => IntakeFilter.images,
    FileFilter$Any() ||
    FileFilter$Audio() ||
    FileFilter$Where() => IntakeFilter.allFiles,
  };
}

/// [FileFilter.any].
final class FileFilter$Any extends FileFilter {
  /// Creates the filter.
  const FileFilter$Any();
}

/// [FileFilter.images].
final class FileFilter$Images extends FileFilter {
  /// Creates the filter.
  const FileFilter$Images();
}

/// [FileFilter.audio].
final class FileFilter$Audio extends FileFilter {
  /// Creates the filter.
  const FileFilter$Audio();
}

/// [FileFilter.where].
final class FileFilter$Where extends FileFilter {
  /// Creates the filter.
  const FileFilter$Where(this.test);

  /// The host's check.
  final bool Function(FilePick pick) test;
}

/// Why a file was not picked.
///
/// The browser and the stock selection give the named reasons. A host's own
/// selection or gate that refuses for another one gives [FileRefusal.host],
/// which brings its reason back to the host as it was.
@immutable
sealed class FileRefusal {
  const FileRefusal();

  /// It cannot be read.
  const factory FileRefusal.unreadable() = FileRefusal$Unreadable;

  /// The browser's [FileFilter] leaves it out.
  const factory FileRefusal.filtered() = FileRefusal$Filtered;

  /// It holds no bytes.
  const factory FileRefusal.empty() = FileRefusal$Empty;

  /// It is larger than the selection takes.
  const factory FileRefusal.tooLarge() = FileRefusal$TooLarge;

  /// The selection holds as many as it may.
  const factory FileRefusal.cap() = FileRefusal$Cap;

  /// A [reason] of the host's.
  const factory FileRefusal.host(Object reason) = FileRefusal$Host;

  @override
  bool operator ==(Object other) =>
      other is FileRefusal && other.runtimeType == runtimeType;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// [FileRefusal.unreadable].
final class FileRefusal$Unreadable extends FileRefusal {
  /// Creates the reason.
  const FileRefusal$Unreadable();
}

/// [FileRefusal.filtered].
final class FileRefusal$Filtered extends FileRefusal {
  /// Creates the reason.
  const FileRefusal$Filtered();
}

/// [FileRefusal.empty].
final class FileRefusal$Empty extends FileRefusal {
  /// Creates the reason.
  const FileRefusal$Empty();
}

/// [FileRefusal.tooLarge].
final class FileRefusal$TooLarge extends FileRefusal {
  /// Creates the reason.
  const FileRefusal$TooLarge();
}

/// [FileRefusal.cap].
final class FileRefusal$Cap extends FileRefusal {
  /// Creates the reason.
  const FileRefusal$Cap();
}

/// [FileRefusal.host]. Two are equal when their reasons are.
final class FileRefusal$Host extends FileRefusal {
  /// Creates the reason.
  const FileRefusal$Host(this.reason);

  /// The host's own value, for the host to read back.
  final Object reason;

  @override
  bool operator ==(Object other) =>
      other is FileRefusal$Host && other.reason == reason;

  @override
  int get hashCode => Object.hash(FileRefusal$Host, reason);

  // The host's value may name the file, and a value's string ends up in logs.
  @override
  String toString() => 'FileRefusal.host(${reason.runtimeType})';
}
