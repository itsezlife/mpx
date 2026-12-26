import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// What makes the device of this page vibrate, or null where the browser
/// cannot.
void Function(List<int> pattern)? $openWebVibrate() {
  if (_navigator['vibrate'].isUndefinedOrNull) return null;
  return (pattern) {
    // A browser refuses an untouched page anyway, and writes a warning.
    if (_navigator.userActivation?.hasBeenActive ?? true) {
      _navigator.vibrate([for (final length in pattern) length.toJS].toJS);
    }
  };
}

@JS('navigator')
external _Navigator get _navigator;

extension type _Navigator._(JSObject _) implements JSObject {
  external _UserActivation? get userActivation;
  external bool vibrate(JSArray<JSNumber> pattern);
}

extension type _UserActivation._(JSObject _) implements JSObject {
  external bool get hasBeenActive;
}
