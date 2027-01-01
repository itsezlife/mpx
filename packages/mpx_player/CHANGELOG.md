# Changelog

## Unreleased

- `PlatformClipSounds`: the sound of an MP4 or of a sound file as samples, through
  the system's decoder on Android, iOS, macOS and Windows and the browser's on the
  web. Linux has none. On an Android phone, an iPhone and a Windows computer not
  yet tried, only on test machines.
- A file on the PCM path (iOS, macOS, Windows, Linux) has ended once its last
  sound was heard, not once it was handed to the output: over a wireless device
  its end was cut off where the host closed the player or its session then.
- The position of what plays on a system player goes only forward and at an even
  pace, but by a seek: it stepped back a little after a start and after a seek,
  and with reports that came close together.
- On Android the position of what plays goes on at every frame. The platform
  player's loop slept until its output wanted more sound, so the position it
  told stood for a quarter of a second and then jumped; it no longer sleeps, and
  a report that only repeats the one before does not stop the playhead.
- `PlaybackSpectrumRule` reads the fine part of the sound (`byFinePart`), so
  speech has a level: it was silence to the rule, however loud.
- `PlayerDiagnostics` tells once a second, while something plays, how the player
  reports (`pace:`) and which levels come (`level:`).
- Android says that a player moves only once its sound does. The position ran
  ahead of the sound at a start.
- `PlaybackSlot.level`: how loud what plays is now, and its bands, for a picture
  that moves with the sound. Read only while somebody listens, by
  `SharedPlayerPolicy.level`. No permission is needed. iOS has it for Ogg files
  only, the web not at all.
- `SharedPlayer.volumeKeyPressed` says which video on the screen a press of a
  volume key starts with sound. `KeyboardVolumeKeys` hears them on Android; iOS
  gives them
  to no app.
- A voice at the earpiece gets `SoundRoutePolicy.earGain` where the player can be
  louder than its file (Ogg files on iOS).
- **Breaking** for other implementers: `PlaybackSlot` has `level` and
  `SharedPlayer` has `volumeKeyPressed`.
- An item whose file cannot be asked for fails as `PlaybackProblem.missing`. It
  stayed loading for ever.
- What is fetched ahead is the item that is next now, also when the queue changed
  while the one before was looked at.
- `PcmPlayerBackend`: a file that became another while it was opened fails at
  once. `PcmPlayerBackend(table:)` is the host's `PlayerEngineTable`, which it now
  asks for every kind of file.
- A paused voice raised to the ear again plays, where the sound policy says so
  (iOS).
- New `PlayerOp` values report what was only a state before: `fileNotAsked`,
  `pageNotRead`, `fileNotOpened`, `panelNotShown`.
- A frame reader of the web backend answers null once it is released.
- `FakePlaybackQueue`, `PlaybackQueueContract` and `FakeNativeSoundFiles` in
  `testing.dart`.
- An item that must be here whole fails as `PlaybackProblem.missing` where the
  given transfers start no download. It stayed loading for ever.
- `PolicySharedPlayer.dispose` disposes what it told with: nothing of the player
  can be listened to after it.
- `WindowsNowPlayingSurface` and `LinuxNowPlayingSurface`: the system's media
  controls and media keys of Windows and of Linux desktops (MPRIS), for a
  `NowPlayingPublisher`. Tested on both, not yet seen in an app. The preset of
  Windows offers a seek.
- `NowPlayingPublisher` offers a seek only while the item's length is known.
- `AndroidNowPlayingSurface`: the media notification, the lock screen and the
  system's media controls of Android, for a `NowPlayingPublisher`, and the service
  that keeps the app playing out of sight. How it looks is an
  `AndroidNowPlayingLook`.
- `PlaybackLibrary`: what the app plays, in folders of the host's
  `PlaybackLibrarySource`, found and played on a car's screen through
  `AndroidNowPlayingSurface(library:)`. Tried with a media browser on a phone, not
  with a car. `FakePlaybackLibrarySource` and `PlaybackLibrarySourceContract` are
  for tests.
- **Breaking** on Android: `MpxPlaybackService` runs only for an
  `AndroidNowPlayingSurface`. A pool's players with `backgroundAudio` still play on
  when the app is hidden, but no longer bring a notification and the service.
- A pause that ends by itself, as after a call, keeps the app awake.
- `WebNowPlayingSurface`: the browser's media controls and the media keys, for a
  `NowPlayingPublisher`. Tried in Chrome only.
- A pause or a play the system makes by itself (a media key in a browser, a
  player that stops with the app in the background) is now the shared player's
  too: its slot showed the state before.
- `AppleNowPlayingSurface`: the system's media controls of iOS and macOS, for a
  `NowPlayingPublisher`.
- `NativePlayerBackend(arbiter:)`: the arbiter of the app. After iOS lost its sound
  service the backend's players are opened anew and go on.
- `PcmPlayerBackend` (`native.dart`): players of Ogg/Opus files on iOS and macOS,
  behind the same seam, over the codec the host gives (`mpx_opus`). With
  `readers:` a file plays while it arrives: it buffers where bytes are missing
  and can be sought into what is not fetched yet. On Windows and Linux it plays
  WAV, MP3 and FLAC as well, given the arbiter's device layer (`layer:`) and
  `PlainSoundFiles` (`plainFiles:`); not heard there yet, and no AAC.
- `NowPlayingPublisher` shows what a `SharedPlayer` plays in the system's media
  controls and brings their commands back, by a `NowPlayingPolicy` preset per
  platform. Titles and covers are the host's. `FakeNowPlayingSurface` and
  `NowPlayingSurfaceContract` are for tests.
- `SharedPlayer`: the one player of an app's voices, round videos and music, with a
  voice slot and a music slot that live as long as the app. `PolicySharedPlayer`
  runs it under a `SoundArbiter`, with a `SharedPlayerPolicy` preset per platform;
  `FakeSharedPlayer` and `SharedPlayerContract` are for tests.
- `PlaybackSourceQueue`: a queue that takes its items from a `PlaybackQueueSource`
  of the host, a page at a time, for as long as something plays. Order, shuffle,
  repeat, "unlistened only" and how far it reaches are a `PlaybackQueuePolicy`
  with a preset per platform.
- A `PlaybackListenedSink` hears that an item was asked for, sounded and moved on.
- The next item can be fetched ahead: `SharedPlayerPolicy.fetchesNext`.
- `PlaybackScan`: "next" or "previous", held, runs through the item.
- Speeds and places are remembered through a `PlaybackStore` of the host: a speed
  per slot, which a song takes only from a certain length on, and where a long
  item was left. The values are `SharedPlayerPolicy.speeds` and `positions`.
- A `PlaybackHeardSink` gets the ranges heard of each play.
- `PlaybackCoverResolver`: the seam for a cover from elsewhere.
- **Breaking** for other implementers: `PlaybackQueue` has `awaits` and `follow`,
  `PlaybackSlot` has `queue`, `setOrder` and `otherSpeed`.
- The web plays: `WebPlayerBackend.inBrowser` has one `<audio>` element for voices
  and music and one `<video>` element for what has a picture. A file that needs
  request headers is fetched whole first; `WebPlayerBackend.decoded` plays
  Ogg/Opus where the browser cannot, with an `OggOpusCodec`. Tried in Chrome only.
- `PlayerEngineUse.loudest`: a volume above 1, up to which a voice on the web can be
  turned. `PlayerState.volume` may be above 1 then.
- Android plays Ogg/Opus voices, MP3 and M4A without a picture. Tried on a phone.
- `PlayerPicture` shows the picture of a player state without a lease.
- `PlayerEngineUse.pitchWhenFaster`: the pitch above normal speed on Android.
- An engine can be made for sound alone: `PlayerBackend.create(use:
  PlayerEngineUse.sound)`. It has no texture and no size, and goes on in the
  background; any engine can be told whether it does.
- `PlayerEngine.setVolume(over:)` goes to a volume evenly over a time, made by the
  platform. `PlayerRecordPreviewEngine` fades with it.
- `PlayerEngine.setOutput` sends the sound to a device on macOS. When the device
  goes away it plays on in the default one.
- `PlayerState.isRefused`: the platform refused the last play.
- `PlayerEngineTable` and `PlayerBackends` pick what plays an item by its kind and
  MIME type, with a preset per platform.
- iOS and macOS: sources with an audio MIME type are no longer skipped. MP3, M4A
  and FLAC play and seek through the bytes cache; files named `audio/m4a` or
  `audio/x-flac` too.
- **Breaking** for other backends: `PlayerEngineContract` is in two parts, `core`
  and `picture`; `run` is both. `PlayerBackend.create`, `PlayerEngine.setVolume` and
  `PlayerEngine.setOutput` changed as above.
- `PlayerRecordPreviewEngine` plays the take of a record session's preview, with
  a player of its own beside the pool.
- **Breaking**: the pool's players sound as a `SoundArbiter` says, given with
  `PlayerPool(arbiter:)`. A pool without one behaves as before: it takes
  `PlayerBackend.arbiter`, made for an app that plays only video
  (`VideoSound`). `PlayerPool.onSoundRefused` tells of a player that may not
  sound. `AudioFocus`, `PlayerBackend.audioFocus`, `FakeAudioFocus` and
  `AudioFocusContract` are gone, and so is `PlayerAudioFocus`: change the stance
  in the arbiter's policy instead.
- A call or a pulled headset pauses a video at once, also while the app's main
  thread is busy. Not tried on an Android phone yet.
- `PlayerEngine.seekTo` says what quick seeks do, and the contract holds it.
- Android: seeks of a paused player wait for each other's frame, and only the
  last one asked for meanwhile is made. In a quick row of them no frame reached
  the screen, and the picture could stay on an old one. A seek that waits for
  missing bytes does not hold the next one up.
- Android: frames of a video from the gallery (`content://`) are read. Its file was
  closed before the first one, and a timeline stayed empty.
- iOS and macOS: a paused player with effects, or of a turned video, no longer
  stays on its old frame after some seeks. It did after playing, for one frame
  about a second ahead, until the next play or seek.
- iOS and macOS: a paused player with effects, sought between two frames of a
  file, stands on the one that shows there and tells its time. It drew either.
- A frame that could not be read is a diagnostics event, `PlayerOp.frameNotRead`.
- iOS and macOS: a player with effects opens a video whose picture begins later
  than its sound, and an exact frame at its start is its first one; both used to
  fail.
- Android: an exact frame is found by the player's own times, so it is no longer
  the one before the frame a player stands on.
- Android: a colour changed during a seek no longer sends the next play back to
  where the video stood before.
- A player can change the colours of its video live, for an editor's preview:
  take its lease with `PlayerPool.lease(key, effects: true)` and set the values
  on `PlayerLease.effects`, also while it plays. `PlayerBackend.effects` says
  which tools it draws. Players without the wish are made as before.
  Such a player's `standingAt` is the time of the frame it stands still on.
- `PlayerPool.lease(key, isCompanion: true)`: a silent player that plays beside
  the active one and is let go with its last lease, for a second picture of the
  same moment.
- iOS and macOS: a frame read from an HDR video has the player's colours; it
  used to be a little darker.
- The playhead no longer trails the player by up to a tenth of a second in
  the first half second of playback (Apple reports playing before it moves);
  a pause or a short loop there showed it jump.
- `PlayerPool.openFrames(key)` reads single frames of a video beside its
  player: exact (the very frame that shows at a time) or nearby (quick,
  within about a second), at a size, upright and in standard range. Requests
  are answered in order and can be cancelled. A `PlayerFrameReader` is the
  core's `VideoFrameReader` with a `release`. A `PlayerBackend` of a host's
  own gains `openFrames`; `FakePlayerBackend.frameReaders` holds the fakes.
- Android: the native build uses the pinned Flutter's default NDK
  (28.2.13676358), as mpx_core does, instead of the Android Gradle plugin's
  own default (r27).
- `PlatformStillDecoder` is asked again for a clip whose still the cache
  evicted (the pipeline no longer lets the derived preview stand for it),
  so its cell draws the still again instead of only the blurred preview.
- `PlayerSource`, `PlayerSourceKind` and `PlayerSourcesOf` move from
  `native.dart` to `mpx_player.dart`, so web code can name a source without
  importing the native reader (`dart:ffi`). A host that read them from
  `native.dart` imports `mpx_player.dart`.
- `FeedController.requestPlay(index)`: the reader's tap on the play button
  of a clip the gate holds plays it, as long as it shows (list mode);
  `FeedListPlanner.plan` takes the indexes as `requested`.
- `FeedPolicy.referenceAutoplayGate` is `FeedPolicy.standardAutoplayGate`.
- The feed's power saver is the reference clients' lite mode, not the system's
  battery saver. `FeedPolicy.lite` (`FeedLiteMode`): videos and GIFs autoplay
  as the reader's settings say, each kind apart, and nothing autoplays at or
  under a battery level (10 % by default, 0 never, 100 always), a file on the
  device included. The system's battery saver counts only when the host says
  so (`osPowerSaverCounts`). `FeedConditions.batteryLevel` and a
  `FeedSignals(batteryLevel:)` input carry the level.
- `FeedPolicy.pausingLayers` no longer holds low power
  (`FeedPolicy.standardPausingLayers`): a power saver stops autoplay, not a
  video the reader plays.
- A host's hold on a pager lasts. `FeedPager.held` was rewritten by the feed
  on every measure from the policy's pausing layers, so a host that held the
  page (a press on a video, a seek bar being dragged) saw it play on at the
  next measure, a frame or two later. The policy's hold is now
  `FeedPager.pausedByPolicy`, a flag of its own the feed sets and the host
  does not; the page plays only while neither is set. Code that read `held`
  to learn whether a layer paused the pager reads `pausedByPolicy`.
- No free decoder is no failure of the video. Android no longer remembers
  a codec as failed when its decoder would not start for a format the
  device plays (other players held the decoders; an 8K session can take
  the whole decoder): the engine fails with `PlayerDecoderBusy`. The pool
  then gives a player on screen the decoders of the players off screen and
  starts it again, once; one off screen lets its engine go and waits to be
  shown, never failed, and is not prepared ahead again until a view shows
  it or it plays: a viewer's neighbours no longer ask for a decoder at
  every page and get refused. A page asked to prepare before its view
  attached (a session prepares as its page lands) prepares once the view
  shows it: such a page stayed without an engine, its play button hidden.
- A player prepared ahead (paused, not played yet) loads past its buffer
  cap until its first frame shows: an 8K clip filled the 2 MiB cap before
  its first picture was decoded and never became ready, spinning until a
  play lifted the cap.
- Android: a player keeps at most a quarter of the Java heap buffered
  (Media3's video default, about 131 MB, outgrew a 256 MB heap on a long
  high-bitrate recording and ended in an OutOfMemoryError).
- By default a video on Android plays over the music of another app, and takes
  the sound on Apple platforms.
- `PlayerSource.local` (`PlayerSourceKind.local`): a file on the device (a
  `file:` URL, an Android `content:` URI) the platform player opens in place,
  past the bytes cache. `PlayerSourcesOf` may answer with a future, for a
  host that looks a source up first.
- `PlayerPool`, `PlayerLease`, `PlayerState`, `PlayerBudget`, `PlayerView`
  over the `PlayerBackend` / `PlayerEngine` seam (`FakePlayerBackend`,
  `PlayerEngineContract` in `testing.dart`). One sound owner:
  `PlayerPool.soundOwner` and `onSoundOwnerLeftScreen`.
- Picture in picture: `PlayerBackend.pictureInPicture` (`PictureInPicture`,
  `NoPictureInPicture`), `PlayerPool.startPictureInPicture`,
  `stopPictureInPicture` and `pictureInPicture`; the window counts as a view
  of its player, and closing it pauses the player.
  `PictureInPictureContract` and `FakePictureInPicture` in `testing.dart`.
- `NativePlayerBackend` (`package:mpx_player/native.dart`): Media3 ExoPlayer
  on Android and AVPlayer on iOS and macOS, drawing into textures and
  reading bytes through `http_bytes_cache`'s native reader. Sources come
  from the host (`PlayerSource`, best first; `PlayerSource.hls` and `kind`
  on Android, with `playlists`); a codec that failed on the device is
  skipped. Players pause when the app is hidden unless `backgroundAudio`
  is set. `PlayerDevice` and `PlayerDecoder` probe the hardware and gate
  prepared players.
- `NativePlayerBackend.watchSource` (`PlayerSourceWatch`:
  `AssetOutsideReader? Function(RangedRequest source)`) is opened per source
  a player reads and closed when it lets the source go, so the bytes it
  pulls count as the content's download
  (`AssetCacheScope.openOutsideReader`).
- Buffering: a player that has not played yet buffers only
  `NativePlayerBackend.preparedBuffer` ahead (about 2 s and 2 MiB), lifted
  at its first play. Android starts on 100 ms of buffered media (1 s after
  a stall).
- Playhead: the platform players report every 100 ms while playing
  (`NativePlayerSnapshot.sampledAtUs`), and the playhead slews onto each
  report at the measured rate, smooth through speed changes; seeks, pauses,
  loop wraps and large errors move it at once. Android applies a speed
  change at once and lowers the pitch slightly above 1x.
- Failures: a failure says where it came from and the platform players log
  the whole error; a failed state keeps its error. A watchdog fails a
  player that reports playing but stops for
  `NativePlayerBackend.stallTimeout` (3 s). `PlayerDiagnostics` is an
  opt-in lifecycle log. Players mark their way from lease to first frame in
  the timeline and system trace (`mpx.player <stage> <id>`) outside release
  builds.
- `PlatformStillDecoder` (`native.dart`): a fallback video decoder that
  draws a clip's first frame with the platform, for codecs the software
  decoder cannot read; register it with
  `DecoderRegistry.registerFallback(MediaKind.video, ...)`. Every request
  is answered (also after dispose) within 20 s, two run at a time on
  Android. `PlatformStillBackend` is its seam; `FakePlatformStillBackend`
  is in `testing.dart`.
- Feed: `FeedController`, `FeedSlot` and `FeedScope` play a feed inside any
  host scrollable; slots measure their visible share against every
  enclosing viewport (again when first painted and when their route is back
  on top), and the controller plans per frame and exposes each item's
  `FeedItemState` (`clip`, `released` past
  `FeedPolicy.heavyUnloadViewports`). In pager mode the most visible page
  plays. `FeedActiveItemRule.pick`, `FeedListPlanner`, `FeedPagerPlanner`
  and `FeedPager` (`itemCount`, `replan`, `held`, `muted`); items whose
  facts are unknown are neither played nor warmed. An active item the
  autoplay gate holds back (`FeedAutoplay.none`) gets no player; one that
  held a player keeps it paused.
- `FeedPolicy` (`list` and `pager` defaults, `boundPreload`,
  `initialMute`, `pausingLayers`, `preloadBackOffLayers`), `FeedItem`
  (`descriptor`, `downloadContext`), `FeedConditions` (`silenced`) and
  `FeedSignals` (network, power saving, thermal state, ringer).

## 0.0.1

- Initial package skeleton.
