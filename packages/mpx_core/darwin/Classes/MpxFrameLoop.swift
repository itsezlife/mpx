import Compression
import Foundation
import Metal

/// Why a file of moving pictures cannot be drawn: it is not one, or it is
/// damaged.
public struct MpxFrameLoopError: LocalizedError {
  public let message: String
  public var errorDescription: String? { message }

  init(_ message: String) { self.message = "a damaged frame loop: \(message)" }
}

/// Which frame of a loop shows when: the arithmetic of the Dart `FrameLoop`,
/// in whole numbers.
struct MpxFrameLoopTiming {
  /// In microseconds.
  let period: Int64
  let frameRate: Int64

  var count: Int { Int((period - 1) * frameRate / 1_000_000) + 1 }

  /// The frame shown `time` microseconds after the output began. Half a
  /// millisecond more, as a container may round the time of a frame down.
  func frame(at time: Int64) -> Int {
    Int((time + 500) % period * frameRate / 1_000_000)
  }
}

/// The frame loop in a file, read a frame at a time. The form of the file is
/// with the Dart `FrameLoop`.
///
/// The file is read, not mapped: one that is cut while it is mapped would end
/// the process.
final class MpxFrameLoopFile {
  let width: Int
  let height: Int
  let timing: MpxFrameLoopTiming
  private let places: [UInt64]
  private let file: FileHandle

  /// Reads the head of the file at `path`.
  init(path: String) throws {
    guard let file = FileHandle(forReadingAtPath: path) else {
      throw MpxFrameLoopError("cannot be opened")
    }
    self.file = file
    let length = try file.seekToEnd()
    let head = try Self.words(Self.fixed / 4, of: file, at: 0)
    guard head[0] == Self.mark else { throw MpxFrameLoopError("another mark") }
    guard head[1] == Self.form else { throw MpxFrameLoopError("form \(head[1])") }
    width = Int(head[2])
    height = Int(head[3])
    timing = MpxFrameLoopTiming(period: Int64(head[5]), frameRate: Int64(head[4]))
    let count = Int(head[6])
    guard (1...Self.maxSide).contains(width), (1...Self.maxSide).contains(height),
      (1...Self.maxFrameRate).contains(timing.frameRate), timing.period > 0,
      count == timing.count
    else { throw MpxFrameLoopError("its size or timing") }
    let first = UInt64(Self.fixed + (count + 1) * 4)
    guard length > first else { throw MpxFrameLoopError("cut off") }
    places = try Self.words(count + 1, of: file, at: UInt64(Self.fixed)).map { UInt64($0) }
    guard places.first == first, places.last == length,
      zip(places, places.dropFirst()).allSatisfy({ $0 < $1 })
    else { throw MpxFrameLoopError("its places") }
  }

  deinit { try? file.close() }

  var bytesPerFrame: Int { width * height * 4 }

  /// Unpacks frame `index` into `pixels`, which has room for one byte more
  /// than a frame: the system's decoder stops at the end of the room, so only
  /// that tells a frame that is too long from one that is whole.
  func read(_ index: Int, into pixels: UnsafeMutablePointer<UInt8>) throws {
    let length = Int(places[index + 1] - places[index])
    let packed = try Self.bytes(length, of: file, at: places[index])
    let unpacked = packed.withUnsafeBytes { bytes in
      compression_decode_buffer(
        pixels, bytesPerFrame + 1, bytes.bindMemory(to: UInt8.self).baseAddress!, length, nil,
        COMPRESSION_LZ4_RAW)
    }
    guard unpacked == bytesPerFrame else {
      throw MpxFrameLoopError("frame \(index) has \(unpacked) bytes of \(bytesPerFrame)")
    }
  }

  private static let mark: UInt32 = 0x4658_504D  // MPXF
  private static let form: UInt32 = 1
  private static let fixed = 32
  // What every GPU takes; past it the head is not to be believed.
  private static let maxSide = 8192
  private static let maxFrameRate: Int64 = 1000

  private static func words(_ count: Int, of file: FileHandle, at place: UInt64) throws -> [UInt32]
  {
    try bytes(count * 4, of: file, at: place).withUnsafeBytes { bytes in
      (0..<count).map {
        UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self))
      }
    }
  }

  private static func bytes(_ count: Int, of file: FileHandle, at place: UInt64) throws -> Data {
    try file.seek(toOffset: place)
    guard let data = try file.read(upToCount: count), data.count == count else {
      throw MpxFrameLoopError("cut off")
    }
    return data
  }
}

/// The frames of a loop as textures, from any thread. It holds as many as are
/// in a pass at once, whatever the length of the loop.
final class MpxFrameLoop {
  /// One frame. Its texture is drawn into again once nothing holds this.
  final class Frame {
    let metal: MTLTexture
    private let pool: Pool

    fileprivate init(pool: Pool, size: MTLSize) throws {
      self.pool = pool
      metal = try pool.take(size)
    }

    deinit { pool.give(metal) }
  }

  // Apart from the loop: a frame may outlive it.
  fileprivate final class Pool {
    private let lock = NSLock()
    private var free: [MTLTexture] = []

    func take(_ size: MTLSize) throws -> MTLTexture {
      lock.lock()
      defer { lock.unlock() }
      return try free.popLast()
        ?? MpxVideoRenderer.shared.get().texture(width: size.width, height: size.height)
    }

    func give(_ texture: MTLTexture) {
      lock.lock()
      defer { lock.unlock() }
      free.append(texture)
    }
  }

  private let file: MpxFrameLoopFile
  private let pool = Pool()
  private let lock = NSLock()
  private let pixels: UnsafeMutablePointer<UInt8>
  // A video with more frames a second than the loop asks for one again.
  private var latest: (index: Int, frame: Frame)?

  init(path: String) throws {
    file = try MpxFrameLoopFile(path: path)
    pixels = .allocate(capacity: file.bytesPerFrame + 1)
  }

  deinit { pixels.deallocate() }

  /// The frame shown `time` microseconds after the output began.
  func frame(at time: Int64) throws -> Frame {
    let index = file.timing.frame(at: time)
    lock.lock()
    defer { lock.unlock() }
    if let latest, latest.index == index { return latest.frame }
    try file.read(index, into: pixels)
    let frame = try Frame(
      pool: pool, size: MTLSize(width: file.width, height: file.height, depth: 1))
    frame.metal.replace(
      region: MTLRegionMake2D(0, 0, file.width, file.height), mipmapLevel: 0,
      withBytes: pixels, bytesPerRow: file.width * 4)
    latest = (index, frame)
    return frame
  }
}
