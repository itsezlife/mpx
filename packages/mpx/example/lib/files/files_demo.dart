import 'dart:io';

import 'package:mpx_library/mpx_library.dart';

/// What the file browser page browses: the platform's roots with a folder of
/// made-up files beside them, the device's recent files where there are any,
/// then files that stand for ones sent before.
final class FilesDemo {
  /// Joins the parts; the demo owns [source].
  const FilesDemo({
    required this.source,
    required this.intake,
    required this.recents,
  });

  /// The parts of the platform the app runs on. Nothing is asked of the user.
  static Future<FilesDemo> open() async {
    final folder = await DemoFolder.create(Directory.systemTemp);
    return FilesDemo(
      source: CombinedFileSource([
        // On Android the app's folder has its place among the device's roots;
        // iOS has none, so there it follows them as a root of the host's.
        ?PlatformFileSource.create(appFolder: folder.path),
        if (!Platform.isAndroid)
          DirectoryFileSource(
            id: const FileRootId('demo'),
            path: folder.path,
            name: 'Demo folder',
          ),
      ]),
      intake: await PlatformIntake.fileIntake(),
      recents: [
        ?PlatformRecentFiles.create(),
        DemoSentFiles(await folder.files()),
      ],
    );
  }

  final FileSource source;
  final FileIntake intake;

  /// The preferred source first.
  final List<RecentFiles> recents;

  Future<void> dispose() => source.dispose();
}

/// A folder of files of many kinds and sizes, with folders in it. The files
/// hold zeros: only their names, sizes and dates are looked at.
final class DemoFolder {
  const DemoFolder._(this.path);

  /// The demo folder in [parent], written the first time.
  static Future<DemoFolder> create(Directory parent) async {
    final root = Directory(_join(parent.path, 'mpx_demo_files'));
    if (!root.existsSync()) {
      // Written aside and renamed, so a start cut short leaves no half of it.
      final draft = await parent.createTemp('mpx_demo_files');
      await Directory(_join(draft.path, 'Empty')).create();
      for (final (index, (name, size)) in _files.indexed) {
        final file = File(_join(draft.path, name));
        await file.create(recursive: true);
        final handle = await file.open(mode: FileMode.write);
        await handle.truncate(size);
        await handle.close();
        await file.setLastModified(
          DateTime.now().subtract(Duration(days: index)),
        );
      }
      await draft.rename(root.path);
    }
    return DemoFolder._(root.path);
  }

  final String path;

  /// The files directly in the folder.
  Future<List<IntakeFile>> files() async => [
    await for (final entry in Directory(path).list())
      if (entry is File) ?await IntakeFiles.fromPath(entry.path),
  ];

  static String _join(String folder, String name) =>
      '$folder${Platform.pathSeparator}$name';

  static const List<(String, int)> _files = [
    ('Notes.txt', 1200),
    ('Отчёт за май.pdf', 482000),
    ('A long name of a contract that does not fit a line, signed.docx', 91000),
    ('Budget.xls', 36500),
    ('Slides.pptx', 7340032),
    ('Archive.zip', 25165824),
    ('Song.mp3', 4404019),
    ('Interview.mov', 131072000),
    ('Poster.psd', 18874368),
    ('Table.csv', 830),
    ('Logo.ai', 220000),
    ('README', 640),
    ('Empty file.txt', 0),
    ('Projects/Plan.pdf', 152000),
    ('Projects/2026/Figures.csv', 9200),
    ('Projects/2026/Summary.key', 2202009),
  ];
}

/// Stands for a host's list of the files the user sent before, newest first.
/// As a server's, it comes by page and in no order the reader asked for.
final class DemoSentFiles implements RecentFiles {
  /// Offers [files].
  DemoSentFiles(List<IntakeFile> files) : _files = FileSort.date.sorted(files);

  final List<IntakeFile> _files;

  @override
  RecentFilesKind get kind => RecentFilesKind.sent;

  @override
  Future<RecentFilesOutcome> page({
    required int limit,
    FileCursor? cursor,
    FileSort sort = FileSort.date,
  }) async {
    if (limit <= 0) throw ArgumentError.value(limit, 'limit', 'not > 0');
    final start = cursor == null ? 0 : int.parse(cursor.value);
    final page = _files.skip(start).take(limit).toList();
    if (page.isEmpty) return const RecentFilesOutcome.nothing();
    final end = start + page.length;
    return RecentFilesOutcome.page(
      page,
      next: end < _files.length ? FileCursor('$end') : null,
    );
  }
}
