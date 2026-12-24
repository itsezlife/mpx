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
  default: throw Failed(message: "unknown: \(arguments)")
  }
} catch {
  // Told apart from a crash by the code.
  print((error as? Failed)?.message ?? "refused: \(error.localizedDescription)")
  exit(error is Failed ? 1 : 3)
}
