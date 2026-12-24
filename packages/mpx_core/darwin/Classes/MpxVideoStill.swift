import CoreMedia
import CoreVideo
import Metal

/// A photo played as a video: the same picture on every frame, drawn through
/// the pass that draws the frames of one.
public final class MpxVideoStill {
  /// What a frame map is made over: the photo as a track that lies upright.
  public let track: MpxVideoTrack
  private let picture: MTLTexture

  /// Reads the photo at `path`, which lies upright.
  public init(path: String) throws {
    let renderer = try MpxVideoRenderer.shared.get()
    picture = try renderer.image(at: path)
    // A map is in the photo's own pixels.
    guard max(picture.width, picture.height) < MpxVideoRenderer.maxImageSide else {
      throw MpxVideoError("a photo too large to draw")
    }
    track = MpxVideoTrack(
      id: kCMPersistentTrackID_Invalid,
      naturalSize: CGSize(width: picture.width, height: picture.height), transform: .identity,
      frameRate: 0, isHDR: false)
  }

  /// Draws the frame of `time` with `drawing` into `output`; it is done when
  /// this returns.
  public func draw(_ drawing: MpxVideoDrawing, at time: CMTime, into output: CVPixelBuffer) throws
  {
    let drawn = DispatchSemaphore(value: 0)
    var failure: Error?
    try MpxVideoRenderer.shared.get().draw(
      picture, owner: nil, into: output, drawing, at: time
    ) { error in
      failure = error
      drawn.signal()
    }
    drawn.wait()
    if let failure { throw failure }
  }
}
