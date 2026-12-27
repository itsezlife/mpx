import AVFoundation
import mpx_core

#if os(iOS)
  import Flutter
#elseif os(macOS)
  import FlutterMacOS
#endif

/// Native side of mpx_capture: one method channel for commands, one event
/// channel for job progress. Every job event is a map with `job` and `type`
/// (see the Dart `CaptureChannel`). Events are sent on the main thread.
public class MpxCapturePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private var eventSink: FlutterEventSink?
  private let transcoder = CaptureTranscoder()
  private let textures: FlutterTextureRegistry
  private var recorders: [Int: RoundVideoRecorder] = [:]
  // One camera session per process (ADR 0011); a new open takes it over.
  private var camera: CameraSession?
  // The voice recorder's own, apart from the camera's. One is open at a time.
  private var microphones: [Int: Microphone] = [:]

  init(textures: FlutterTextureRegistry) {
    self.textures = textures
    super.init()
    transcoder.emit = { [weak self] event in self?.emit(event) }
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
      let messenger = registrar.messenger()
      let textures = registrar.textures()
    #else
      let messenger = registrar.messenger
      let textures = registrar.textures
    #endif
    let instance = MpxCapturePlugin(textures: textures)
    let methods = FlutterMethodChannel(
      name: "dev.mpx.capture/methods", binaryMessenger: messenger)
    registrar.addMethodCallDelegate(instance, channel: methods)
    let events = FlutterEventChannel(
      name: "dev.mpx.capture/events", binaryMessenger: messenger)
    events.setStreamHandler(instance)
  }

  deinit { closeMicrophones() }

  // MARK: - Events

  public func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    eventSink = events
    return nil
  }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  private func emit(_ event: [String: Any]) {
    if Thread.isMainThread {
      eventSink?(event)
    } else {
      DispatchQueue.main.async { [weak self] in self?.eventSink?(event) }
    }
  }

  // MARK: - Methods

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "probe":
      guard let path = args["path"] as? String else {
        return result(CaptureError.failed("probe needs a path").flutter)
      }
      Task {
        do {
          let info = try await CaptureTranscoder.probe(path: path)
          DispatchQueue.main.async { result(info) }
        } catch {
          DispatchQueue.main.async { result(CaptureError.wrap(error).flutter) }
        }
      }
    case "cameraOpen", "cameraClose", "cameraCap", "cameraSwitch", "cameraFlash",
      "cameraZoomFactor", "cameraExposure", "cameraFocus", "cameraMicrophone",
      "cameraPrepareVideo", "cameraReleaseVideo",
      "cameraPause", "cameraResume", "cameraPhoto", "cameraRecordStart", "cameraRecordStop":
      onCamera(call.method, args, result: result)
    case "stillProbe":
      prepare(result) { try StillCodec.probe(path: try Self.need(args, "path")) }
    case "stillEncode":
      prepare(result) {
        try StillCodec.encode(
          path: try Self.need(args, "path"), maxSide: try Self.need(args, "maxSide"),
          quality: try Self.need(args, "quality"),
          progressive: args["progressive"] as? Bool ?? false,
          output: args["output"] as? String)
      }
    case "pixelsEncode":
      PixelCodec.handle(args, result: result)
    case "videoThumbnail":
      prepare(result) {
        try StillCodec.videoThumbnail(
          path: try Self.need(args, "path"), maxSide: try Self.need(args, "maxSide"),
          quality: try Self.need(args, "quality"))
      }
    case "compress":
      do {
        try transcoder.enqueue(CompressionRequest(args))
        result(nil)
      } catch {
        result(CaptureError.wrap(error).flutter)
      }
    case "cancel":
      if let job = args["job"] as? Int {
        transcoder.cancel(job: job)
        // The reply waits until the recording's file is deleted.
        if let recorder = recorders.removeValue(forKey: job) {
          return recorder.cancel { DispatchQueue.main.async { result(nil) } }
        }
      }
      result(nil)
    case "permissions":
      RoundVideoRecorder.requestPermissions { granted in
        DispatchQueue.main.async { result(granted) }
      }
    case "roundAsks":
      result(
        RoundVideoRecorder.asks(
          video: AVCaptureDevice.authorizationStatus(for: .video),
          audio: AVCaptureDevice.authorizationStatus(for: .audio)))
    case "roundCameras":
      DispatchQueue.global(qos: .userInitiated).async {
        let cameras = RoundVideoRecorder.cameras()
        DispatchQueue.main.async { result(cameras) }
      }
    case "voiceAccess":
      voiceAccess(request: args["request"] as? Bool ?? false, result: result)
    case "voiceDevices":
      DispatchQueue.global(qos: .userInitiated).async {
        let devices = MicrophoneDevices.all()
        DispatchQueue.main.async { result(devices) }
      }
    case "voiceOpen":
      openMicrophone(args, result: result)
    case "voiceClose":
      guard let id = args["id"] as? Int, let microphone = microphones.removeValue(forKey: id)
      else { return result(nil) }
      microphone.close { DispatchQueue.main.async { result(nil) } }
    case "roundStart":
      startRound(args, result: result)
    case "roundPause":
      recorder(args)?.pause()
      result(nil)
    case "roundResume":
      recorder(args)?.resume()
      result(nil)
    case "roundSwitchCamera":
      guard let recorder = recorder(args) else { return result(nil) }
      recorder.switchCamera { camera in DispatchQueue.main.async { result(camera) } }
    case "roundTorch":
      guard let recorder = recorder(args) else { return result(false) }
      recorder.setTorch(args["on"] as? Bool ?? false) { isOn in
        DispatchQueue.main.async { result(isOn) }
      }
    case "roundZoom":
      recorder(args)?.setZoom(
        (args["ratio"] as? NSNumber)?.doubleValue ?? 1,
        over: ((args["overMs"] as? NSNumber)?.doubleValue ?? 0) / 1000)
      result(nil)
    case "roundStop":
      recorder(args)?.stop()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Voice

  private func voiceAccess(request: Bool, result: @escaping FlutterResult) {
    guard request, AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined else {
      return result(CameraSession.microphoneAccess())
    }
    AVCaptureDevice.requestAccess(for: .audio) { _ in
      DispatchQueue.main.async { result(CameraSession.microphoneAccess()) }
    }
  }

  private func openMicrophone(_ args: [String: Any], result: @escaping FlutterResult) {
    guard let id = args["id"] as? Int else {
      return result(CaptureError.failed("voiceOpen: missing id").flutter)
    }
    let isSilent = args["silent"] as? Bool ?? false
    // The system would ask, or give silence.
    guard isSilent || AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
      return result(CaptureError.permission("no access to the microphone").flutter)
    }
    // Of an app that was restarted under us, too.
    closeMicrophones()
    let device = args["device"] as? String
    let source: () -> MicrophoneSource = {
      if isSilent { return SilentMicrophone(device: device) }
      return MicrophoneUnit(device: device)
    }
    let microphone = Microphone(
      source: source,
      tell: { [weak self] event in
        switch event {
        case .sound(let samples):
          let bytes = samples.withUnsafeBytes { Data($0) }
          self?.emit(
            ["job": id, "type": "sound", "samples": FlutterStandardTypedData(float32: bytes)])
        case .lost: self?.emit(["job": id, "type": "lost"])
        }
      })
    microphones[id] = microphone
    microphone.open { error in DispatchQueue.main.async { result(error?.flutter) } }
  }

  private func closeMicrophones() {
    microphones.values.forEach { $0.close {} }
    microphones.removeAll()
  }

  // MARK: - Camera session

  private func onCamera(_ method: String, _ args: [String: Any], result: @escaping FlutterResult) {
    let id = args["id"] as? Int ?? -1
    if method == "cameraOpen" { return openCamera(id, args, result: result) }
    if method == "cameraClose" {
      if camera?.id == id {
        camera?.close()
        camera = nil
      }
      return result(nil)
    }
    guard let session = camera, session.id == id else {
      return result(CaptureError.failed("camera session closed").flutter)
    }
    func reply(_ outcome: Result<[String: Any], Error>) {
      DispatchQueue.main.async {
        switch outcome {
        case .success(let value): result(value)
        case .failure(let error): result(CaptureError.wrap(error).flutter)
        }
      }
    }
    switch method {
    case "cameraCap":
      session.setFrameRateCap(args["fps"] as? Int)
      result(nil)
    case "cameraSwitch":
      session.switchCamera { facing in DispatchQueue.main.async { result(facing) } }
    case "cameraFlash":
      session.setFlash(args["mode"] as? String ?? "off")
      result(nil)
    case "cameraPrepareVideo", "cameraReleaseVideo":
      // The session's movie writer takes the running frames: nothing to set
      // up ahead.
      result(nil)
    case "cameraMicrophone":
      session.microphone(request: args["request"] as? Bool ?? false) { access in
        DispatchQueue.main.async { result(access) }
      }
    case "cameraZoomFactor":
      session.setZoomFactor(args["factor"] as? Double ?? 1)
      result(nil)
    case "cameraExposure":
      session.setExposure(args["value"] as? Double ?? 0)
      result(nil)
    case "cameraFocus":
      session.focusAt(x: args["x"] as? Double ?? 0.5, y: args["y"] as? Double ?? 0.5)
      result(nil)
    case "cameraPause":
      session.pause()
      result(nil)
    case "cameraResume":
      session.resume()
      result(nil)
    case "cameraPhoto":
      session.capturePhoto(
        output: args["output"] as? String ?? "",
        mirrorFront: args["mirrorFront"] as? Bool ?? false, reply)
    case "cameraRecordStart":
      session.startRecording(output: args["output"] as? String ?? "") { error in
        DispatchQueue.main.async { result(error.map { CaptureError.wrap($0).flutter }) }
      }
    case "cameraRecordStop":
      session.stopRecording(reply)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// One camera owner per process: whatever opens the camera next ends the
  /// session (it turns closed) and any round video recording (it fails as
  /// taken over, its file deleted).
  private func takeCamera() {
    if let previous = camera {
      previous.close()
      emit(["job": previous.id, "type": "camera", "state": "closed"])
    }
    camera = nil
    for (job, recorder) in recorders {
      recorder.cancel()
      emit(CaptureError.failed("camera taken over").event(job: job))
    }
    recorders.removeAll()
  }

  private func openCamera(_ id: Int, _ args: [String: Any], result: @escaping FlutterResult) {
    takeCamera()
    let audio = args["audio"] as? Bool ?? true
    CameraSession.requestAccess(audio: audio) {
      DispatchQueue.main.async {
        let session = CameraSession(
          id: id, textures: self.textures, facing: args["facing"] as? String ?? "back",
          frameRateCap: args["frameRateCap"] as? Int, audio: audio)
        session.emit = { [weak self] event in self?.emit(event) }
        self.camera = session
        session.open { opened in DispatchQueue.main.async { result(opened) } }
      }
    }
  }

  /// Media preparation runs two items at a time (ADR 0011), off the main
  /// thread; the answer goes back on the main thread.
  private let preparation: OperationQueue = {
    let queue = OperationQueue()
    queue.name = "dev.mpx.capture.prepare"
    queue.maxConcurrentOperationCount = 2
    queue.qualityOfService = .userInitiated
    return queue
  }()

  private func prepare(_ result: @escaping FlutterResult, _ work: @escaping () throws -> [String: Any]) {
    preparation.addOperation {
      let answer: Any
      do {
        answer = try work()
      } catch {
        answer = CaptureError.wrap(error).flutter
      }
      DispatchQueue.main.async { result(answer) }
    }
  }

  private static func need<T>(_ args: [String: Any], _ key: String) throws -> T {
    guard let value = args[key] as? T else { throw CaptureError.failed("missing \(key)") }
    return value
  }

  private func recorder(_ args: [String: Any]) -> RoundVideoRecorder? {
    guard let job = args["job"] as? Int else { return nil }
    return recorders[job]
  }

  private func startRound(_ args: [String: Any], result: @escaping FlutterResult) {
    let config: RoundVideoRecorder.Config
    do {
      config = try RoundVideoRecorder.Config(args)
    } catch {
      return result(CaptureError.wrap(error).flutter)
    }
    takeCamera()
    let recorder = RoundVideoRecorder(config: config, textures: textures)
    recorder.emit = { [weak self] event in self?.emit(event) }
    recorder.onFinish = { [weak self] in
      DispatchQueue.main.async { self?.recorders.removeValue(forKey: config.job) }
    }
    recorders[config.job] = recorder
    recorder.start { outcome in
      DispatchQueue.main.async {
        switch outcome {
        case .success(let info):
          result(info)
        case .failure(let error):
          result(CaptureError.wrap(error).flutter)
        }
      }
    }
  }
}

/// Errors that cross the channel; the code picks the Dart exception.
enum CaptureError: Error {
  case failed(String)
  case permission(String)
  /// A file of the edits is not there.
  case missingFile
  /// A file of the edits is not what it should be.
  case damagedFile(String)

  static func wrap(_ error: Error) -> CaptureError {
    if let error = error as? CaptureError { return error }
    if let error = error as? MpxFrameLoopError { return .damagedFile(error.message) }
    return .failed(error.localizedDescription)
  }

  var code: String {
    switch self {
    case .failed: return "failed"
    case .permission: return "permission"
    case .missingFile: return "missingFile"
    case .damagedFile: return "damagedFile"
    }
  }

  var message: String {
    switch self {
    case .failed(let message), .permission(let message), .damagedFile(let message):
      return message
    case .missingFile: return "a file of the edits is gone"
    }
  }

  var flutter: FlutterError {
    FlutterError(code: code, message: message, details: nil)
  }

  func event(job: Int) -> [String: Any] {
    ["job": job, "type": "error", "code": code, "message": message]
  }
}

/// Size of the file at `url`, or 0 when it does not exist yet.
func fileSize(_ url: URL) -> Int {
  let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
  return (attributes?[.size] as? NSNumber)?.intValue ?? 0
}
