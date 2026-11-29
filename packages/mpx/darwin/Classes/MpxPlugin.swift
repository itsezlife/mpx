#if os(iOS)
import Flutter
#elseif os(macOS)
import FlutterMacOS
#endif

/// Registers the native side of mpx: the device signals event channel and
/// the device memory method channel.
public class MpxPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
    let messenger = registrar.messenger()
    #else
    let messenger = registrar.messenger
    #endif
    let channel = FlutterEventChannel(name: "dev.mpx.device_signals", binaryMessenger: messenger)
    channel.setStreamHandler(DeviceSignalsStream())
    let memory = FlutterMethodChannel(name: "dev.mpx.device_memory", binaryMessenger: messenger)
    memory.setMethodCallHandler { call, result in
      guard call.method == "read" else {
        result(FlutterMethodNotImplemented)
        return
      }
      // Apple platforms grant no memory class; the physical memory is the
      // one fact they tell.
      result(["physical": NSNumber(value: ProcessInfo.processInfo.physicalMemory)])
    }
  }
}
