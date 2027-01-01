import 'dart:io';

import 'prebuilt_download.dart';
import 'prebuilt_manifest.dart';
import 'web_threads.dart';

/// `dart run tinyasr:web_threads <folder>`: puts the module with threads into
/// a folder the host serves.
final class WebThreadsCommand {
  /// Creates the command over the manifest file [manifest], writing to [out].
  /// [urlOf] is where an artifact is fetched from; a test gives its own.
  const WebThreadsCommand({
    required this.manifest,
    required this.out,
    this.urlOf = _published,
  });

  /// `native/prebuilts.json` of this package.
  final File manifest;

  /// Where the outcome is told.
  final StringSink out;

  /// Where an artifact of the manifest is hosted, null when nowhere.
  final Uri? Function(PrebuiltManifest manifest, PrebuiltArtifact artifact)
  urlOf;

  static Uri? _published(
    PrebuiltManifest manifest,
    PrebuiltArtifact artifact,
  ) => manifest.urlOf(artifact);

  /// Runs with [args]; returns the exit code: 0 written, 1 not (the reason is
  /// told), 64 usage.
  Future<int> run(List<String> args) async {
    if (args.length != 1 || args.single.startsWith('-')) {
      out.writeln(
        'usage: dart run tinyasr:web_threads <folder>\n'
        '  writes ${WebThreads.fileName} there, such as web/',
      );
      return 64;
    }
    final parsed = manifest.existsSync()
        ? PrebuiltManifest.parse(manifest.readAsStringSync())
        : null;
    final artifact = parsed?.artifactFor(WebThreads.key);
    final url = artifact == null ? null : urlOf(parsed!, artifact);
    if (artifact == null || url == null) {
      out.writeln(
        'No module with threads is published for this version. Build it with '
        'native/tool/build_web.sh.',
      );
      return 1;
    }
    final work = Directory.systemTemp.createTempSync('tinyasr_web_threads');
    try {
      final fetched = await fetchPrebuilt(
        artifact: artifact,
        url: url,
        cacheDir: work,
        problemOf: WebThreads.problem,
      );
      switch (fetched) {
        case PrebuiltReady(:final file):
          final folder = Directory(args.single)..createSync(recursive: true);
          final copy = file.copySync('${folder.path}/${WebThreads.fileName}');
          out.writeln('wrote ${copy.path}');
          return 0;
        case PrebuiltUnavailable(:final reason):
          out.writeln(reason);
          return 1;
      }
    } finally {
      work.deleteSync(recursive: true);
    }
  }
}
