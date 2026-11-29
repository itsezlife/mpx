import 'package:mpx_library/src/open/file_opener.dart';

/// The opener of a platform without one (the web, an unknown desktop): every
/// call answers [FileOpenResult.unavailable] (code `noAdapter`).
final class NoAdapterFileOpener implements FileOpener {
  /// An opener reporting as [platform].
  const NoAdapterFileOpener(this.platform);

  /// The platform's name for diagnostics.
  final String platform;

  @override
  bool get canReveal => false;

  @override
  Future<FileOpenResult> open(
    String path, {
    required String name,
    required String mimeType,
  }) async => FileOpenOp.report(
    FileOpenResult.unavailable,
    platform: platform,
    reveal: false,
    mimeType: mimeType,
    code: 'noAdapter',
  );

  @override
  Future<FileOpenResult> reveal(String path) async => FileOpenOp.report(
    FileOpenResult.unavailable,
    platform: platform,
    reveal: true,
    code: 'noAdapter',
  );
}
