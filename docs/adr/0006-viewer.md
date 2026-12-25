# ADR 0006: The fullscreen viewer

The viewer in `mpx_ui` is one fullscreen viewer structure driven by three pure
policies: `$Android`, `$IOS` and `$Desktop`. Each platform follows its own
client by default (Android from the Android client, iOS from the iOS
client, macOS from the desktop client); a host may pick any policy on any
platform. The host supplies a gallery source and an origin bridge, the actions
per item (save and share among them) and the caption builders. The package
draws the bars, menu and caption, and owns speed, quality, PiP and rotation.
On macOS the viewer is an in-app overlay over the whole app window.

**Status**: Accepted (decided with the maintainer 2026-11-10)
**Relates to**: 0001, 0004, 0010
**Amended**: 2026-11-14, composable pieces (ticket 50); 2026-11-17, loading
stages (ADR 0010); 2026-11-18, the gallery pager and its gestures; 2026-11-23,
the seek bar as a piece of its own

## Context

The map requires the viewer and everything around it to match the platform clients
1:1. The three clients ship three different viewers: different
open/close transitions, dismiss gestures, zoom, double-tap seek, auto-hide
timings and PiP. "1:1" therefore needs one canon per platform or a shared one.

## Decision

### Canon

| Platform | Client | Policy |
| --- | --- | --- |
| Android | The Android client | `ViewerPolicy.$Android` |
| iOS | The iOS client | `ViewerPolicy.$IOS` |
| macOS | The desktop client | `ViewerPolicy.$Desktop` |

The policies are pure Dart values (the `$Mobile` / `$Desktop` shape used for
selection policies): gestures, transitions, constants, auto-hide, loop rule,
speed persistence, PiP flavour. No platform reads.

### What the policies hold

Constants with file and line: research `04-viewer-anatomy`.

| Behaviour | `$Android` | `$IOS` | `$Desktop` |
| --- | --- | --- | --- |
| Open from the bubble | Hero morph, 200 ms (clip and radius); chat behind scales to 1.1 | Two bubble snapshots + bounds reveal, 0.21-0.25 s spring; background fades in 0.15 s | None; the overlay shows |
| Dismiss | Either way, past H/6, no velocity; background alpha floor 127 | Either way, past H/4 or \|v\| > 1 pt/ms; swipe up may start PiP | Click anywhere off the controls |
| Zoom | Double tap 3x around the point; pinch 1-3 | Fit, max(fill, 3x min), 4x for tiled originals | Integer steps to 8x plus fit |
| Double tap on video | ±10 s in the outer thirds (duration > 15 s) | ±15 s, split at 0.3·W | Fullscreen toggle |
| Controls on open | Visible; video hides after 3 s | Hidden for video, shown for photo | Visible |
| Auto-hide | 3000 ms (1000 if not autoplayed) | 4.0 s | 1100 ms wait, 600 ms fade |
| Speed | Slider 0.2-3.0 + presets 0.2-2.0 | Slider 0.2-2.5; hold = +1x | Slider 0.5-2.5; hold 200 ms = 2x |
| Speed persistence | Per item | Shared across items | Global |
| Loop | Video ≤ 30 s, or saved toggle | ≤ 30 s | Silent video loops |
| Seek preview | Yes, 150 dp long side | Yes, fit 160x90 | No |
| PiP | Own floating window + system PiP | System `AVPictureInPictureController` | System `AVPictureInPictureController` on macOS (the desktop client's own 320 px window needs multi-window) |

**Loading** (`ViewerPolicy.loading`, ADR 0010):

| Value | `$Android` | `$IOS` | `$Desktop` |
| --- | --- | --- | --- |
| control | 64, spinner for photos | 50, black 0.5 | 50, photo progress after 350 ms |
| buffering | after 500 ms, 200 ms fade | after 500 ms | after 500 ms, 500 ms fade |
| status | central page only | central page only | central page only |
| player fade-in | 200 ms (100 handed over) | 100 ms | 0 |

### Host seams

| Seam | Contract |
| --- | --- |
| `GallerySource` | Indexed; loads both ways; total count for "5 of 120". A `Listenable` with `count`, `itemAt(index)` (null while not loaded) and `loadAround(index)`; items are `GalleryItem(key, kind, size, descriptor)`; a descriptor given reaches the pipeline before the page attaches |
| `OriginBridge` | For any index: rect, corner radius and clip (`GalleryOrigin`), and the bubble's current frame (`frameOf`, a `ui.Image` the caller owns: each call hands out a clone, so the bridge freeing its copy never frees one the viewer paints; the viewer keeps its copies for the item and its neighbours and frees the rest). Contract suite: `OriginBridgeContract`. When the viewer closes on another item, `reveal(index)` gives the host a chance to build an origin it has not built; the list is never scrolled to an origin it has (it flies to where the item is, or fades when it shows nothing); `setHidden(index, hidden:)` hides the bubble while the viewer's copy covers it |
| Actions | The host supplies the action set and handlers per index (`ViewerAction`: label, icon, handler, in the bar or the menu) |
| Files | A host callback `openFile(key) -> ViewerFile?` (`path`, `release`); the host wraps the bytes cache's file lease in it, so `mpx_ui` takes no cache dependency. The viewer releases files an action opened when the action completes |
| Caption and author | Builders; rich text stays on the host's side |
| Tokens | Colours and typography from the host (`ViewerTokens`, defaulting to the Android values); no `chrome_foundation` dependency |
| Backdrop | The viewer reports the scale the host draws its surface at (`onBackdropScale`); it cannot reach the surface itself |

The viewer knows nothing about chats or messages.

### Composable pieces

A host opens the viewer from any list without writing a bridge, and uses its
pages in its own screens. `MediaViewer` stays the assembled default.

| Piece | Contract |
| --- | --- |
| `ViewerOrigin`, `ViewerOriginScope` | An origin wraps a thumbnail anywhere and registers by gallery index or `MediaKey`; the scope implements `OriginBridge` for them (`bridgeFor(source)` resolves keys through the viewer's gallery). Rect from the origin's own box in global coordinates; clip = the intersection of every enclosing `RenderAbstractViewport`; no place when fully clipped or not painted, so the viewer falls back to the fade; the frame is the origin's `RepaintBoundary` read synchronously when asked; the one read as the origin is hidden is kept, per gallery and index, until the origin shows again, since a hidden origin paints nothing to read; hidden = opacity 0 while laid out; `reveal` does nothing for a built origin (no scroll: the close flies to the part that shows, or fades), else the host's `onReveal(index)`, then one frame; hand-back and start position are callbacks on the origin. A host may still pass its own bridge |
| `ViewerController` | Attached while a viewer is mounted: `index`, `isOpen`, `controlsVisible` (settable), `videoLease`; `jumpTo`, `animateTo`, `resetZoom`, `close`. Notifies on item, open state, controls and lease changes |
| `MediaViewer.show` | Pushes the transparent route; without a bridge it uses the closest `ViewerOriginScope`, without a policy `ViewerPolicy.forPlatform` |
| `ViewerPhotoPage` | Embeddable: dismiss drag, max zoom, content size and the zoom callback are optional; a host pager stops paging while it reports a zoom. Under a `GalleryPageScope` it is that pager's `GalleryPageGestures`; alone it runs the gallery's gesture owner itself, paging off |
| `GalleryPager` | The viewer's pager, public for any host (the feed pager uses it): count, page builder, axis, gap, physics, transition, tap rules, keep-alive, dismiss claim and callbacks, text direction; `GalleryPagerController` (`page` lands with the settle, continuous `position`, `animateTo`, `jumpTo`, `nextPage`, `previousPage`) |
| `ViewerVideoSession`, `ViewerVideoPage` | The session is the video logic (lease, loop and end rules, auto-hide, seek, speed, quality, double-tap seek, held press) that `MediaViewer` and the page share; the page is a photo page over the player with the policy's controls, playing only while `active` |

### Configuration

Every behaviour is a field of `ViewerPolicy`, a full value per platform
(`$Android`, `$IOS`, `$Desktop`). A host changes one with `copyWith`, which
the policy and every value in it have, and sets it for the viewers below a
`ViewerPolicyScope`, whose function receives the platform's default policy and
returns the policy: a change relative to the platform, or a whole
replacement. A viewer follows its own `policy`, else the closest scope's,
else the default policy of the theme's platform (`ThemeData.platform`, so a theme
that overrides the platform gets that viewer). Anything a host does not set
stays the platform's.

Rejected: a mirror class of nullable fields merged over the platform's
policy. It is a second copy of every field to keep in step with the first,
and a second place a value could come from; with `copyWith` the policy stays
the one source of truth.

### macOS form

| Area | Decision |
| --- | --- |
| Form | An in-app overlay over the whole app window, with the desktop client's behaviour: background click closes, keyboard shortcuts, desktop controls and zoom steps |
| Fullscreen | Puts the app window itself into fullscreen |
| PiP | The system `AVPictureInPictureController` on the player |
| Windows | No multi-window Flutter in v1 |

### Chrome and built-in actions

The package draws the top bar, bottom bar, menu, caption area and group
thumbnail strip in each platform's layout. Speed, quality, PiP and rotation are
the package's own actions.

| Action | Owner |
| --- | --- |
| Speed, quality, PiP, rotation | Package |
| Save, share | Host, on every platform: permissions, gallery and share plugins are the app's choice. The package hands the host the cached file (`ViewerActionRequest.file`, a `ViewerFile` over the bytes cache's file lease) and the current frame (`frame()`, the picture as shown); the example implements both |

### Playback

Video plays through the player pool and the audio owner (ADR 0004); opening
from a bubble is the hand-off there. GIFs loop muted with no controls on the
software path.

An animation's page binds the spec the bubble binds (`AssetPresets.animation`,
ADR 0003), so it draws the bubble's own entry: one playback in two places.
An item whose bubble is gone gets its own entry at the same spec.

While the player plays a video with sound, the bubble's loop of it never
plays underneath: it stands still on its frame
(`AssetCacheScope.holdPlayback`), one decode of the content at a time, as on
every platform. The page shows that frame until the player's first, and the
morph carries the player's picture both ways. The platforms differ on the
rest, so these are policy values (`ViewerVideoRules`):

| Value | `$Android` | `$IOS` | `$Desktop` |
| --- | --- | --- | --- |
| `start`: where the player of a video with sound starts | `beginning` | `beginning` | `beginning` |
| `originReturn`: the bubble's loop on close | `atPlayer` | `restart` | `atPlayer` (unconfirmed) |
| `loopOpen`: an animation on open | `continues` | `restart` | `continues` |

- `start`: no platform starts a video with sound at the bubble's position;
  each starts at the beginning or at a place it saved. `origin` (the
  origin's `GalleryOrigin.position`, else the loop's position in the cache)
  stays an option. A saved place is the host's data, not policy:
  `MediaViewer.videoStartOf` gives one, `onVideoLeft` reports where the
  viewer left the item.
- `originReturn`: `atPlayer` hands the player's position back
  (`OriginBridge.handBack`) and seeks the loop there
  (`AssetCacheScope.seekPlayback`), showing the player's last picture until
  the loop's own frame there is drawn; the silent clip seeks for real (ADR
  0003). The player is paused as the close begins, so it stands on the frame
  the loop is handed through the flight (a player that played on would land
  on a frame the loop does not have, and the loop would step back). `restart` plays the loop from its first frame; `whereItPaused`
  goes on from its frame.
- `loopOpen`: `continues` shares the bubble's playback; `restart` shares it
  and starts it over as the viewer opens and closes; `own` plays an entry of
  the page's own from its first frame.

The web has no policy of its own yet: `ViewerPolicy.forPlatform` takes the
platform the browser runs on. The web client behaves like the desktop for
input and differs elsewhere (speeds up to 5x, loops under 60 s, a drag that
pauses and seeks live, its own playback of an animation from frame 0); it
needs a policy of its own.

The morph runs between the picture as the origin shows it (`GalleryOrigin.fit`:
the origin's box when it covers it, the part it fills when it shows the
picture whole) and the picture fitted into the viewer, at the content's own
proportion: the item's size, else the picture a cache entry of it draws
(`AssetCacheScope.pictureSizeOf`), else the player's, else the origin's frame
or box.

### Downloads on a page

- The page shown asks for its content while it shows it
  (`AssetView.requestsDownload`, ADR 0010): opening the viewer, or paging
  to a photo or an animation, is the user's request to see it, whatever the
  auto-download policy said in the list. A video asks only when it is the
  item the viewer opened on, known by its content (`MediaKey`), not by its
  index, which moves when the source learns of items before it; a video
  paged to follows the policy (a player streams it, else the page offers
  the download). The neighbours follow the policy.
- **Viewer-close rule**: a page's request ends with the page. A download
  only it started stops on close or paging away, keeping its bytes, and the
  origin's tile offers the download with them. A download the user asked
  for (the page's download control) is the user's: it goes on after the
  viewer closes, with no surface attached, until the content is whole,
  cancelled or failed, and the tile shows it. A cancel wins over the
  page's request.
- The page's status (`ViewerPageStatus`) reads the content's one transfer
  through an entry of the page's spec. It reads without side effects; the
  photo-progress delay and the `shows` signal change only when the status
  does, and a change heard while another widget builds is shown after
  that frame. A video has one centre control: the download radial until
  the player's first frame, the buffering spinner held back while it shows.

The origin's frame (`OriginBridge.frameOf`) is the page's placeholder and
outranks the content's preview and thumbnail until the first frame. Without
it the page shows the preview, then the thumbnail, fitted to the media's
proportion on the black page. A page never shows a box. Content with
transparency fades its stand-in out as it rises (ADR 0010).

### Gallery pager and gestures (amendment 2026-11-18)

The viewer pages on `GalleryPager` (`mpx_ui/lib/src/gallery/`), not
`PageView`: the stock pager's drag recognizer and each page's scale
recognizer raced for the arena, so a vertical swipe could start the page and a
zoomed picture could never hand on at its edge.

**One gesture owner.** `GalleryGestureRecognizer` is the only drag and scale
recognizer over the media. It decides once, on the straight line from the
down point, and the first rule that holds locks for the gesture:

1. a second finger, on a page that zooms, while no neighbour shows past 5 px:
   pinch;
2. one finger on a zoomed picture, past the tap slop: pan;
3. else the dismiss claim (tested first), then the page claim.

The distance that decided is swallowed: the picture does not jump. A touch
that never decides is never claimed, so the gallery's one
`GalleryTapRecognizer` beside it, and controls inside the pages, get it.
Controls that must never page or dismiss (the seek bar, the bars, the speed
panel) sit above the pager as siblings, outside its arena.

**Hand-off.** A zoomed picture takes a pan until it is pinned at its edge
toward a page that exists; the pager takes the rest, and the pan brings the
pager back to rest before the picture moves again. The release then follows
the pager's rule (by distance only where the policy says so). Toward a side
with no page the picture follows past its edge, damped, and snaps back. A
vertical pan of a zoomed picture never dismisses. The page left resets its
zoom when the settle lands.

**Taps.** One tap recognizer per pager: the single tap waits for a second
press only where a double tap does something (a photo's zoom, a video's
seek), and the double tap fires on the second press; side strips page at
once; a held press the page takes (a video's speed-up) wins the arena, so
its moves page and dismiss nothing.

**Values** (`ViewerPolicy.pager`, `transition`, `taps`, the zoom and dismiss
fields):

| Value | `$Android` | `$IOS` | `$Desktop` |
| --- | --- | --- | --- |
| Page claim | `\|dx\| > \|dy\| + 12` | 10 pt slop, more across than down | none (instant) |
| Dismiss claim | 30 px, twice as vertical | 10 pt slop, more down than across | none |
| Transition | stack: next under, 0.7 to 1, fading; previous over | strip, 0.16 parallax | instant |
| Gap | 15 | 40 | 0 |
| Ends | a third of the drag | rubber band (0.55) | hard |
| Release | a third, or 650 px/s; distance only while zoomed | half, or 300 pt/s (platform snap, approximated) | n/a |
| Settle | 250 ms, decelerate | 400 ms critically damped spring (platform deceleration, approximated) | 0 |
| Touch during a settle | ignored | catches it | n/a |
| Side taps | `min(135 px, W/8)`, below the bars, on lift | none (off by default) | 90 px strips clear of 47 px bars, on press |
| Single tap waits | 300 ms (40 ms minimum gap, 100 px slop) | 160 ms | 300 ms, where a double click acts |
| Pinch | focal fixed at the start, no live limit, snap on release | focal follows, two-finger pan, bounce past the limits | trackpad: a step per 0.25 of scale |
| Zoomed fling | yes, within the bounds | yes | none (a mouse drag pans, clamped) |
| Video double tap | seek, middle zooms | seek, never zooms | fullscreen |
| Held press | 300 ms, video of 8 s or more, right two thirds: 2x | 300 ms, right 60%: +1x | 200 ms: 2x |

Desktop: the arrows and a wheel notch switch one item at once (Home and End
do nothing, as usual); a trackpad's vertical pan pages every
120 px, its horizontal swipe goes once past 17.5 px of a fifth of the pan;
Ctrl with the wheel or a trackpad pinch zooms at the cursor; a click
anywhere off the controls closes, on a video it plays or pauses; the cursor
is a hand over a strip that pages, a move cursor while a zoomed picture pans,
and hidden with a video's controls.

Two values were wrong before and are fixed: `$Android.dismissDownOnly` is
false (the drag's absolute offset is read) and
`$IOS.dismissFraction` is 1/4 (a scroll content three
heights tall is divided by 12).

Kept: the origin morph, the loading stages and the one centre control, the
neighbours' preparation once a settle lands (`onPageChanged` fires then, as
both mobile clients switch their item after the settle), the chrome.

RTL: media never mirrors the gallery, so the viewer pages left to
right in any locale; `GalleryPager.textDirection` mirrors the order for a host
that asks. Semantics: the pager exposes scroll actions for the next and
previous page.

Not covered yet: the desktop trackpad swipe's arrow bubble (the commit rule
is there, the visual is not); the Android hold's back-seek on the left third
and the hold-and-drag speed scrub; a long-press or right-click menu (no
mobile client has one; the desktop's right click is open); the desktop
touchscreen swipe.

Rejected: a scale recognizer per page beside a pager drag recognizer (the
race above); nested scrollables imitating the iOS structure (three
`Scrollable`s would race the same way, and the other platforms are not
nested); a strip for every platform (the Android client stacks its pages).
Evidence, with file and line in the clients: research
`media-viewer-gestures` (chat_scroll_view `.scratch`).

## Why

- Users of each platform know their own client. A single canon would look
  foreign on two of three.
- The differences are values and gesture rules, not structure, so one viewer
  with three policies costs far less than three viewers.
- Pure policies are testable as values and let a host choose, say, the iOS
  feel on Android.
- An in-app overlay keeps macOS on the same structure as mobile; a separate OS
  window waits on Flutter multi-window.
- Save and share need permissions and plugins each app chooses differently;
  the package keeps no plugin dependency for them.
- The two seams are the minimum a viewer needs from a list: what to show, and
  where it came from.

## Rejected

| Alternative | Why not |
| --- | --- |
| One canon for all platforms | Foreign on two platforms; the map asks for 1:1 |
| Three separate viewers | Duplicates paging, zoom, chrome and playback |
| The viewer knowing the chat (message ids, scroll controller) | Breaks the portable surface |
| Host-drawn bars and menu | Each host would redo the platform layout |
| Policy as platform-forked code (`_vm`/`_js`) | The differences are not native |
| A separate OS window on macOS in v1 | Needs Flutter multi-window |
| Built-in save and share | Pulls gallery, share and permission plugins into the package |

## Consequences

- Three sets of motion and gesture tests, one per policy.
- The origin bridge asks hosts for the bubble's current frame; chat_scroll_view
  provides it from the core's binding.
- The macOS `$Desktop` policy departs from its client in form and PiP: no
  separate window, no own PiP window.
- Hosts implement save and share; the example shows how.
- Strings for built-in actions (speed, quality, PiP, rotation, "N of M") need a
  host-supplied strings object.

### Implemented as (tickets 36-38)

`ViewerPolicy` grew `openStyle` (`morph` / `reveal` / `appear`),
`backgroundFadeDuration`, `dismissDrag`, `dismissVelocity`,
`backgroundFadeDistance`, `backgroundClickCloses`, `zoomRule`
(`fixed` / `fill` / `steps`), `doubleTapEdgeInset`, `controlsHideDuration`,
`desktopInput` and `video` (`ViewerVideoRules`: controls on open, auto-hide,
`ViewerDoubleTapSeek`, double tap for fullscreen, `ViewerSpeedRule`,
`ViewerHoldSpeed`, the loop rule, the seek-preview box). `$IOS` and
`$Desktop` sit beside `$Android`. Video plays through `MediaViewer.players`
(the item on screen holds a playing lease from before the open morph's
first frame; with `ViewerVideoRules.prepareNeighbours`, on by default,
the video items beside it hold paused, prepared leases while the viewer
is open, up to the pool's prepared budget, the next first, once the item
shown has its first frame), hands off from the origin
(`GalleryOrigin.position`, `OriginBridge.handBack`), and is drawn under
`ViewerVideoControls`. Fullscreen on desktop is the host's window through
`MediaViewer.onFullscreenChanged`; the package takes no window plugin.

## Open in implementation

- Desktop colour values and fade/slide durations: the toolkit's style and
  palette files are absent from the checkout.
- Android open/close interpolators are unset in source (framework default
  inferred).
- Quality list source: answered as a host callback,
  `MediaViewer.qualitiesOf(index, item) -> [ViewerQuality(label, key)]`;
  choosing one leases the other key at the same position.
- The strings seam's shape: `ViewerStrings` (chrome) and
  `ViewerVideoStrings` (controls) for now; one strings object later.
- Desktop zoom below the fitted size (the desktop client goes down to 1/8 of the
  picture's pixels) is not offered: steps start at fit.
- Instant-view galleries, stories and secret media: not covered.

## Provenance

Planning tickets `04`, `11`, `22` (macOS form, save and share); research `04-viewer-anatomy`
(every constant with file:line, divergence table, gaps). The iOS gallery
sources are read with `git show HEAD:` in the sparse checkout.

## Related

ADR 0004 (pool, audio owner, hand-off, PiP plumbing).

## Amendment 2026-11-23: the seek bar as a piece of its own

The seek bar was a private part of `ViewerVideoControls`, and a surface that
wanted the viewer's bar (a reels page along its bottom edge) had to copy its
rules. It is now two public pieces in `mpx_ui`, by the headless-behaviour rule
of the package:

| Piece | Role |
| --- | --- |
| `ViewerSeekController` | The rules, with no widget: the playhead read from the lease each frame while it plays, a preview that a finger moves, the seek made once when the finger leaves (not one per touch event), the length from the player else the host's |
| `ViewerSeekBar` | The skin: the track, the buffered ranges, the progress and the thumb, dragged or tapped, drawn as a `ViewerSeekBarStyle` says (track and thumb sizes, where the track sits in the touch target, how faint the rest is) |

The viewer's controls use both with the default style, which is the bar as it
was; the time and the preview frame stay the controls', read from the same
controller. A reels page uses them with a hairline style and holds its pager
while the preview is set.

## Amendment 2026-11-23: speed, system bars and the cell that follows the page

Three decisions from running the viewer in a messenger-like feed:

- **Speed is a cycle and a menu.** The panel with a slider under the caption
  was a prototype. A button beside the seek bar goes through
  `ViewerSpeedRule.cycle` (1x, 1.5x, 2x); every other speed
  (`ViewerSpeedRule.presets`, 0.25x and 0.5x among them) and the qualities
  are in a settings menu opened from a button under the top bar. No free
  slider: a speed is one of a list.
- **System bars are the viewer's while it is open.** `MediaViewer.systemBars`
  hides the status bar (`ViewerSystemBars.hideStatusBar`, the default) with
  the controls and restores it edge to edge when the viewer closes. The
  navigation bar stays clear and the pictures run under it; the viewer's
  scrim (the bars' fill) draws over it with the controls, and the picture
  shows through without them. The controls (the video
  bar, the caption) sit above it.
- **The surface's hidden cell follows the page.** The origin of the item on
  show is the one hidden; paging hides the new one and shows the one left, so
  a close onto another item flies from an empty place to its cell.

## Amendment 2026-11-23, second pass: the chrome as one block

Read against the platform viewers:

- **Only the status bar goes** (`ViewerSystemBars.hideStatusBar`, the
  default). The platform hides the status bar with its controls and keeps
  the navigation bar (it hides that only in landscape with side insets);
  `hideAll` is for a host that wants the immersive mode.
- **The caption is a scroll view.**
  It fills the room between the top bar and the video controls; its text
  starts as low as five lines (two in landscape) and scrolls up over the
  picture, the box behind it following the text. A pull past an end gives
  (a finger's move followed by `1 - |over| / room` of itself, the room being
  the space above the text at rest, as in a nested scroll; the spring is `BouncingScrollPhysics`': stiffness 100, no bounce of
  its own) also when
  all of the text shows and there is nothing to scroll; its edges fade (12 px) while there is more text.
  Touches above the box fall through to the picture. A first design that grew
  a box and then scrolled the text, with a hand-made rubber band, let a pull
  take the text far up; it is gone.
- **The chrome fades in with the open morph** (alpha 0 to 1 over the 200 ms), not when it ends.
- **One block hides.** The caption, the strip and the video bar slide by
  `controlsSlide` over the same duration and curve, so there is never a gap
  between their containers while the controls go.
- **The settings button is in the top bar**, with the overflow button, not
  under it; the panel opens under the bar at its right edge. A menu or the
  settings keeps the controls shown (`ViewerVideoSession.hold`): the
  auto-hide wait starts again when they close.

## Amendment 2026-11-25: touches keep the controls, and a zoomed close

Read against the platform viewers:

- **One touch-level rule keeps the controls.** The 3 s hide is cancelled on
  every touch down on the viewer (a tap, a drag, a pinch, the seek bar, the
  caption, the thumbnails) and scheduled on the last touch up, only while a
  video plays with the controls shown; a menu that is open and a caption
  scrolled away from its start veto the hide. One listener over the whole
  viewer (`ViewerVideoSession.touchDown` / `touchUp`) does it, and the
  session's `hold` for the menus and the caption, in place of each control
  telling the session of its own touches.
- **A zoomed close flies from the picture as it is drawn.** There is
  no zoom-out step on close: the zoomed, panned rect is the start of one
  200 ms motion to the thumbnail. The close takes the fitted rect scaled by
  the page's zoom and moved by its pan as its start.

- **The chrome's parts change with the item, and a host can change how.** The
  viewer animates its title and counter (320 ms, ease-out-quint, an 8 px
  slide that follows the direction of the change) and crossfades its caption
  (200 ms), and animates the rest not at all, by default, through
  `ViewerChangeSwitcher`. Each part has a `ViewerChrome` transition a host may replace or turn off
  (`ViewerChangeTransition.none`); the mechanism is public.
- **The play button gives way to the caption.** The viewer fades it as the
  caption's top edge crosses its foot (`setIndexedAlpha`, animated); the
  caption reports its top and the controls fade the button by it.
- **The strip is one layout of a focus.** The platform computes widths and
  positions per frame from a current item, a next item and their progress. The
  viewer's strip does the same from a focus (`ViewerStripLayout.of`): the item
  on show and its neighbour take the share the focus gives them, the row moves
  to keep the point between them in the middle, and a finger on the pager, an
  animation and a scrub only move the focus. A jump of more than one item grows
  the target and shrinks the old item, with no item between it grows
  (`ViewerStripLayout.between`). Decoding stays at one size.


## Amendment 2026-11-29: a gallery that changes, and the strip of a group

A host's gallery may be a whole conversation's media, loaded in windows
around the item opened. Its index space moves while the viewer is open: it
learns of items before the one shown, drops some, or opens on the item alone
and learns where it stands once its first window arrives. The viewer kept its
index on every change, so the picture changed under the reader. The
reference clients keep the item and move the index.

- **Items carry the host's id.** `GalleryItem.id` is the host's identity of
  the item, unique in its gallery. The media key cannot be it: one picture
  can be in a conversation twice.
- **The viewer follows the item shown.** After each notification of the
  source, when the item at its index no longer has the id it showed, the
  viewer asks `GallerySource.indexOf(id)` and stands on the item there: its
  index, the index it opened on, the pages' state, the prepared players, the
  origin pictures and the surface's hidden and covered items all move by the
  difference, and the pager rests on the new page without a settle and
  without `onPageChanged` (`GalleryPagerController.rebase`). The bridge is
  told the old indexes shown, then the new ones hidden, so a bridge keyed by
  index and one that maps indexes to its own ids both end right. A late
  anchor is the same move: a source that opened on one item reports it at
  its place in the whole gallery. `onIndexChanged` and the controller hear
  the new index.
- **An item the gallery dropped is not looked for.** The viewer stays; the
  host decides (it may close the viewer). A gallery whose items carry no id
  keeps its indexes, as before.
- **The strip shows a group.** `ViewerChrome.groupOf(index)` gives the run of
  the gallery the item shown belongs to (`GalleryGroup`: start, length),
  such as one message's pictures; the strip shows that run only, numbered by
  gallery index, and shows nothing for an item in no group or a group of one.
  Without it the whole gallery is one group, as before. Paged into another
  group, the strip comes in anew.

`GallerySource` gains `indexOf`, so a host's own source implements it; one
that never moves its items answers by a lookup, or null.

### How far the bottom controls reach

A host that shows notices over the viewer must keep them above its bottom
controls, as the reference's viewer offsets its notices by its bottom
layout. `ViewerController.bottomBar` says how far up from the screen's
bottom edge they reach: the strip of the group shown
(`ViewerChrome.stripGroupOf`) and the video's bar, over the navigation bar's
scrim, while the controls show on an open viewer; 0 while they hide, open or
close. The host reports it to its own notice layer; mpx knows no notice.

## Amendment 2026-11-29 (later): a count not known yet

A viewer over a whole conversation opens at once on the item tapped, before
the host knows where that item stands in the conversation's list; its
neighbours arrive first, from what lies near, and the list's count later.
The counter read the gallery's `count` as the total, so it showed the
neighbours found so far as "3 of 7", then jumped. The reference hides the
counter while it is still finding the item, and shows it once it knows.

- `ViewerChrome.showsCounter(index)` says whether the "N of M" counter shows
  over the item at an index; a host answers false while its count is not
  known. Null keeps the old rule: it shows for a gallery of more than one.
  `ViewerChrome.counterShownAt(index, count)` is the one rule the bar, the
  caption's top and the video settings' top read.
- A gallery that learns its count, or neighbours around the item shown, while
  the viewer still opens moves the index as any late anchor does: the morph
  goes on from where it was (its frames are fixed at the open), so the item
  shown neither jumps nor opens again.

## Amendment 2026-11-30: the clip, the iOS cross-fade, a backdrop of its own

Three gaps between the flight and the reference clients remained after the
flight was corrected frame by frame (the live landing, the corners, the
curve).

- **The clip runs edge by edge.** Android cuts the flying picture by the
  list's clip at the cell (the visible band under the header and above the
  composer) and runs each cut to zero with the flight, so what shows is
  `lerp(cell ∩ band, fitted, p)`. Ours ran the clip from the band to the
  screen, and the picture showed over the bars for most of the flight. The
  morph and the reveal now lerp the clipped rectangles (`_Frame.shown`). A
  cell wholly under a bar starts hidden and comes out of the bar's edge. The
  host passes the band as `GalleryOrigin.clip`. That end is read again on
  every frame, so a zoomed band is followed.
- **`ViewerOpenStyle.crossFade` is the iOS flight.** The reference animates
  three layers in one window. The window's centre runs 0.21 s and its size
  0.25 s on the platform's "spring" timing, which at those durations is the
  cubic (0.38, 0.7, 0.125, 1), not a spring. The layers are:
  - a snapshot of the cell, corners kept and stretched with the window. It
    sits in the chat above the list but under the navigation bar and the
    input panel, so the bars cover it, and under the gallery's background;
  - the gallery's picture, square, aspect-filled and clipped to the window
    (a crop reveal), over everything;
  - on the close, a second snapshot in the gallery, over the background.
  The fades are ease-in-ease-out: the picture in over 0.1 s, the snapshot
  out over 0.25 s; closing, the picture and the gallery copy out in 0.08 s
  and the chat copy in over 0.025 s; the background 0.15 s in and 0.1 s out,
  linear. A video's timing differs (`ViewerCrossFade.video`). Ours draws the
  copies from the viewer's picture at the origin's size, under the origin's
  corners. The chat copy is cut to `GalleryOrigin.clip`, which stands in for
  the bars that cover the reference's.
- **The backdrop can run on its own.** iOS scales the chat's history node
  (the list under the bars, about its centre, not the bars) to 0.94 on a
  spring of mass 5, stiffness 900 and damping 180, squeezed into 0.45 s. It
  scales back the same way from the close, after the gallery is gone, and
  follows a dismiss drag over 150 pt. `ViewerBackdropMotion` holds those
  values, `ViewerBackdropScale` (the scope's notifier) runs them, and
  `ViewerBackdropLayer` says which zoom scales: `surface` for Android's whole
  screen at 1.1, `content` for iOS's list. The platform does not publish its
  settling time; `ViewerSettlingSpringCurve` reads it as within a thousandth
  of rest.

Kept against the reference: iOS reads the cell's frame once, at the close's
start, while the chat is still at 0.94. Its flight lands where the cell was,
and the cell grows back under it. Ours keeps the live landing on every
platform. Not modelled: a bubble video that hands its own player to the
flight on the close (it flies the player instead of fading it).

## Amendment 2026-11-30: the flight layer

The clip of the first amendment made the flight stop at the bar's edge, as
Android's does. Over a glass bar (a translucent composer, a sheet's bars)
that is a seam: the item shows blurred under the bar, the flight shows
nothing there, and the frame after the landing the item appears below the
line. iOS has no seam because its copy of the cell sits in the chat, above
the list and under the bars.

- **The host gives the flight a place under its chrome.** A host mounts a
  `ViewerFlightLayer` over its content and under its chrome, inside the
  glass source, and names its `ViewerFlightLink` to the viewer (the open
  call or the `ViewerOriginScope`). While the viewer flies to or from an
  origin it draws the same picture (rectangle, corners, opacity, a video's
  player) in the layer, cut to the layer's box only, laid out in the
  viewer's coordinates and drawn through the inverse of the layer's own
  transform, so a surface zoomed behind the viewer does not move it. The
  layer builds in layout, after the content under it, so it reads the
  item's place on the same frame as the viewer's copy.
- **The viewer keeps its own copy.** The viewer's background is in its
  route, above the whole surface, and dims the layer as it comes in, so a
  flight only in the layer would fade to black on the open. The viewer
  still draws the picture over its background, cut to the band
  (`GalleryOrigin.clip`); under the bars the layer's copy shows, dimmed with
  the surface and blurred by the glass. At both ends the background is
  transparent and the two copies are the item exactly; in between the part
  above the bars is the viewer's and the part under them the surface's.
- **The iOS copy of the cell moves to the layer**, uncut, where the
  reference has it; its cut to the band was the stand-in for the bars.
- **The library picker is such a host.** It mounts a layer over its grid and
  cuts its origins (`ViewerOriginScope.visibleBand`) to the grid less its
  bottom padding (the host's bars over its bottom) and
  `LibraryPicker.chromeOverGrid` (a bar pinned over its top).

## Amendment 2026-12-08: menus the host presents

The package draws the overflow menu and the video settings as plain
containers. An app with a menu system of its own (a look per platform, nested
pages, a slider row, hold-and-slide) could not use it there: the containers
were drawn inside `ViewerChromeOverlay`, with no seam.

- **`ViewerChrome.presentMenu`** hands the host the menu to present: a
  `ViewerMoreMenu` (the item's actions not in the bar, and `onSelected`,
  which runs one through the viewer so the action gets its file and frame as
  before) or a `ViewerSettingsMenu` (`ViewerVideoSettings`: the speed as a
  `ValueListenable<double>` that follows the player, the policy's
  `ViewerSpeedRule` with its range and presets, `onSpeed`, the qualities,
  the quality playing and `onQuality`; and the video strings), with the
  rectangle of the button and the item. The host returns the
  `PresentedMenu` it put up.
- **The rules around the menu stay the package's.** One menu at a time: a
  tap on the button while its menu is up closes it, as the reference's
  button toggles. While a presented menu is up the controls stay (the hold
  the package's own menu has); the menu closes when the controls hide, when
  the item changes and when the viewer goes.
- **A back steps out of one thing** (2026-12-25): the system's back or
  Escape closes the menu that is up, the package's or a presented one, or the
  settings panel, and the next one the viewer. A host's menu that takes the
  back itself may be asked to close by the viewer too: `PresentedMenu.close`
  on a closing menu does nothing. What a video's host has open
  (`ViewerVideoHost.back`) is asked after the menu and the settings, which lie
  over it. While a host holds the viewer (`ViewerController.hold`) its layer
  lies over everything, so the back is the host's alone.
- **A press dragged down out of the button** opens the menu with `held` and
  goes on driving it through `PresentedMenu.track`, `release` and `cancel`:
  the reference's classic menus open the same way and choose the row the
  finger lifts on. The press is read with a raw pointer listener, so the
  button's tap still wins a plain tap and the drag needs no arena entry.
- **The open overflow menu follows the host's actions**
  (`ViewerMoreMenu.liveActions`), as the package's own menu rebuilds from
  them: a right taken away while the menu is up takes its row away, told
  after the frame, and the viewer closes the menu when no row is left. Rows
  are compared by label, since the host's builder makes new actions on
  every build.
- Without a presenter the package's own menu and settings panel are drawn as
  before. The settings panel of `ViewerVideoControls` (a viewer without
  chrome) has no seam: the controls draw their own button there.
