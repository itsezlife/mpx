import AVFoundation

/// A sample's player over the system's, which reads what the system reads.
///
/// The app's audio session is the arbiter's: nothing here sets it. The system
/// turns it on, as it is set, for a player that plays or gets ready.
final class MpxSystemSamplePlayer: NSObject, MpxSamplePlayer, AVAudioPlayerDelegate {
  private let player: AVAudioPlayer
  var onEnd: (() -> Void)?

  /// Nil when the file cannot be read.
  init?(_ file: Data) {
    guard let player = try? AVAudioPlayer(data: file), player.duration > 0 else { return nil }
    self.player = player
    super.init()
    player.delegate = self
  }

  /// Whether getting ready disturbs nobody. A session at rest that mixes does
  /// not silence another app; any other might, long before a sample is asked
  /// for.
  static func mayPrepare() -> Bool {
    #if os(iOS)
      let session = AVAudioSession.sharedInstance()
      return session.category == .ambient || session.categoryOptions.contains(.mixWithOthers)
    #else
      return true
    #endif
  }

  var volume: Float {
    get { player.volume }
    set { player.volume = newValue }
  }

  func prepare() { player.prepareToPlay() }

  func play() -> Bool { player.play() }

  func fadeOut(_ seconds: TimeInterval) { player.setVolume(0, fadeDuration: seconds) }

  func stop() {
    player.stop()
    player.currentTime = 0
  }

  func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { onEnd?() }

  func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) { onEnd?() }
}
