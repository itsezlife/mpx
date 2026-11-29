import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mpx_library/src/open/file_opener.dart';
import 'package:mpx_library/src/platform/desktop_save_writer.dart'
    show DesktopPlatform;

/// Runs [executable] with [arguments] and answers its exit code.
typedef DesktopCommandRunner =
    Future<int> Function(String executable, List<String> arguments);

/// The [FileOpener] of Windows and Linux: the system's own commands, started
/// from Dart.
///
/// | | Windows | Linux |
/// | --- | --- | --- |
/// | open | `explorer.exe <file>`: the type's default app, or the system's "open with" | `xdg-open <file>` (exit 2: missing; 3 or 4: no app) |
/// | reveal | `explorer.exe /select,<file>` | the file manager's `ShowItems` over D-Bus, else `xdg-open <folder>` |
///
/// Explorer's exit code says nothing about the open (it is 1 on success), so
/// a Windows open that starts is [FileOpenResult.opened].
final class DesktopFileOpener implements FileOpener {
  /// The opener of [platform]; a test passes the [temp] folder its named
  /// copies go into and the [run] that stands in for the commands.
  DesktopFileOpener(
    this.platform, {
    @visibleForTesting Directory? temp,
    @visibleForTesting DesktopCommandRunner? run,
  }) : _temp =
           temp ?? Directory('${Directory.systemTemp.path}/mpx_library_open'),
       _run = run ?? _runProcess;

  /// The desktop whose commands this starts.
  final DesktopPlatform platform;

  final Directory _temp;
  final DesktopCommandRunner _run;

  static const Duration _copiesKept = Duration(days: 1);

  static Future<int> _runProcess(String executable, List<String> arguments) =>
      Process.run(executable, arguments).then((result) => result.exitCode);

  @override
  bool get canReveal => true;

  @override
  Future<FileOpenResult> open(
    String path, {
    required String name,
    required String mimeType,
  }) async {
    final file = File(path);
    if (!file.existsSync()) return _report(FileOpenResult.missing, mimeType);
    final String target;
    try {
      target = _namedCopy(file, name);
    } on FileSystemException catch (error) {
      return _report(
        FileOpenResult.unavailable,
        mimeType,
        code: 'os${error.osError?.errorCode}',
      );
    }
    return switch (platform) {
      DesktopPlatform.windows => _command(
        'explorer.exe',
        [target],
        mimeType,
        (_) => FileOpenResult.opened,
      ),
      DesktopPlatform.linux || DesktopPlatform.macos => _command(
        'xdg-open',
        [target],
        mimeType,
        (code) => switch (code) {
          0 => FileOpenResult.opened,
          2 => FileOpenResult.missing,
          3 || 4 => FileOpenResult.noHandler,
          _ => FileOpenResult.unavailable,
        },
      ),
    };
  }

  @override
  Future<FileOpenResult> reveal(String path) async {
    final file = File(path);
    if (!file.existsSync()) return _report(FileOpenResult.missing, null);
    switch (platform) {
      case DesktopPlatform.windows:
        return _command(
          'explorer.exe',
          ['/select,${file.path}'],
          null,
          (_) => FileOpenResult.opened,
        );
      case DesktopPlatform.linux || DesktopPlatform.macos:
        final shown = await _exitOf('dbus-send', [
          '--session',
          '--dest=org.freedesktop.FileManager1',
          '--type=method_call',
          '/org/freedesktop/FileManager1',
          'org.freedesktop.FileManager1.ShowItems',
          'array:string:${file.uri}',
          'string:',
        ]);
        if (shown == 0) return _report(FileOpenResult.opened, null);
        // No file manager on the bus: its folder, without the selection.
        return _command(
          'xdg-open',
          [file.parent.path],
          null,
          (code) =>
              code == 0 ? FileOpenResult.opened : FileOpenResult.unavailable,
        );
    }
  }

  // The file under [name], in a folder of its own per source (path, size
  // and time), so a second open of the same file reuses its copy; a file
  // already called [name] is opened in place.
  String _namedCopy(File file, String name) {
    final base = _safeName(name);
    final own = file.uri.pathSegments.lastOrNull;
    if (base == null || base == own) return file.path;
    _sweep();
    final stat = file.statSync();
    final folder = Directory(
      '${_temp.path}/${file.path.hashCode.toUnsigned(32)}-'
      '${stat.size}-${stat.modified.millisecondsSinceEpoch}',
    )..createSync(recursive: true);
    final target = File('${folder.path}${Platform.pathSeparator}$base');
    if (!target.existsSync() || target.lengthSync() != stat.size) {
      file.copySync(target.path);
    }
    return target.path;
  }

  void _sweep() {
    if (!_temp.existsSync()) return;
    final old = DateTime.now().subtract(_copiesKept);
    for (final entry in _temp.listSync()) {
      try {
        if (entry.statSync().modified.isBefore(old)) {
          entry.deleteSync(recursive: true);
        }
      } on FileSystemException {
        // In use (an app still has it open): the next open tries again.
      }
    }
  }

  // [name] without folders, or null when nothing is left of it.
  static String? _safeName(String name) {
    final base = name.split(RegExp(r'[/\\]')).last.trim();
    return base.isEmpty || base == '.' || base == '..' ? null : base;
  }

  Future<int?> _exitOf(String executable, List<String> arguments) async {
    try {
      return await _run(executable, arguments);
    } on ProcessException {
      return null;
    }
  }

  Future<FileOpenResult> _command(
    String executable,
    List<String> arguments,
    String? mimeType,
    FileOpenResult Function(int code) resultOf,
  ) async => switch (await _exitOf(executable, arguments)) {
    final code? => _report(
      resultOf(code),
      mimeType,
      code: code == 0 ? null : 'exit$code',
    ),
    null => _report(FileOpenResult.unavailable, mimeType, code: 'noCommand'),
  };

  FileOpenResult _report(
    FileOpenResult result,
    String? mimeType, {
    String? code,
  }) => FileOpenOp.report(
    result,
    platform: platform.name,
    reveal: mimeType == null,
    mimeType: mimeType,
    code: result == FileOpenResult.opened ? null : code,
  );
}
