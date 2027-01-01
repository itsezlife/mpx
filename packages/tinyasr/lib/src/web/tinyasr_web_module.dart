import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:tinyasr/src/library/tinyasr_exception.dart';
import 'package:tinyasr/src/web/tinyasr_web_build.dart';
import 'package:tinyasr/src/web/tinyasr_web_files.dart';

/// The browser's `WebAssembly`.
@JS()
extension type WebAssembly._(JSObject _) implements JSObject {
  /// Whether [bytes] are a module this browser can run.
  external static bool validate(JSUint8Array bytes);

  /// Compiles a module.
  external static JSPromise<WasmModule> compile(JSArrayBuffer bytes);

  /// Compiles a module as it arrives, which a browser also keeps compiled.
  external static JSPromise<WasmModule> compileStreaming(JSObject response);

  /// Makes an instance of [module].
  external static JSPromise<WasmInstance> instantiate(
    WasmModule module,
    JSObject imports,
  );
}

/// A compiled module, which may be sent to another worker.
extension type WasmModule._(JSObject _) implements JSObject {}

/// A module with its memory.
extension type WasmInstance._(JSObject _) implements JSObject {
  /// What it gives.
  external JSObject get exports;
}

/// The memory of a module.
@JS('WebAssembly.Memory')
extension type WasmMemory._(JSObject _) implements JSObject {
  /// Makes one.
  external factory WasmMemory(WasmMemoryLimits limits);

  /// The bytes: another object each time the memory has grown.
  external JSObject get buffer;
}

/// The limits of a memory, in pages of 64 KB.
extension type WasmMemoryLimits._(JSObject _) implements JSObject {
  /// Creates the limits.
  external factory WasmMemoryLimits({int initial, int maximum, bool shared});
}

/// Bytes of the browser's, which Dart does not take over.
@JS('Uint8Array')
extension type BytesJS._(JSUint8Array _) implements JSUint8Array {
  /// All of [buffer].
  external factory BytesJS(JSArrayBuffer buffer);

  /// How many there are.
  external int get length;
}

@JS('fetch')
external JSPromise<_Response> _fetch(String url);

extension type _Response._(JSObject _) implements JSObject {
  external bool get ok;
  external int get status;
  external _Headers get headers;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

extension type _Headers._(JSObject _) implements JSObject {
  external String? get(String name);
}

/// Finds and compiles the modules of this package.
abstract final class TinyasrWebModule {
  /// The smallest module with an instruction of SIMD128.
  static const List<int> _simd = [
    0, 97, 115, 109, 1, 0, 0, 0, 1, 5, 1, 96, 0, 1, 123, 3, 2, 1, 0, //
    10, 10, 1, 8, 0, 65, 0, 253, 15, 253, 98, 11,
  ];

  /// Why this browser cannot run the modules, or null when it can.
  static final String? unsupported = () {
    if (!globalContext.has('WebAssembly')) return 'no WebAssembly here';
    final probe = JSUint8Array.withLength(_simd.length);
    for (final (index, byte) in _simd.indexed) {
      probe.setProperty(index.toJS, byte.toJS);
    }
    return WebAssembly.validate(probe)
        ? null
        : 'the WebAssembly of this browser has no SIMD';
  }();

  /// The whole address of a file: [given], or [standard] with a mark of the
  /// version, so that a browser does not take an older one it has kept.
  static Uri url(
    Uri? given,
    String standard, {
    String version = TinyasrWebBuild.sources,
  }) => Uri.parse(
    _base,
  ).resolveUri(given ?? Uri.parse('$standard?v=${version.substring(0, 8)}'));

  /// The page's base; in a worker, which has no document, its own address.
  static String get _base {
    final document = globalContext['document'] as JSObject?;
    final base =
        document?['baseURI'] ??
        (globalContext['location']! as JSObject)['href'];
    return (base! as JSString).toDart;
  }

  /// Fetches and compiles the module at [url].
  static Future<WasmModule> compile(Uri url) async {
    try {
      final response = await _fetch('$url').toDart;
      if (!response.ok) {
        throw TinyasrException(
          TinyasrFault.library,
          '$url: the server answers ${response.status}',
        );
      }
      // Only a server that names the type may stream it.
      final type = response.headers.get('content-type') ?? '';
      return await (type.startsWith('application/wasm')
              ? WebAssembly.compileStreaming(response)
              : WebAssembly.compile(await response.arrayBuffer().toDart))
          .toDart;
    } on TinyasrException {
      rethrow;
      // Whatever a browser throws here: no network, a policy, no module.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      throw TinyasrException(TinyasrFault.library, '$url: $error');
    }
  }

  /// Reads a model at [url], most often a `blob:` address.
  static Future<BytesJS> bytes(String url, TinyasrFault fault) async {
    try {
      final response = await _fetch(url).toDart;
      if (response.ok) return BytesJS(await response.arrayBuffer().toDart);
      throw TinyasrException(fault, '$url: ${response.status}');
    } on TinyasrException {
      rethrow;
      // Whatever a browser throws here.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      throw TinyasrException(fault, '$url: $error');
    }
  }

  /// The name of a page's asset of this package.
  static String asset(String name) => 'assets/packages/tinyasr/assets/$name';

  /// Where the module with one thread is.
  static Uri oneThread(TinyasrWebFiles files) =>
      url(files.module, asset('tinyasr.wasm'));

  /// Where the module with threads is.
  static Uri threads(TinyasrWebFiles files) =>
      url(files.threads, 'tinyasr-threads.wasm');

  /// Where the worker of a thread is.
  static Uri thread(TinyasrWebFiles files) => url(
    files.thread,
    asset('tinyasr_thread.js'),
    version: TinyasrWebBuild.thread,
  );

  /// Where the worker of a recogniser is.
  static Uri worker(TinyasrWebFiles files) => url(
    files.worker,
    asset('tinyasr_worker.js'),
    version: TinyasrWebBuild.worker,
  );
}
