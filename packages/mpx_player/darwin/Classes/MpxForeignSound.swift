import Foundation
import mpx_core

/// The output of a player that lives in native code of its own, by the
/// functions that pause and release it.
final class MpxForeignSound {
  private typealias Call = @convention(c) (UnsafeMutableRawPointer) -> Void

  private(set) var id: Int64 = 0
  // Shared by the calls, of which a release may take a while and a pause must not
  // wait for it; taken whole to forget the player.
  private let lock = UnsafeMutablePointer<pthread_rwlock_t>.allocate(capacity: 1)
  private var player: UnsafeMutableRawPointer?

  /// Nil when an address is 0.
  init?(pause: Int64, release: Int64, player: Int64) {
    pthread_rwlock_init(lock, nil)
    guard let pause = UnsafeRawPointer(bitPattern: Int(pause)),
      let release = UnsafeRawPointer(bitPattern: Int(release)),
      let player = UnsafeMutableRawPointer(bitPattern: Int(player))
    else { return nil }
    self.player = player
    let pauser = unsafeBitCast(pause, to: Call.self)
    let releaser = unsafeBitCast(release, to: Call.self)
    id = MpxSoundOutputs.add(
      pause: { [weak self] in self?.call(pauser) },
      release: { [weak self] in self?.call(releaser) })
  }

  deinit {
    pthread_rwlock_destroy(lock)
    lock.deallocate()
  }

  private func call(_ function: Call) {
    pthread_rwlock_rdlock(lock)
    defer { pthread_rwlock_unlock(lock) }
    if let player { function(player) }
  }

  /// Neither function is called once this returned.
  func close() {
    MpxSoundOutputs.remove(id)
    pthread_rwlock_wrlock(lock)
    player = nil
    pthread_rwlock_unlock(lock)
  }
}
