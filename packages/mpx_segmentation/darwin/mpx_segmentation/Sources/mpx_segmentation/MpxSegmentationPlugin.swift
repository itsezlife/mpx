import Foundation

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

/// Native side of mpx_segmentation (the Dart `PlatformSubjectSegmenter`).
/// The model is part of the system, so nothing is fetched and the progress
/// channel stays silent; it is registered because Dart listens to it.
public class MpxSegmentationPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  /// One run at a time: each holds a mask the size of the still.
  private let queue = DispatchQueue(label: "dev.mpx.segmentation", qos: .userInitiated)
  /// Set on `queue`. A model that ran once keeps running; one that did not
  /// is tried again at the next look.
  private var ran = false

  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
      let messenger = registrar.messenger()
    #else
      let messenger = registrar.messenger
    #endif
    let plugin = MpxSegmentationPlugin()
    registrar.addMethodCallDelegate(
      plugin,
      channel: FlutterMethodChannel(
        name: "dev.mpx.segmentation/methods", binaryMessenger: messenger))
    FlutterEventChannel(name: "dev.mpx.segmentation/progress", binaryMessenger: messenger)
      .setStreamHandler(plugin)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "prepare": prepare(result)
    case "segment": segment(call.arguments as? [String: Any] ?? [:], result)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func prepare(_ result: @escaping FlutterResult) {
    guard #available(iOS 17.0, macOS 14.0, *) else { return result("unavailable") }
    queue.async {
      if !self.ran { self.ran = ForegroundInstances.canRun() }
      let answer = self.ran ? "available" : "unavailable"
      DispatchQueue.main.async { result(answer) }
    }
  }

  private func segment(_ arguments: [String: Any], _ result: @escaping FlutterResult) {
    guard #available(iOS 17.0, macOS 14.0, *) else {
      return result(FlutterError(code: "unavailable", message: nil, details: nil))
    }
    guard let width = arguments["width"] as? Int, let height = arguments["height"] as? Int,
      let rgba = arguments["rgba"] as? FlutterStandardTypedData
    else {
      return result(FlutterError(code: "failed", message: "segment: missing pixels", details: nil))
    }
    queue.async {
      let answer: Any
      do {
        answer = try ForegroundInstances.find(rgba: rgba.data, width: width, height: height)
          .map { subject in
            [
              "left": subject.left,
              "top": subject.top,
              "width": subject.width,
              "height": subject.height,
              "coverage": FlutterStandardTypedData(bytes: subject.coverage),
            ] as [String: Any]
          }
      } catch {
        answer = FlutterError(code: "failed", message: "\(error)", details: nil)
      }
      DispatchQueue.main.async { result(answer) }
    }
  }

  public func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? { nil }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? { nil }
}
