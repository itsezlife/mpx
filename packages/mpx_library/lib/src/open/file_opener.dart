import 'package:mpx_core/mpx_core.dart';

/// How an open (or a reveal) of a file with the system ended.
enum FileOpenResult {
  /// The system took it: an app or a preview shows the file, or the file
  /// manager shows where it is.
  opened,

  /// No app on the device opens this type.
  noHandler,

  /// No file is at the path.
  missing,

  /// The platform cannot do it here: no adapter, a reveal on a platform
  /// without a file manager, or a platform failure none of the others names.
  unavailable,
}

/// Opens a local file with what the system has for it, and shows a file
/// where it is.
///
/// Implementations: `PlatformFileOpener`, and `FakeFileOpener` in
/// `testing.dart`.
///
/// | Platform | [open] | [reveal] |
/// | --- | --- | --- |
/// | Android | the app the system picks for the type (`ACTION_VIEW`), through the plugin's file provider | unavailable |
/// | iOS | a Quick Look preview over the app; its share button offers the other apps and the Files app | unavailable |
/// | macOS | the type's default app | selected in the Finder |
/// | Windows | the type's default app, or the system's "open with" when there is none | selected in Explorer |
/// | Linux | `xdg-open` | selected in the file manager, else its folder opened |
/// | Web | unavailable: a browser opens no local file (a host downloads it instead) | unavailable |
///
/// Before it opens, the file is copied under [open]'s `name` where the
/// file's own name differs (a cache file has none the user knows, often no
/// extension, and the system picks the app by it); a copy of the same source
/// is reused, and old copies are removed.
///
/// The opener knows no rights: a caller that has some decides before it
/// calls. Each call reports one `FileOpenOp` event.
abstract interface class FileOpener {
  /// Whether [reveal] can show a file on this platform.
  bool get canReveal;

  /// Opens the file at [path], a [mimeType] file the user knows as [name].
  Future<FileOpenResult> open(
    String path, {
    required String name,
    required String mimeType,
  });

  /// Shows the file at [path] selected in the system's file manager;
  /// [FileOpenResult.unavailable] where [canReveal] is false.
  Future<FileOpenResult> reveal(String path);
}

/// The diagnostics operations of a `FileOpener`, category `open`.
///
/// No field carries user content: no path and no name; a MIME type goes by
/// its top-level type only (`image`, `video` or `other`), and a platform
/// error by its code.
enum FileOpenOp implements DiagnosticOp {
  /// The system took a file (debug; `platform`, `mime`).
  opened,

  /// An open did not happen (warning; `platform`, `mime`, `result`:
  /// `noHandler`, `missing` or `unavailable`, and the platform's `code`
  /// when it gave one).
  openFailed,

  /// The file manager shows a file (debug; `platform`).
  revealed,

  /// A reveal did not happen (warning; `platform`, `result`, `code`).
  revealFailed;

  @override
  String get category => 'open';

  /// Reports [result] of an open (a reveal without [mimeType] when
  /// [reveal]) on [platform], and answers it.
  static FileOpenResult report(
    FileOpenResult result, {
    required String platform,
    required bool reveal,
    String? mimeType,
    String? code,
  }) {
    final opened = result == FileOpenResult.opened;
    MpxDiagnostics.current.emit(
      opened ? MpxEventLevel.debug : MpxEventLevel.warning,
      switch ((reveal, opened)) {
        (false, true) => FileOpenOp.opened,
        (false, false) => FileOpenOp.openFailed,
        (true, true) => FileOpenOp.revealed,
        (true, false) => FileOpenOp.revealFailed,
      },
      fields: () => {
        'platform': MpxEvent.clip(platform),
        if (mimeType != null) 'mime': _topType(mimeType),
        if (!opened) 'result': result.name,
        if (code != null) 'code': MpxEvent.clip(code),
      },
    );
    return result;
  }

  static String _topType(String mimeType) =>
      switch (mimeType.split('/').first.trim().toLowerCase()) {
        final top && ('image' || 'video') => top,
        _ => 'other',
      };
}
