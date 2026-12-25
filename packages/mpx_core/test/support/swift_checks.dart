import 'dart:convert';
import 'dart:io';

/// The Swift side of the package on the Mac the tests run on, without an app:
/// `darwin/Tests/main.swift` compiled together with `darwin/Classes`.
final class SwiftChecks {
  SwiftChecks._(this._directory);

  final Directory _directory;

  /// Null when it can run here, else why not.
  static final String? skip = () {
    if (!Platform.isMacOS) return 'Swift is checked on a Mac';
    final found = Process.runSync('xcrun', ['--find', 'swiftc']);
    return found.exitCode == 0 ? null : 'no Swift compiler on this machine';
  }();

  /// Compiles it, which takes some seconds.
  static Future<SwiftChecks> compile() async {
    final directory = Directory.systemTemp.createTempSync('mpx_swift_checks_');
    final sources = [
      for (final file in Directory('darwin/Classes').listSync())
        if (file.path.endsWith('.swift')) file.path,
      'darwin/Tests/main.swift',
    ];
    final done = await Process.run('xcrun', [
      'swiftc',
      ...['-swift-version', '5', '-suppress-warnings'],
      ...['-o', '${directory.path}/checks'],
      ...sources,
    ]);
    if (done.exitCode != 0) throw StateError('swiftc: ${done.stderr}');
    return SwiftChecks._(directory);
  }

  /// A file of its own to write to or to hand over.
  File file(String name) => File('${_directory.path}/$name');

  /// Runs a check. Gives why the code refused its input, as it should a
  /// damaged one, or null when all held. Throws when something did not hold,
  /// and after a crash.
  Future<String?> run(List<String> arguments) async {
    final done = await Process.run(
      '${_directory.path}/checks',
      arguments,
      stdoutEncoding: utf8,
    );
    final message = '${done.stdout}'.trim();
    return switch (done.exitCode) {
      0 => null,
      3 => message,
      1 => throw StateError(message),
      final code => throw StateError('it ended with $code: ${done.stderr}'),
    };
  }

  /// Deletes what it wrote.
  void close() => _directory.deleteSync(recursive: true);
}
