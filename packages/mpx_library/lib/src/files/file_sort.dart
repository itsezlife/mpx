import 'package:mpx_library/src/files/file_entry.dart';
import 'package:mpx_library/src/intake/file_intake.dart';

/// The order of files in a list.
enum FileSort {
  /// By name, ignoring case.
  name,

  /// By modification time, the newest first; files without one last. Files
  /// of the same time go by name.
  date;

  /// Compares two files in this order.
  int compare(IntakeFile a, IntakeFile b) => switch (this) {
    name => _byName(a.name, b.name),
    date => switch ((a.modified, b.modified)) {
      (final x?, final y?) when !x.isAtSameMomentAs(y) => y.compareTo(x),
      (_?, null) => -1,
      (null, _?) => 1,
      _ => _byName(a.name, b.name),
    },
  };

  /// [files] in this order, as a new list.
  List<IntakeFile> sorted(Iterable<IntakeFile> files) =>
      files.toList()..sort(compare);

  /// The [entries] as a level shows them: hidden ones (a name that starts
  /// with a dot) left out, folders first and always by name, then files in
  /// this order.
  List<FileEntry> arrange(Iterable<FileEntry> entries) {
    final folders = <FileEntry$Folder>[];
    final files = <IntakeFile>[];
    for (final entry in entries) {
      if (entry.name.startsWith('.')) continue;
      switch (entry) {
        case final FileEntry$Folder folder:
          folders.add(folder);
        case FileEntry$File(:final file):
          files.add(file);
      }
    }
    folders.sort((a, b) => _byName(a.name, b.name));
    return [...folders, for (final file in sorted(files)) FileEntry.file(file)];
  }

  static int _byName(String a, String b) =>
      switch (a.toLowerCase().compareTo(b.toLowerCase())) {
        0 => a.compareTo(b),
        final order => order,
      };
}
