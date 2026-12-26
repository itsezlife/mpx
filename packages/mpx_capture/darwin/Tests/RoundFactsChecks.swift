import AVFoundation

/// What the round recorder says before it opens a camera.
enum RoundFactsChecks {
  static func asks() throws {
    let all: [AVAuthorizationStatus] = [.authorized, .denied, .restricted, .notDetermined]
    for video in all {
      for audio in all {
        // The microphone is asked for only once the camera is given.
        let due = video == .notDetermined || (video == .authorized && audio == .notDetermined)
        try expect(
          RoundVideoRecorder.asks(video: video, audio: audio) == due,
          "video \(video.rawValue), audio \(audio.rawValue): \(due) is due")
      }
    }
  }

  static func cameras() throws {
    let cameras = RoundVideoRecorder.cameras()
    let any = AVCaptureDevice.default(for: .video)
    try expect(cameras.isEmpty == (any == nil), "\(cameras), while the default is \(any as Any)")
    for facing in ["front", "back"] {
      try expect(
        cameras.contains(facing) == (RoundVideoRecorder.camera(facing, exact: true) != nil),
        "\(facing) in \(cameras)")
    }
  }
}
