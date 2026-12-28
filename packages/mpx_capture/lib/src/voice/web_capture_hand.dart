import 'package:mpx_capture/src/voice/pcm_capture_hand.dart';
import 'package:mpx_capture/src/voice/web_capture_hand_vm.dart'
    if (dart.library.js_interop) 'package:mpx_capture/src/voice/web_capture_hand_js.dart'
    as environment_specific;

/// Voice capture in a page: the browser's microphone, read off the page's
/// thread by an audio worklet.
///
/// A page may record only where it is served over HTTPS or from the machine
/// itself; elsewhere access is denied.
abstract final class WebCaptureHand {
  /// Creates the hand, or answers null where there is no page.
  ///
  /// [worklet] is where the page gets `mpx_capture_worklet.js` when the host
  /// serves it from a place of its own; the package brings it as an asset of a
  /// web build. A relative one is resolved against the page's base.
  static PcmCaptureHand? create({Uri? worklet}) =>
      environment_specific.$createWebCaptureHand(worklet: worklet);
}
