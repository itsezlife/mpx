import 'dart:js_interop';
import 'dart:typed_data';

/// The bytes behind the URL [path], or null when they are more than [largest]
/// or cannot be had.
Future<Uint8List?> $readFile(String path, {required int largest}) async {
  final response = await _fetch(path.toJS).toDart;
  if (!response.ok) return null;
  final blob = await response.blob().toDart;
  if (blob.size > largest) return null;
  return (await blob.arrayBuffer().toDart).toDart.asUint8List();
}

@JS('fetch')
external JSPromise<_Response> _fetch(JSString url);

extension type _Response._(JSObject _) implements JSObject {
  external bool get ok;
  external JSPromise<_Blob> blob();
}

extension type _Blob._(JSObject _) implements JSObject {
  external int get size;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}
