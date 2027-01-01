# mpx_player

A player for mpx on the systems' own decoders (Media3, AVPlayer, the browser): a pool of video players with leases, picture in picture and feed playback modes, and one shared player for voices, round videos and music, with its queue and the system's media controls.

## Install

Not published yet. Depend on it from git:

```yaml
dependencies:
  mpx_player:
    git:
      url: https://github.com/itsezlife/mpx.git
      path: packages/mpx_player
```

## Usage

```dart
import 'package:http_bytes_cache/native_reader.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/native.dart';

final backend = NativePlayerBackend(
  readers: NativeRangedReaders(RangedBytes(store: store, client: client)),
  sourcesOf: (key) => [
    PlayerSource(
      RangedRequest(url: urlOf(key), cacheKey: BytesCacheKey('ranged-${key.encoded}')),
    ),
  ],
);
final pool = PlayerPool(
  backend: backend,
  budget: (await backend.device).budget,
);
final lease = pool.lease(const MediaKey.remote('42'))..play();
// In the tree: PlayerView(lease: lease, standIn: thumbnail)
lease.release();
```

An HLS source lists before its MP4 fallback:
`PlayerSource.hls(RangedRequest(url: playlistUrl, cacheKey: streamKey))`.
Android plays it through the same cache: playlists are resolved through
`playlists` (an `IBytesResolver` over the store the readers serve) and
revalidated by HTTP rules, segments are read natively, each keyed by its
URL under the stream's key. Apple players skip it for the next source.

Tests use `FakePlayerBackend` from `testing.dart` instead.

### Voices, round videos and music

An app has one `SharedPlayer`, above its screens. What plays goes on when the
view that started it is gone.

```dart
final sounds = SoundPolicies.of(platform);
final player = PolicySharedPlayer(
  backends: PlayerBackends(
    table: PlayerEngineTable.of(defaultTargetPlatform),
    backends: {PlayerEngineKind.system: backend},
  ),
  // The app's one, also given to its PlayerPool and its backends.
  arbiter: arbiter,
  policy: SharedPlayerPolicy.of(platform),
  routes: sounds.routes,
  transfers: transfers,
);
player.play(voice, queue: PlaybackList(voices));
// A row: player.watch(voice.key). A bar: player.foremost.
```

Tests of views use `FakeSharedPlayer`.

#### The level and the volume keys

```dart
// Loudness and bands, read only while it is listened to.
ValueListenableBuilder(
  valueListenable: player.voice.level,
  builder: (context, level, _) => Blob(loudness: level?.loudness ?? 0),
);

// Which video on the screen a press starts; true keeps the volume as it is.
final keys = KeyboardVolumeKeys();
keys.addListener(() {
  final row = player.volumeKeyPressed(rowsOnScreen());
  if (row != null) open(row);
  return row != null;
});
```

#### The system's media controls

A `NowPlayingPublisher` shows the slot of `player.foremost` on a
`NowPlayingSurface`, the system's controls of one platform. The package has
`AppleNowPlayingSurface` for iOS and macOS, `AndroidNowPlayingSurface`,
`WindowsNowPlayingSurface`, `LinuxNowPlayingSurface` and `WebNowPlayingSurface`
for a browser (`WebNowPlayingSurface.inBrowser()`).

```dart
final publisher = NowPlayingPublisher(
  player: player,
  // Each is null on the platforms of others.
  surface: AndroidNowPlayingSurface.open() ?? AppleNowPlayingSurface.open()!,
  // Title, performer and cover; it notifies when the cover comes later.
  detailsOf: (item) => library.detailsOf(item.key),
  onOpen: (item) => router.show(item.key),
);
publisher.setLocked(locked: true); // when the app has a lock of its own
```

What is shown and offered is `NowPlayingPolicy.of(platform)`; replace a part with
`copyWith`. On iOS the preset shows music alone; this shows voices too, with a
skip and a speed:

```dart
final policy = NowPlayingPolicy.$IOS.copyWith(
  controls: {
    ...NowPlayingPolicy.$IOS.controls,
    SoundKind.voiceMessage: {
      NowPlayingControl.playPause,
      NowPlayingControl.skip,
      NowPlayingControl.speed,
    },
  },
);
```
A new surface runs `NowPlayingSurfaceContract` from `testing.dart`.

On Linux the desktop has to be told who the app is, and finds its icon by its
desktop file. A Flatpak and a Snap need the permission to own a player's name on
the session bus (`--own-name=org.mpris.MediaPlayer2.<app id>`, the `mpris` slot):

```dart
LinuxNowPlayingSurface.open(
  const LinuxNowPlayingApp(identity: 'My app', desktopEntry: 'com.example.app'),
);
```

The position in the panel of Windows can be dragged, as on the other systems; a
host that does not want it takes `NowPlayingControl.seek` out of
`NowPlayingPolicy.$Windows`. On every system a seek is offered only while the
item's length is known.

Windows names the app by its executable. A click on the entry asks the host to
open the item (`onOpen`), which brings its own window to the front.

On Android the entry is a notification, and an `AndroidNowPlayingLook` has its
icon, buttons, words and channel, and how long the app is kept awake after a
pause:

```dart
AndroidNowPlayingSurface.open(
  look: const AndroidNowPlayingLook(
    icon: 'ic_note', // a drawable of the app
    staysFor: Duration(minutes: 5),
  ),
);
```


A `PlaybackList` plays the items it is given. A longer list comes from a
`PlaybackQueueSource` the app implements over its data:

```dart
player.play(
  voice,
  queue: PlaybackSourceQueue(source, policy: PlaybackQueuePolicy.of(platform)),
);
```

`slot.setOrder` and `slot.setRepeat` hold for the queues to come; the app sets
them again at its next start.

What the player remembers and reports goes through seams of the app, each
optional: a `PlaybackStore` (speeds, and where long items were left), a
`PlaybackListenedSink` (an item was played) and a `PlaybackHeardSink` (which
parts of it were heard).

#### In a browser

The backend is `WebPlayerBackend`, one for the page:

```dart
final page = WebPlayerBackend.inBrowser(sourcesOf: sourcesOf, codec: codec)!;
final backends = PlayerBackends(
  table: PlayerEngineTable.of(
    defaultTargetPlatform,
    hasOpus: WebPlayerBackend.hasOpus,
  ),
  backends: {
    PlayerEngineKind.element: page,
    PlayerEngineKind.decodedElement: page.decoded,
  },
);
```

Its engines share one element of a sort, so of two only one plays. A video of
another server, and a voice louder than its file, need that server's CORS
headers.

#### A library for a car

A `PlaybackLibrary` has what the app plays found and started on a car's screen:
the host's folders, each over a `PlaybackQueueSource`. It shares the entry's
session. Android only, and while the app's Flutter engine runs.

```dart
final library = PlaybackLibrary(
  source: folders, // a PlaybackLibrarySource of the host
  detailsOf: (item) => songs.detailsOf(item.key),
  onPlay: (item, from) => player.play(item, queue: PlaybackSourceQueue(from)),
);
AndroidNowPlayingSurface.open(library: library);
```

A source that notifies and answers with no folders closes it, as for a locked
app. Only the apps of `AndroidNowPlayingSurface.browsers` see it, a car's by
default. A new source runs `PlaybackLibrarySourceContract`.

### Platform setup

- Apple plays progressive MP4 and QuickTime (no WebM, no HLS yet), and MP3, M4A
  and FLAC.
  Android also plays WebM, Matroska and HLS.
  Background audio, and the entry on the lock screen, need the `audio`
  background mode in the iOS app's `Info.plist`; macOS needs nothing. A cover by
  its address is fetched by the system's client: `http` needs an App Transport
  Security exception, and a sandboxed Mac app `com.apple.security.network.client`.

```xml
<key>UIBackgroundModes</key>
<array>
  <string>audio</string>
</array>
```

- Android picture in picture needs
  `android:supportsPictureInPicture="true"` on the activity.
- Android keeps an app playing out of sight only with the service of
  `AndroidNowPlayingSurface`, declared in the app's manifest. Its entry needs no
  notification permission. What a tap on the entry opens reaches the app where its
  activity is `singleTop`, as Flutter's template has it. The player lives in the
  Flutter engine: an app that is to play on after it was swiped away keeps its
  engine itself.

```xml
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK" />
<service
    android:name="dev.mpx.player.MpxPlaybackService"
    android:foregroundServiceType="mediaPlayback"
    android:exported="true">
  <intent-filter>
    <action android:name="androidx.media3.session.MediaSessionService" />
  </intent-filter>
</service>
```

  An app with a `PlaybackLibrary` adds two actions to that filter, and a car's
  mark to its `<application>`:

```xml
<action android:name="androidx.media3.session.MediaLibraryService" />
<action android:name="android.media.browse.MediaBrowserService" />

<meta-data
    android:name="com.google.android.gms.car.application"
    android:resource="@xml/automotive_app_desc" />
```

```xml
<!-- res/xml/automotive_app_desc.xml -->
<automotiveApp>
  <uses name="media" />
</automotiveApp>
```

### A feed in your own list

Wrap each cell in a `FeedSlot`; the controller decides from what shows.

```dart
final feed = FeedController(itemCount: items.length, itemOf: (i) => items[i]);

FeedScope(
  controller: feed,
  child: ListView.builder( // or a CustomScrollView, GridView, PageView
    itemCount: items.length,
    itemBuilder: (context, i) => FeedSlot(
      index: i,
      child: ValueListenableBuilder<FeedItemState>(
        valueListenable: feed.stateOf(i),
        builder: (context, state, _) => MyCell(playing: state.playing),
      ),
    ),
  ),
);
```

Pass `FeedPolicy.pager()` and a `PlayerPool` for one playing page with
warm neighbours (`state.lease`).

## Features

- Player pool keyed by `MediaKey`; leases share one player, so hand-offs
  keep position and buffer
- One immutable `PlayerState` per player; the playhead is read per frame
- `PlayerBudget` of playing and prepared engines, coldest released first
- `PlayerView` with a stand-in until the first frame
- `NativePlayerBackend` (`native.dart`): Media3 ExoPlayer on Android,
  AVPlayer on iOS and macOS, each into its own texture, reading bytes
  through `http_bytes_cache`'s native reader; HDR tone-mapped to SDR. Its
  sources (`PlayerSource`) are in `mpx_player.dart`, which web code may import
- `PcmPlayerBackend` (`native.dart`): Ogg/Opus voices and music on iOS and
  macOS, whose own player does not read them. The host gives it a codec
  (`LibopusCodec` of `mpx_opus`), its `RangedBytes` and its arbiter; register it
  as `PlayerEngineKind.pcm` in `PlayerBackends`. Given
  `NativeRangedReaders` too, a file plays while it arrives; without them it is
  read whole first. On Windows and Linux it plays WAV, MP3 and FLAC too, through
  the app's one device layer (`layer:`, `plainFiles:`); not heard there yet
- `WebPlayerBackend`: the page's own media elements, with the video's frames
  drawn by Flutter
- `PlayerDevice`: the hardware probe and the prepared-player gate
  (`PlayerDevice.budget`); a codec whose decoder failed is skipped next time
- `PlayerPool.openFrames`: single frames of a key at any time and size, for a
  trim strip, a cover or a paused picture, without moving its player
- `PlatformClipSounds`: the sound of a clip as samples at the file's own rate, for
  a speech recogniser. Read in pieces, but on the web, which holds it whole
  (11.5 MB a minute for one channel); Linux has no decoder for it
- Picture in picture (`PlayerPool.startPictureInPicture`) and background
  audio
- Sound under `mpx_core`'s `SoundArbiter`: a new audible player pauses the
  previous, a call pauses it and gives it back. An app that also plays or
  records in other ways gives the pool its own arbiter
  (`PlayerPool(arbiter:)`); without one the pool has `VideoSound.arbiter`
- `FakePlayerBackend` and the `PlayerEngine` and `PictureInPicture` contracts in `testing.dart`
- `FeedPolicy`: the 25 feed knobs with defaults per mode;
  `FeedListPlanner` decides what a list plays, shows in view and preloads
- `FeedPager`: the pager mode; the page shown plays with sound, neighbours
  keep prepared players inside the budget, a swipe takes one over
- `FeedSignals`: network, power and heat from the host's own listenables
- `FeedController` + `FeedSlot`: the feed inside any scrollable (lists,
  grids, slivers, pagers, nested lists); each item's decision is a
  `ValueListenable<FeedItemState>`

## Licensing

On iOS and macOS the package builds Sonic, a speech stretch under the Apache
2.0 licence, unchanged. Its text is in this package's `LICENSE`, so Flutter's
licence page shows it. `native/pcm/tool/vendor.sh` fetches the sources again.

## Docs

- [Spec](../../docs/spec.md)
- [Package topology (ADR 0001)](../../docs/adr/0001-package-topology.md)
- [ADR 0004](../../docs/adr/0004-player.md)
