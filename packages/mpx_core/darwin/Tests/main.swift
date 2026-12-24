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

do {
  let arguments = Array(CommandLine.arguments.dropFirst())
  switch arguments.first {
  case "timing": try timing(arguments[1])
  case "unpack": try unpack(arguments[1], into: arguments[2])
  case "draw": try draw(Array(arguments.dropFirst()))
  default: throw Failed(message: "unknown: \(arguments)")
  }
} catch {
  // Told apart from a crash by the code.
  print((error as? Failed)?.message ?? "refused: \(error.localizedDescription)")
  exit(error is Failed ? 1 : 3)
}
