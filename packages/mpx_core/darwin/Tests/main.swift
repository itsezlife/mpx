// What the tests in Dart run of the Swift side, on a Mac, without an app:
// `test/support/swift_checks.dart` compiles it together with Classes.
import AVFoundation
import Foundation

struct Failed: Error { let message: String }

func expect(_ holds: Bool, _ message: @autoclosure () -> String) throws {
  if !holds { throw Failed(message: message()) }
}

func number(_ text: String) throws -> Double {
  guard let value = Double(text) else { throw Failed(message: "not a number: \(text)") }
  return value
}

/// Holds the timing to the table of cases, `<folder>/cases.csv`.
func timing(_ folder: String) throws {
  let lines = try String(contentsOfFile: "\(folder)/cases.csv", encoding: .utf8)
    .split(separator: "\n").dropFirst()
  try expect(lines.count > 100, "\(lines.count) cases")
  for line in lines {
    let cells = line.split(separator: ",").map { Int64($0)! }
    let timing = MpxFrameLoopTiming(period: cells[0], frameRate: cells[1])
    let frame = timing.frame(at: max(0, cells[3] - cells[2]))
    try expect(frame == cells[4], "\(line): \(frame)")
  }
}

/// Writes the pixels of every frame of the loop at `path` one after another.
func unpack(_ path: String, into output: String) throws {
  let file = try MpxFrameLoopFile(path: path)
  let pixels = UnsafeMutablePointer<UInt8>.allocate(capacity: file.bytesPerFrame + 1)
  defer { pixels.deallocate() }
  var all = Data()
  for index in 0..<file.timing.count {
    try file.read(index, into: pixels)
    all.append(pixels, count: file.bytesPerFrame)
  }
  try all.write(to: URL(fileURLWithPath: output))
}

/// Draws one frame of a still with pictures over it into a file of RGBA.
func draw(_ arguments: [String]) throws {
  var rest = arguments[...]
  func next() -> String { rest.removeFirst() }
  let output = next()
  let width = Int(try number(next())), height = Int(try number(next()))
  let still = try MpxVideoStill(path: next())
  let numbers = try (0..<6).map { _ in CGFloat(try number(next())) }
  let toUpright = CGAffineTransform(
    a: numbers[0], b: numbers[1], c: numbers[2], d: numbers[3], tx: numbers[4], ty: numbers[5])
  let below = next(), above = next()
  let time = Int64(try number(next())), start = Int64(try number(next()))
  var moving: [MpxVideoMovingOverlay] = []
  while !rest.isEmpty {
    let path = next()
    let place = try (0..<5).map { _ in CGFloat(try number(next())) }
    moving.append(
      try MpxVideoMovingOverlay(
        path: path,
        placement: MpxVideoPlacement(
          center: CGPoint(x: place[0], y: place[1]),
          size: CGSize(width: place[2], height: place[3]), angle: place[4],
          mirrored: next() == "true")))
  }
  let drawing = try MpxVideoDrawing(
    map: MpxVideoFrameMap(
      of: still.track, outputToUpright: toUpright,
      pixelStep: hypot(toUpright.a, toUpright.b)),
    overlay: below == "-" ? nil : below, moving: moving, above: above == "-" ? nil : above,
    start: CMTime(value: start, timescale: 1_000_000))

  var buffer: CVPixelBuffer?
  CVPixelBufferCreate(
    nil, width, height, kCVPixelFormatType_32BGRA,
    [kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &buffer)
  guard let buffer else { throw Failed(message: "no buffer") }
  try still.draw(drawing, at: CMTime(value: time, timescale: 1_000_000), into: buffer)

  CVPixelBufferLockBaseAddress(buffer, .readOnly)
  defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
  let rows = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
  let stride = CVPixelBufferGetBytesPerRow(buffer)
  var pixels = Data(capacity: width * height * 4)
  for y in 0..<height {
    for x in 0..<width {
      let at = rows + y * stride + x * 4
      pixels.append(contentsOf: [at[2], at[1], at[0], at[3]])
    }
  }
  try pixels.write(to: URL(fileURLWithPath: output))
}

/// Writes a video of a second at `url`: 25 frames as bright all over as the
/// frame's number and 100, the first of them at `first` milliseconds.
func write(_ url: URL, first: Int64) throws {
  let size = 64
  let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
  let input = AVAssetWriterInput(
    mediaType: .video,
    outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size, AVVideoHeightKey: size,
    ])
  let adaptor = AVAssetWriterInputPixelBufferAdaptor(
    assetWriterInput: input,
    sourcePixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferWidthKey as String: size, kCVPixelBufferHeightKey as String: size,
    ])
  writer.add(input)
  writer.startWriting()
  writer.startSession(atSourceTime: .zero)
  for number in 0..<25 {
    while !input.isReadyForMoreMediaData { usleep(1000) }
    var buffer: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
    CVPixelBufferLockBaseAddress(buffer!, [])
    memset(
      CVPixelBufferGetBaseAddress(buffer!), Int32(100 + number),
      CVPixelBufferGetDataSize(buffer!))
    CVPixelBufferUnlockBaseAddress(buffer!, [])
    let time = CMTime(value: first + Int64(number) * 40, timescale: 1000)
    adaptor.append(buffer!, withPresentationTime: time)
  }
  input.markAsFinished()
  let done = DispatchSemaphore(value: 0)
  writer.finishWriting { done.signal() }
  done.wait()
  try expect(writer.status == .completed, "no video: \(String(describing: writer.error))")
}

/// The green of the middle pixel.
func brightness(of buffer: CVPixelBuffer) -> Int {
  CVPixelBufferLockBaseAddress(buffer, .readOnly)
  defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
  let rows = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
  let y = CVPixelBufferGetHeight(buffer) / 2, x = CVPixelBufferGetWidth(buffer) / 2
  return Int(rows[y * CVPixelBufferGetBytesPerRow(buffer) + x * 4 + 1])
}

func composition(over track: AVAssetTrack, maxFrameRate: Float) throws -> AVVideoComposition {
  let shape = MpxVideoTrack(track)
  return try MpxVideoCompositor.composition(
    over: shape, drawing: MpxVideoDrawing(map: MpxVideoFrameMap(of: shape)),
    size: shape.uprightSize, maxFrameRate: maxFrameRate)
}

/// Reads a video whose picture begins at `first` milliseconds through the
/// compositor, from `start` on: black until then and not after.
func lead(first: Int64, start: Int64, maxFrameRate: Float, in folder: String) throws {
  let url = URL(fileURLWithPath: "\(folder)/lead_\(first)_\(start)_\(maxFrameRate).mp4")
  try write(url, first: first)
  let asset = AVURLAsset(url: url)
  let track = asset.tracks(withMediaType: .video)[0]
  let reader = try AVAssetReader(asset: asset)
  reader.timeRange = CMTimeRange(
    start: CMTime(value: start, timescale: 1000), end: .positiveInfinity)
  let output = AVAssetReaderVideoCompositionOutput(
    videoTracks: [track],
    videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
  output.videoComposition = try composition(over: track, maxFrameRate: maxFrameRate)
  reader.add(output)
  reader.startReading()
  var count = 0
  while let sample = output.copyNextSampleBuffer() {
    let time = CMSampleBufferGetPresentationTimeStamp(sample)
    let shown = brightness(of: CMSampleBufferGetImageBuffer(sample)!)
    let isBlack = time < CMTime(value: first, timescale: 1000)
    if count == 0 {
      try expect(time.seconds * 1000 <= Double(start) + 0.5, "begins at \(time.seconds)")
    }
    try expect(isBlack ? shown == 0 : shown > 80, "\(shown) at \(time.seconds)")
    count += 1
  }
  try expect(reader.status == .completed, "stopped: \(String(describing: reader.error))")
  try expect(count > 10, "\(count) frames")
}

/// The frame at any time of such a video, cut to begin at `cut` milliseconds of
/// it, is the one a reader gives there.
func frame(first: Int64, cut: Int64, in folder: String) throws {
  let url = URL(fileURLWithPath: "\(folder)/frame_\(first)_\(cut).mp4")
  try write(url, first: first)
  let whole = AVURLAsset(url: url)
  let short = URL(fileURLWithPath: "\(folder)/frame_\(first)_\(cut)_cut.mp4")
  let export = AVAssetExportSession(asset: whole, presetName: AVAssetExportPresetPassthrough)!
  export.outputURL = short
  export.outputFileType = .mp4
  export.timeRange = CMTimeRange(start: CMTime(value: cut, timescale: 1000), end: whole.duration)
  let done = DispatchSemaphore(value: 0)
  export.exportAsynchronously { done.signal() }
  done.wait()
  try expect(export.status == .completed, "not cut: \(String(describing: export.error))")
  for (asset, name) in [(whole, "whole"), (AVURLAsset(url: short), "cut")] {
    let track = asset.tracks(withMediaType: .video)[0]
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    reader.add(output)
    reader.startReading()
    var times: [CMTime] = []
    while let sample = output.copyNextSampleBuffer() {
      if CMSampleBufferGetImageBuffer(sample) == nil { continue }
      times.append(CMSampleBufferGetPresentationTimeStamp(sample))
    }
    try expect(times.count > 10, "\(name): \(times.count) frames")
    let start = track.segments.first { !$0.isEmpty }!.timeMapping.target.start
    for time in times where time >= start {
      for later: Int64 in [0, 15, 30] {
        let at = time + CMTime(value: later, timescale: 1000)
        if at >= track.timeRange.end { continue }
        let begins = MpxVideoCompositor.frameTime(at: at, in: track)
        let expected = times.last { $0 <= at }!
        try expect(
          abs((begins - expected).seconds) < 0.001,
          "\(name): at \(at.seconds) it is \(begins.seconds), not \(expected.seconds)")
      }
    }
  }
}

/// Plays such a video, and seeks back to where it has no picture yet.
func play(first: Int64, in folder: String) throws {
  let url = URL(fileURLWithPath: "\(folder)/play.mp4")
  try write(url, first: first)
  let asset = AVURLAsset(url: url)
  let item = AVPlayerItem(asset: asset)
  item.videoComposition = try composition(
    over: asset.tracks(withMediaType: .video)[0], maxFrameRate: .infinity)
  let output = AVPlayerItemVideoOutput(
    outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
  item.add(output)
  let player = AVPlayer(playerItem: item)
  player.actionAtItemEnd = .pause

  // The newest frame there is once `isDone`, or after some seconds.
  func shown(until isDone: (Int?) -> Bool) throws -> Int? {
    var newest: Int?
    let limit = Date().addingTimeInterval(10)
    while !isDone(newest), Date() < limit {
      RunLoop.main.run(until: Date().addingTimeInterval(0.01))
      try expect(item.status != .failed, "failed: \(String(describing: item.error))")
      let now = output.itemTime(forHostTime: CACurrentMediaTime())
      if output.hasNewPixelBuffer(forItemTime: now),
        let buffer = output.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: nil)
      {
        newest = brightness(of: buffer)
      }
    }
    return newest
  }
  let opened = try shown { $0 != nil }
  try expect(opened == 0, "opens on \(String(describing: opened))")
  player.play()
  let last = CMTime(value: first + 24 * 40, timescale: 1000)
  let played = try shown { ($0 ?? 0) > 80 && player.currentTime() >= last }
  try expect((played ?? 0) > 80, "played to \(String(describing: played))")
  player.pause()
  player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
  let back = try shown { $0 == 0 }
  try expect(back == 0, "back at the start shows \(String(describing: back))")
}

// MARK: The sound arbiter's hand

/// A session that writes down what is asked of it, and by whom.
final class TestSession: MpxSoundSession {
  private let lock = NSLock()
  private var log: [String] = []
  private var set: MpxSoundSetup?
  var refuses = false
  /// Whether the device that is asked for cannot be had.
  var hasNoRoute = false
  var headset = false
  var others = false
  /// How long turning it on takes.
  var takes: TimeInterval = 0
  private(set) var wasOnMain = false

  func note(_ entry: String) {
    lock.lock()
    defer { lock.unlock() }
    log.append(entry)
    wasOnMain = wasOnMain || Thread.isMainThread
  }

  /// What was asked since the last time.
  func taken() -> [String] {
    lock.lock()
    defer { lock.unlock() }
    defer { log = [] }
    return log
  }

  /// The system lost its sound service: nothing is set any more.
  func reset() { set = nil }

  func isSet(to setup: MpxSoundSetup) -> Bool { set == setup }
  func set(_ setup: MpxSoundSetup) throws {
    note("set \(setup.category) \(setup.options.sorted().joined(separator: "+"))")
    set = setup
  }
  func activate() throws {
    note("on")
    Thread.sleep(forTimeInterval: takes)
    if refuses { throw Failed(message: "refused") }
  }
  func deactivate() { note("off") }
  func overrideToSpeaker(_ speaker: Bool) throws {
    note("speaker \(speaker)")
    if hasNoRoute { throw Failed(message: "no speaker") }
  }
  func prefer(_ input: MpxSoundInput) throws {
    note("input \(input)")
    if hasNoRoute { throw Failed(message: "no input") }
  }
  var hasHeadset: Bool { headset }
  var otherAppPlays: Bool { others }
}

final class TestHand {
  let session = TestSession()
  private let lock = NSLock()
  private var signals: [String] = []
  private(set) var hand: MpxSoundHand!

  init() {
    hand = MpxSoundHand(session: session) { [unowned self] signal in
      lock.lock()
      signals.append("\(signal)")
      lock.unlock()
    }
    hand.settle()
  }

  func hold(_ setup: MpxSoundSetup?) -> Bool { decide(active: true, setup) }
  func rest(_ setup: MpxSoundSetup? = .ambient) -> Bool { decide(active: false, setup) }

  private func decide(active: Bool, _ setup: MpxSoundSetup?) -> Bool {
    let done = DispatchSemaphore(value: 0)
    var given = false
    hand.apply(active: active, setup: setup) {
      given = $0
      done.signal()
    }
    done.wait()
    return given
  }

  /// Once everything asked of the hand so far is done.
  func heard() -> [String] {
    hand.settle()
    lock.lock()
    defer { lock.unlock() }
    defer { signals = [] }
    return signals
  }
}

extension MpxSoundSetup {
  static let ambient = MpxSoundSetup(category: "ambient")
  static let playback = MpxSoundSetup(category: "playback")
  static let mixing = MpxSoundSetup(category: "playback", options: ["mixWithOthers"])
  static let recording = MpxSoundSetup(
    category: "playAndRecord", prefersSpeaker: true, input: .headset)
}

func same<T: Equatable>(_ value: T, _ expected: T, line: Int = #line) throws {
  try expect(value == expected, "line \(line): \(value), not \(expected)")
}

func sound(_ name: String) throws {
  let test = TestHand()
  let (hand, session) = (test.hand!, test.session)
  defer { hand.close() }
  switch name {
  case "hold":
    try same(test.hold(.recording), true)
    try same(
      session.taken(), ["set playAndRecord ", "on", "speaker true", "input headset"])
    // The same again sets nothing anew, but takes the sound again.
    try same(test.hold(.recording), true)
    try same(session.taken(), ["on", "speaker true", "input headset"])
    // From one option to another without turning it off.
    try same(test.hold(.playback), true)
    try same(test.hold(.mixing), true)
    try same(session.taken().contains("off"), false)
    try same(session.wasOnMain, false)

  case "rest":
    let id = MpxSoundOutputs.add(pause: {}, release: { session.note("output stopped") })
    defer { MpxSoundOutputs.remove(id) }
    // Nothing was on yet, so nothing is turned off.
    try same(test.rest(), true)
    try same(session.taken(), ["set ambient "])
    try same(test.hold(.playback), true)
    _ = session.taken()
    try same(test.rest(), true)
    try same(
      session.taken(),
      ["output stopped", "off", "speaker false", "input system", "set ambient "])
    try same(test.rest(), true)
    try same(session.taken(), [])
    // A rest that leaves the category as it is.
    try same(test.hold(.playback), true)
    _ = session.taken()
    try same(test.rest(nil), true)
    try same(
      session.taken(), ["output stopped", "off", "speaker false", "input system"])
    try same(session.wasOnMain, false)

  case "refused":
    session.refuses = true
    try same(test.hold(.playback), false)
    // Whoever looks for the cause finds it.
    try same(test.heard(), ["failed activate: \(Failed(message: "refused"))"])
    session.refuses = false
    try same(test.hold(.playback), true)
    // The sound is given all the same without the device asked for.
    session.hasNoRoute = true
    let noRoute = ["speaker", "input"].map {
      "failed \($0): \(Failed(message: "no \($0)"))"
    }
    try same(test.hold(.recording), true)
    try same(test.heard(), noRoute)
    try same(test.rest(), true)
    try same(test.heard(), noRoute)

  case "interruption":
    try same(test.hold(.playback), true)
    hand.interrupted()
    hand.interrupted()
    try same(test.heard(), ["began interruption []"])
    hand.interruptionEnded(resumes: true)
    hand.interruptionEnded(resumes: true)
    try same(test.heard(), ["ended interruption"])
    hand.interrupted()
    hand.interruptionEnded(resumes: false)
    try same(
      test.heard(),
      ["began interruption []", "began lostForGood []", "ended interruption"])
    // The end does not always come: the sound given again is one, and the
    // next interruption is told.
    hand.interrupted()
    try same(test.hold(.playback), true)
    _ = test.heard()
    hand.interruptionEnded(resumes: true)
    try same(test.heard(), [])
    hand.interrupted()
    try same(test.heard(), ["began interruption []"])

  case "interrupted while asked":
    // One that comes while the sound is being given is not over with it.
    session.takes = 0.2
    let done = DispatchSemaphore(value: 0)
    hand.apply(active: true, setup: .playback) { _ in done.signal() }
    Thread.sleep(forTimeInterval: 0.1)
    hand.interrupted()
    done.wait()
    hand.interruptionEnded(resumes: true)
    try same(test.heard(), ["began interruption []", "ended interruption"])

  case "reset":
    try same(test.hold(.recording), true)
    _ = session.taken()
    session.reset()
    hand.servicesReset()
    try same(test.heard(), ["began servicesReset []"])
    try same(test.hold(.recording), true)
    try same(
      session.taken(), ["set playAndRecord ", "on", "speaker true", "input headset"])

  case "headset":
    try same(test.hold(.recording), true)
    _ = session.taken()
    session.headset = true
    hand.routeChanged(outputGone: false)
    hand.routeChanged(outputGone: false)
    try same(test.heard(), ["headset true"])
    try same(session.taken(), ["speaker false", "input headset"])
    session.headset = false
    hand.routeChanged(outputGone: true)
    try same(test.heard(), ["began outputGone []", "headset false"])
    try same(session.taken(), ["speaker true", "input headset"])
    try same(test.rest(), true)
    _ = session.taken()
    session.headset = true
    hand.routeChanged(outputGone: false)
    try same(test.heard(), ["headset true"])
    try same(session.taken(), [])

  case "another app":
    hand.otherApp(plays: true)
    hand.otherApp(plays: true)
    hand.otherApp(plays: false)
    try same(test.heard(), ["began anotherApp []", "ended anotherApp"])
    // Read again with each decision, since the system tells only an app that
    // holds the sound.
    session.others = true
    try same(test.rest(), true)
    try same(test.heard(), ["began anotherApp []"])

  case "armed":
    var pausedAt: UInt64 = 0
    let id = MpxSoundOutputs.add(pause: { pausedAt = DispatchTime.now().uptimeNanoseconds })
    defer { MpxSoundOutputs.remove(id) }
    try same(test.hold(.playback), true)
    hand.routeChanged(outputGone: true)
    try same(test.heard(), ["began outputGone []"])
    try same(pausedAt, 0)
    // Neither the main thread nor the queue of the session has time for it.
    hand.arm(["outputGone": [id, 99]])
    session.takes = 0.3
    hand.apply(active: true, setup: .playback) { _ in }
    var heardAt: UInt64 = 0
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) {
      heardAt = DispatchTime.now().uptimeNanoseconds
      hand.routeChanged(outputGone: true)
    }
    Thread.sleep(forTimeInterval: 0.15)
    try expect(pausedAt != 0, "not paused by itself")
    try expect(pausedAt - heardAt < 20_000_000, "after \(pausedAt - heardAt) ns")
    try same(test.heard(), ["began outputGone [\(id)]"])
    hand.arm([:])
    pausedAt = 0
    hand.routeChanged(outputGone: true)
    try same(test.heard(), ["began outputGone []"])
    try same(pausedAt, 0)

  case "closed":
    try same(MpxSoundHand.isOpen, true)
    try same(test.hold(.playback), true)
    _ = session.taken()
    hand.close()
    hand.close()
    try same(MpxSoundHand.isOpen, false)
    hand.interrupted()
    hand.routeChanged(outputGone: true)
    try same(test.heard(), [])
    try same(session.taken(), ["off"])
    try same(test.hold(.playback), false)

  case "devices":
    var watch = MpxSoundDeviceWatch(output: 1)
    try same(watch.changed(devices: [1, 2], output: 1, now: 0), false)
    // Another one chosen: nothing went away.
    try same(watch.changed(devices: [1, 2], output: 2, now: 1), false)
    try same(watch.changed(devices: [2], output: 2, now: 9), false)
    // The one in use is gone, told once, in either order.
    try same(watch.changed(devices: [1], output: 1, now: 10), true)
    try same(watch.changed(devices: [1], output: 1, now: 10), false)
    try same(watch.changed(devices: [1, 2], output: 2, now: 20), false)
    try same(watch.changed(devices: [1, 2], output: 1, now: 30), false)
    try same(watch.changed(devices: [1], output: 1, now: 30.1), true)

  case "channel":
    hand.close()
    var told: [String] = []
    let channel = MpxSoundChannel { method, arguments in
      told.append("\(method) \(arguments["event"] ?? "") \(Thread.isMainThread)")
    }
    var answers: [String] = []
    func ask(_ method: String, _ arguments: [String: Any]) {
      let known = channel.handle(method, arguments: arguments) {
        answers.append("\($0 ?? "nil") \(Thread.isMainThread)")
      }
      if !known { answers.append("unknown") }
    }
    func wait() { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
    let hold: [String: Any] = [
      "active": true, "near": false, "category": "playback", "mode": "standard",
      "options": [String](), "speaker": false, "headsetInput": false, "inputId": NSNull(),
    ]
    let gone = Notification.Name.mpxSoundOutputGone
    ask("apply", hold.merging(["hand": 1]) { $1 })
    ask("open", ["hand": 1])
    ask("apply", hold.merging(["hand": 1]) { $1 })
    ask("other", [:])
    wait()
    try same(answers.sorted(), ["false true", "nil true", "true true", "unknown"])
    NotificationCenter.default.post(name: gone, object: nil)
    wait()
    try same(told, ["event outputGone true"])
    // Another one opened: the one before has nothing to say or to close.
    ask("open", ["hand": 2])
    ask("close", ["hand": 1])
    wait()
    NotificationCenter.default.post(name: gone, object: nil)
    wait()
    try same(told.count, 2)
    channel.detach()
    NotificationCenter.default.post(name: gone, object: nil)
    wait()
    try same(told.count, 2)
    try same(MpxSoundHand.isOpen, false)

  case "sensor":
    hand.close()
    var watched: [Bool] = []
    var answers: [Bool] = []
    let channel = MpxSoundChannel(
      tell: { _, _ in }, session: { session }, watchNear: { watched.append($0) })
    func ask(near: Bool) {
      _ = channel.handle(
        "apply",
        arguments: ["hand": 1, "active": true, "near": near, "category": "playback"]
      ) { answers.append($0 as? Bool ?? false) }
      RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }
    _ = channel.handle("open", arguments: ["hand": 1]) { _ in }
    session.refuses = true
    ask(near: true)
    try same(answers, [false])
    // Nothing sounds, so nobody listens at the ear.
    try same(watched, [])
    session.refuses = false
    ask(near: true)
    ask(near: false)
    try same(answers, [false, true, true])
    try same(watched, [true, false])
    channel.detach()

  default: throw Failed(message: "unknown: \(name)")
  }
}

// MARK: The sensors at the ear

final class TestEar: MpxEarSystem {
  var hasDistance = true
  var hasMotion = true
  var isNear = false
  private var log: [String] = []

  func readDistance(_ reads: Bool) { log.append("distance \(reads)") }
  func readMotion(every: TimeInterval?) {
    log.append("motion \(every.map { "\($0)" } ?? "off")")
  }

  func taken() -> [String] {
    defer { log = [] }
    return log
  }
}

func ear(_ name: String) throws {
  let system = TestEar()
  var read: [String] = []
  let ear = MpxEar(system: system) { kind, at, values in read.append("\(kind) \(at) \(values)") }
  func taken() -> [String] {
    defer { read = [] }
    return read
  }
  switch name {
  case "changes":
    ear.sense(MpxEarSense())
    try same(system.taken(), [])
    ear.sense(MpxEarSense(near: true, motionEvery: 0.03))
    ear.sense(MpxEarSense(near: true, motionEvery: 0.03))
    try same(system.taken(), ["distance true", "motion 0.03"])
    ear.sense(MpxEarSense(near: true))
    try same(system.taken(), ["motion off"])

  case "near":
    ear.nearChanged(at: 1)
    try same(taken(), [])
    ear.sense(MpxEarSense(near: true))
    // The distance of now, without a change of it.
    try same(taken().map { String($0.suffix(10)) }, ["[1.0, 1.0]"])
    system.isNear = true
    ear.nearChanged(at: 2)
    try same(taken(), ["distance 2000000 [0.0, 1.0]"])
    system.isNear = false
    ear.nearChanged(at: 2.5)
    try same(taken(), ["distance 2500000 [1.0, 1.0]"])

  case "motion":
    ear.moved(at: 1, gravity: (0, 0, -1), movement: (0, 0, 0))
    try same(taken(), [])
    ear.sense(MpxEarSense(motionEvery: 0.03))
    // Lying on its back it reads gravity upwards, out of the screen. Pushed
    // down, which the system tells as less than nothing, it reads so too.
    ear.moved(at: 3, gravity: (0, 0, -1), movement: (0, 0, -2))
    try same(taken(), [
      "gravity 3000000 [-0.0, -0.0, 9.80665]", "movement 3000000 [-0.0, -0.0, 19.6133]",
    ])

  case "closed":
    ear.sense(MpxEarSense(near: true, motionEvery: 0.03))
    _ = system.taken()
    _ = taken()
    ear.close()
    ear.close()
    try same(system.taken(), ["distance false", "motion off"])
    ear.sense(MpxEarSense(near: true))
    ear.nearChanged(at: 4)
    try same(system.taken(), [])
    try same(taken(), [])

  default: throw Failed(message: "unknown: \(name)")
  }
}

/// What this Mac says of its own keyboards. No language is printed.
func keyboards() throws {
  let channel = MpxKeyboardChannel(tell: {})
  var answers: [Any?] = []
  try same(channel.handle("read") { answers.append($0) }, true)
  guard let report = answers.first as? [String: Any], let current = report["current"] as? String,
    let all = report["all"] as? [String]
  else { throw Failed(message: "no report") }
  try expect(!all.isEmpty, "no keyboard")
  try expect(all.contains(current), "the one in use is not among them")
  try same(channel.handle("close") { answers.append($0) }, true)
  try same(answers.count, 2)
  try same(channel.handle("other") { answers.append($0) }, false)
  try same(answers.count, 2)
}

do {
  let arguments = Array(CommandLine.arguments.dropFirst())
  switch arguments.first {
  case "timing": try timing(arguments[1])
  case "unpack": try unpack(arguments[1], into: arguments[2])
  case "draw": try draw(Array(arguments.dropFirst()))
  case "lead":
    try lead(
      first: Int64(try number(arguments[1])), start: Int64(try number(arguments[2])),
      maxFrameRate: Float(try number(arguments[3])), in: arguments[4])
  case "frame":
    try frame(
      first: Int64(try number(arguments[1])), cut: Int64(try number(arguments[2])),
      in: arguments[3])
  case "play": try play(first: Int64(try number(arguments[1])), in: arguments[2])
  case "sound": try sound(arguments[1])
  case "ear": try ear(arguments[1])
  case "keyboards": try keyboards()
  default: throw Failed(message: "unknown: \(arguments)")
  }
} catch {
  // Told apart from a crash by the code.
  print((error as? Failed)?.message ?? "refused: \(error.localizedDescription)")
  exit(error is Failed ? 1 : 3)
}
