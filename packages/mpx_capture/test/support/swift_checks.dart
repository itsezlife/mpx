import 'dart:convert';
import 'dart:io';

/// The Swift side of the package on the Mac the tests run on, without an app:
/// `darwin/Tests/main.swift` compiled together with `darwin/Classes`, over the
/// core's as a library.
final class SwiftChecks {
  SwiftChecks._(this._directory);

  final Directory _directory;

  // The macOS engine of the Flutter the tests run with: the sources name the
  // channel's types.
  static final Directory _engine = Directory(
    '${File(Platform.resolvedExecutable).parent.parent.path}/'
    'darwin-x64/FlutterMacOS.xcframework/macos-arm64_x86_64',
  );

  /// Null when it can run here, else why not.
  static final String? skip = () {
    if (!Platform.isMacOS) return 'Swift is checked on a Mac';
    if (!_engine.existsSync()) return 'no macOS engine: ${_engine.path}';
    final found = Process.runSync('xcrun', ['--find', 'swiftc']);
    return found.exitCode == 0 ? null : 'no Swift compiler on this machine';
  }();

  static List<String> _sources(String classes) => [
    for (final file in Directory(classes).listSync())
      if (file.path.endsWith('.swift')) file.path,
  ];

  static Future<void> _compile(List<String> arguments) async {
    final done = await Process.run('xcrun', [
      'swiftc',
      ...['-swift-version', '5', '-suppress-warnings'],
      ...arguments,
    ]);
    if (done.exitCode != 0) throw StateError('swiftc: ${done.stderr}');
  }

  /// Compiles it, which takes some seconds.
  static Future<SwiftChecks> compile() async {
    final directory = Directory.systemTemp.createTempSync('mpx_swift_checks_');
    final path = directory.path;
    await _compile([
      ...['-emit-library', '-static', '-emit-module'],
      ...['-module-name', 'mpx_core'],
      ...['-emit-module-path', '$path/mpx_core.swiftmodule'],
      ...['-o', '$path/libmpx_core.a'],
      ..._sources('../mpx_core/darwin/Classes'),
    ]);
    await _compile([
      ...['-I', path, '-L', path, '-lmpx_core'],
      ...['-F', _engine.path, '-framework', 'FlutterMacOS'],
      ...['-Xlinker', '-rpath', '-Xlinker', _engine.path],
      ...['-o', '$path/checks'],
      ..._sources('darwin/Classes'),
      'darwin/Tests/main.swift',
    ]);
    return SwiftChecks._(directory);
  }

  /// A file of its own to write to or to hand over.
  File file(String name) => File('${_directory.path}/$name');

  /// Runs a check. Throws when something did not hold, and after a crash.
  Future<void> run(List<String> arguments) async {
    final done = await Process.run(
      '${_directory.path}/checks',
      arguments,
      stdoutEncoding: utf8,
    );
    if (done.exitCode == 0) return;
    throw StateError('${done.exitCode}: ${done.stdout}${done.stderr}');
  }

  /// Deletes what it wrote.
  void close() => _directory.deleteSync(recursive: true);
}
