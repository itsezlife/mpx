import 'dart:typed_data';

/// The WebAssembly module with threads, a file of the same release as the
/// native libraries.
///
/// No hook runs in a web build, and only a page the host isolates can use the
/// module, so it is not an asset of every app: a host that wants it fetches it
/// with `dart run tinyasr:web_threads`.
abstract final class WebThreads {
  /// Its key in the manifest.
  static const key = 'web-threads';

  /// Its name where a host serves it.
  static const fileName = 'tinyasr-threads.wasm';

  /// What is wrong with [module], or null when it is WebAssembly.
  static String? problem(Uint8List module) =>
      module.length >= 8 &&
          ByteData.sublistView(module).getUint32(0, Endian.little) == 0x6d736100
      ? null
      : 'the file is not a WebAssembly module';
}
