import 'package:flutter/services.dart';
import 'package:mpx_library/src/files/files_op.dart';
import 'package:mpx_library/src/platform/android_storage_wire.dart';

/// Asks the plugin for the device's storage.
final class AndroidStorageReader {
  /// Creates the reader over the plugin's [methods] channel.
  const AndroidStorageReader(this.methods);

  /// The plugin's method channel.
  final MethodChannel methods;

  /// The storage as it is now; null, and reported, when the plugin does not
  /// tell it.
  Future<AndroidStorage?> read() async {
    try {
      final map = await methods.invokeMethod<Map<Object?, Object?>>('storage');
      if (map != null) return const AndroidStorageCodec().decode(map);
      FilesOp.reportRootsFailure('noAnswer');
    } on Exception catch (error, stackTrace) {
      FilesOp.reportRootsFailure(
        codeOf(error),
        error: error,
        stackTrace: stackTrace,
      );
    }
    return null;
  }

  /// The short code of a channel [error], whose message can hold a path.
  static String codeOf(Object error) => switch (error) {
    PlatformException(:final code) => code,
    MissingPluginException() => 'noPlugin',
    FormatException() => 'badAnswer',
    _ => 'failed',
  };
}
