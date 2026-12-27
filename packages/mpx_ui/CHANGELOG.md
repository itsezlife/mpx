# Changelog

## Unreleased

- `PickerSelectionPreview.decorationBuilder`: a host lays its own over a picked
  item's picture, under the marks and the check, as over a grid cell.
- `MpxHapticsScope`: a host gets the moments at which the picker is felt
  (`MpxHapticMoment`: a swipe selects, an item is refused, lifted, dropped) and
  plays them its own way. Without one the system's haptics play as before.
- A back (the system's, or Escape) closes the viewer's open menu or video
  settings alone, and the next one the viewer; it closed both at once. A menu
  the host presents (`ViewerChrome.presentMenu`) is closed the same way.
- `LibraryPicker.topInset`: the room over the grid's first row for a host's
  header floating over it.
- `LibraryAlbumSwitcher` on `$IOS`: a 14 x 8 chevron 1 after the title, the
  title dimmed while its list is up.
- `LibraryCheck`: the check with an order number, by a `LibraryCheckStyle`
  (`$Android`, `$IOS`) with its metrics and its `LibraryCheckMotion`: `sweep`
  (outline, disc inward, number) or `pop`. The grid's cells and the
  selected-items preview draw it. `LibraryGridPolicy.check` takes the place of
  `checkSize`, `checkFrame` and `checkSpring`; `LibraryGridTokens` gains
  `checkOutline`, `checkRingShadow` and `badgeShadow`.
- `LibraryGridPolicy.$IOS` marks an item with one icon at the top left and a
  bare duration, over corner shades. `cornerMarks` takes the place of
  `durationShade`, `subtypeIcons`, `liveCornerMark` and `videoPlayMark`. The
  GIF badge is gone, with `gifBadge` and `LibraryGridLabels.gif`;
  `highQualityBadge` is off on `$IOS`.
- `LibraryGridPolicy.$Android`: a denied camera has no slot. A banner in the
  all-media album asks again (`LibraryPickerBanner$CameraDenied.step` and
  `ask`, in place of `openSettings`).
- `LibraryPickerRestricted.ask`: on `$IOS` the restricted state opens the
  settings. The denied state offers no camera on `$IOS` while the camera is
  denied too.
- `LibraryGridPolicy.copyWith`, `tabletColumns`, `selectionCurve` and
  `viewerOverlayCurve`. No platform plays the error haptic.
- `LibraryPicker`: every state (waiting, denied, restricted, not allowed, an
  empty album) scrolls on the grid's controller and stands between
  `chromeOverGrid` and the bottom padding, so a sheet around it moves with a
  drag on them and the host's bars cover nothing.
- `LibraryPickerStatus` has three more cases, which a `switch` over it must
  take: `LibraryPickerUndetermined`, `LibraryPickerLoading`, and
  `LibraryPickerFailed` (`error`, `retry`) for albums that could not be read,
  where the spinner turned for ever (`LibraryAlbumChoice.error`). Each has a
  factory on the sealed type. `LibraryPickerEmpty.album` is null for a library
  without albums, and `banners` is what the host places over its empty state.
- `LibraryPicker.bannerBuilder` (and on `FileGalleryLevel` and
  `FileBrowserGallery`): a host draws the limited, partial and camera-denied
  banners, each a `LibraryPickerBanner` with what acting on it takes. The
  banners scroll with the grid (`LibraryGrid.leading`).
- `press` on `LibraryPicker`, `LibraryGrid`, `LibraryGridCell`,
  `LibraryAlbumSwitcher`, `FileGalleryLevel` and `FileGalleryTitle`: the
  host's press feedback on the switcher, the states' buttons, the banners and,
  by `LibraryGridPolicy.checkPress`, the checks. Pictures and the camera slot
  show none. Without it the stock highlight shows.
- `LibraryAccessSession`: what the picker asks the system for, without
  widgets, one request at a time. `LibraryGridPolicy.accessStep` and
  `accessStepAfterPrompt` are its table: on Android a denied access is asked
  for again, and the settings open only once the system no longer prompts.
- `LibraryGridPolicy.checkRepeat`: with `$IOS` a second tap on one check
  within half a second is ignored. A swipe tells each reason it was refused
  for once, not for every cell.
- `RequestGuard`: one of a burst of taps runs, none while it is under way. The
  camera slot, the states' buttons, the banners and their menu are behind one.
- `LibraryPickerLabels.failed` and `retry` (required);
  `LibraryGridTokens.pressed` and `buttonText`.
- `LibraryAlbumSwitcher`: its own album list takes the covers' cache from
  around the switcher; it broke where the app's navigator had none above it.
- `FileBrowserList`: an empty, no-results or no-access state stands in the
  middle of what `padding` leaves free; the host's bars covered its words.
- `FileRow` and `FileBadge`: a file as a row (its thumbnail or a tile in the
  colour of its extension's family, the name cut in the middle, a subtitle,
  a trailing slot, a check, a disabled form), with `FileRowStyle.$Android`
  and `$IOS` and the host's `FileRowTokens`.
- `FileRow.press`, a `MpxPressBuilder`: a host puts its own ink on the row in
  place of the stock highlight.
- `MiddleElidedText`: a text cut in the middle, by grapheme, at most a given
  number of lines. `FileSizeLabels`: a file size in the host's units.
- `FileBrowserPolicy.$Android` and `$IOS`: how a file browser behaves, as
  values a host changes with `copyWith` (what a tap and a system pick do, the
  search field and button, debounces, sort, subtitles, how long a level change
  takes). `outcomeOf` is the tap table: what a
  `FileBrowserTrigger` does in a `FileBrowserState`.
- `FileBrowserController`: a file browser without widgets. It walks the roots
  and folders of a `FileSource` level by level (scroll offsets kept, pages,
  sort), shows recent files, searches the shown files and the host's
  `FileSearchSource`, opens the system file picker, and carries out what the
  policy says about each tap. The host hears `FileBrowserEvent`s: a pick
  delivered, a refusal with its reason, selecting begun and ended, a level
  lost. `resumePicking` takes picks again after a deliver the host could not
  finish. `offersRoot` leaves out a root the host has no place for.
- `FileBrowserController.pickedElsewhere`: the selected files the recent ones
  do not show, listed at the root above them, where a tap lets each go. The
  policy's `listsPickedElsewhere` turns the section off.
- A host's file search that fails is not "no results": local matches still
  show, and without one a state of its own does
  (`FileBrowserNotice.searchFailed`, `FileSearchPhase$Results.isFailed`).
- `FileBrowser`: the whole file browser as one widget, for a route or a panel:
  header, list and search field placed by the policy, the photo library behind
  its gallery root (`FileBrowserGallery`) with the album switcher in the
  header, the system's back handled, clear of the safe area and the keyboard.
- `FileBrowserPolicy.grid`: the platform form of the gallery level's grid, so
  it follows the browser's; `FileGalleryLevel` takes it when given no policy.
  `FileBrowserTitle` is the title of a level, or of the shown one in a
  header of the host's, with the album switcher over the gallery.
- `FileBrowserList`, `FileBrowserHeader` and `FileBrowserSearchField`: the file
  browser drawn, in an Android and an iOS look. Roots, a host's
  own rows (`FileBrowserAction`), recent files, folders and search results on
  cards; placeholders while files load; empty, no-results, failed-search and
  no-access states a host may replace, or give a picture of its own
  (`FileBrowserSkin.noticePicture`); both levels drawn while one gives way to the other, and
  each opened where it was scrolled to. The gallery level is built by the
  host. `FileBrowserSkin` holds the `FileBrowserStyle` and the
  host's `FileBrowserLabels`, `FileBrowserTokens`, glyphs and press feedback.
- `FileBrowserStyle.$Android` and `$IOS` hold the form of a level change and
  the measures of the rows, the header, the search field, the sections, the
  folder rows, the placeholders and the notices; the iOS row is
  59 high, and an iOS level is pushed in half a second.
- `FileBrowserSelection`, the seam to what is picked (`FilePick`: a file, or
  a library item taken as a file), with `OrderedFileSelection` as the default
  and `FileBrowserSelectionContract` in `testing.dart`. `orderOf` is a pick's
  place among everything selected; a `FileRefusal` is a reason of the
  browser's or, as `FileRefusal.host`, one of the host's own. `FileFilter`
  says which files may be picked.
- `FileGalleryLevel`: the media library as a level of a file browser. Its
  items join the browser's selection as files, its access states show on the
  level, and `FileGalleryTitle` is the album switcher for the browser's
  header. `FileGallerySelection` joins the browser to a host's own grid.
- `LibraryAlbumChoice` (`LibraryPicker.albumChoice`): the albums of a library
  and the one shown, for an album switcher outside the picker. The host makes
  one per library, and the album chosen in it outlives the picker. `LibraryGrid.tapSelects` and `swipeSelects`, also on
  `LibraryPicker`: whether a tap on a picture toggles it, and whether a swipe
  selects. `LibraryPages.assetOf`: an item read, by its id.
- `PickerVideoDesk.still`: the frame a video stands on in the chosen quality,
  shown over the page's video until the excerpt is there.
- While a chosen quality is made to be shown, a spinner turns in the play
  button's place: `ViewerVideoHold.isBusy`, `ViewerBufferingSpinner.isBusy`.
- **Breaking:** `PickerVideoDesk.editsOf` is given the session, for a video that
  has no result yet.
- **Breaking:** `PickerEditor.textLook` may be null, and is by default: a new
  text has the size of the policy, smaller on desktops, and the colour the last
  one had.
- A hand on a video's timeline leaves the play button as it was: there over a
  paused video, away over one that plays. The button, a click on the picture and
  the keys for it do nothing until the hand is gone.
- **Breaking:** `ViewerVideoHost.holdOf` takes the place of `hidesPlay`, and
  `ViewerVideoControls.hold` that of `hasPlay`: one `ViewerVideoHold`, or null.
  `PickerVideoDesk.hold` takes the place of `isLooking`.
- On desktops the picker's tools have the look of the editor's window. A video's
  quick controls behave there as before; `EditPolicy.video` changes that.
- **Breaking:** `PickerEditor.skin` is `skinOf(context)`; without a skin it is
  the platform's.
- A video this device cannot encode is told of once and offers no tools.
- `PickerEditor.open` shows a video in the chosen quality, as the page does.
- A zoomed picture on the picker's viewer asks for no frames while it lies
  still; `ViewerController.whenPageRests`.
- `FakePickerEditPage` and `FakeViewerVideoHost` in `testing.dart`.
- `PickerEditor`: photos are edited on the picker's viewer page. Give one to
  `LibraryPicker.editor`; the page gets a row of tools, and edited items show
  edited, with a pencil, in the grid, the strip and `PickerSelectionPreview`.
  `EditedFetcher` serves their pictures. Without an editor the picker is as it
  was. The package now depends on `mpx_editor` and needs Flutter 3.41.
- `PickerEditor.entityPicture` answers with a `HostPicture`, still or animated.
  The page tells the user when something that moved does not in the result.
- `EditedMark`: the pencil of an edited item, for a host's own surfaces.
- Videos are edited there too, with `PickerEditor.videoOf`: a timeline, sound,
  quality and cover over the video that plays, and the tools over the same
  player. What was changed is saved as the user goes on, and when the page goes.
  `PickerEditor.maySend` tells the user of a video that is too large.
  With `PickerEditor.excerpts` a quality the user chooses is shown in place of
  the video, for a few seconds from where it stands.
  A change made in a tool that is still open when the page goes is lost, and
  told (`EditLeftOpen`). A send that waits for `settled` gets what was changed while it waited.
- `MediaViewer.videoHost` (`ViewerVideoHost`): a host leads a video's playback,
  shows its timeline in place of the seek bar, and draws its picture.
  `GalleryItem.poster` stands for an edited video.
- An accepted edit is finished also when its page goes at once.
- `ViewerController.hold` and `release`: a host's layer over the viewer takes
  the page, with no paging, dismiss or zoom, and hears what would close it.
  `whenAtRest` waits for the fitted picture; `prepare` decodes the next one.
- `PlayerVideoSurface`: the core's `VideoSurface` over a `PlayerPool`, which a
  video editor shows and drives. It takes over the player a viewer already
  has, loops inside a range, and gives the player's volume and loop setting
  back on `release`. Made with `effects: true` it draws colour changes into
  the moving picture and tells the frame it stands on.
- `LibraryPicker.statusBuilder`: a host draws the states without a grid
  itself. It is given a sealed `LibraryPickerStatus`:
  `LibraryPickerDenied` (with `ask`, the platform's way of asking for
  access, and the host's `onCamera`), `LibraryPickerRestricted`,
  `LibraryPickerNotAllowed`, or `LibraryPickerEmpty` (the empty album,
  drawn in the grid's area under the header and banners). A null builder,
  or a null from it, keeps the picker's own widgets.
- `FileGalleryLevel.statusBuilder` and `FileBrowserGallery.statusBuilder`:
  the same for the gallery level of a file browser.
- `ViewerChrome.barButton`: a host builds each top bar button (back, the
  bar actions, the settings, the overflow) around its icon, so the buttons
  can show its press feedback. The builder gets a `ViewerBarButton` (label,
  extent, `onTap`, the icon in the tokens' colour); the viewer keeps the
  semantics and the press dragged down out of a menu button around it. By
  default `ViewerBarButton.plain`, the button as it was: taps, no feedback.
- A drag along the thumbnail strip is no longer cut off when it crosses a
  video. Showing a video put its controls, spinner and failure layers into
  the viewer's stack before the chrome, unkeyed, so the chrome took a new
  element by its place and the strip under the finger was built anew,
  ending the drag; the same happened inside the chrome when an item with a
  caption followed one without. The layers are keyed now and the strip
  keeps its state through any item the finger crosses.

- The loop in the video settings: `ViewerVideoSettings.looping` (whether the
  video loops now, as a listenable) and `onLooping`. A loop the user sets
  holds over the policy's loop rule for as long as the item plays, a change
  of quality included (`ViewerVideoSession.setLooping`, `.looping`); before
  it the rule decides as it did. `ViewerVideoStrings.loop` names the row.
- `ViewerChrome.playPauseIcon` (and the same slot on `ViewerVideoControls`
  and `ViewerVideoPage`): the play button's icon for both states, built with
  the play state, so one widget can animate between play and pause. It
  overrides `playIcon` and `pauseIcon`, which work as before.
- `ViewerChrome.settingsIconOf`: the video settings button's icon at the
  speed playing, built again as the speed changes (an icon that shows the
  speed). It overrides `settingsIcon` in the top bar.
- `ViewerAction.endsGroup`: an overflow action that ends a group, which a
  host's menu parts from the next with a gap.
- `ViewerActionRequest.closeViewer`: an action that leaves the viewer (show
  the item in its list) closes it as any close does.

- `ViewerMoreMenu.liveActions`: an overflow menu the host presents follows
  the item's actions while it is up, as the package's own menu does. When
  the host's actions change (a right taken away), the listenable carries
  the new rows after the frame, and the viewer closes the menu once none is
  left. Before, the presented menu kept the actions it opened with, so a
  row the host had taken away could still be chosen. **Breaking** for code
  that constructs `ViewerMoreMenu` itself: `liveActions` is required.

- Menu seams: a host presents the viewer's overflow menu and video settings,
  and the library's album list, in its own look. `ViewerChrome.presentMenu`
  is called with a `ViewerMoreMenu` (the item's menu actions and
  `onSelected`, which runs one as the package's menu does) or a
  `ViewerSettingsMenu` (`ViewerVideoSettings`: the speed as a listenable, the
  policy's `ViewerSpeedRule`, `onSpeed`, the qualities, the one playing and
  `onQuality`), with the rectangle of the button that opened it.
  `LibraryAlbumSwitcher.presentMenu` and `LibraryPicker.albumMenu` are
  called with a `LibraryAlbumMenu` (the albums, the one shown, `onSelected`,
  the labels). The presenter returns the `PresentedMenu` it put up; the
  package keeps one up at a time (a tap on the button while it is up closes
  it), keeps the viewer's controls shown while it is up, and closes it when
  the controls hide, the item changes or the viewer or switcher goes. A
  press dragged down out of the button opens the menu with `held` set and
  goes on driving it (`track`, `release`, `cancel`), so a finger slid onto a
  row and lifted chooses it. Without a presenter nothing changes: the
  package's own menu, settings panel and album list open as before.
- `LibraryAlbumCover`: an album's cover thumbnail, which the package's album
  list draws and a host's list can reuse.
- The package's own album list opens once for a burst of taps on the
  switcher; before, two taps in one frame could push it twice.

- Video control icons are host slots: `ViewerChrome.playIcon` and
  `ViewerChrome.pauseIcon` replace the play button's glyph (play shows
  while the video is paused, pause while it plays), and
  `ViewerChrome.settingsIcon` now also replaces the settings button the
  controls draw themselves. `ViewerVideoControls` and `ViewerVideoPage`
  take the same three. A host icon sits in an `IconTheme` of the glyph's
  size (`ViewerVideoControls.glyphSize`, `settingsGlyphSize`) and the
  tokens' foreground colour, so a plain icon matches. Before, the play,
  pause and controls' settings glyphs were drawn by the package and could
  not be changed; a host that passes nothing sees the same glyphs.
- The default back arrow is one stroked path, the shaft and the chevron
  meeting in a round join. Before, three lines with round caps met at the
  tip, which left a bump there and, with a translucent foreground, a
  darker spot. The default sliders glyphs no longer darken where a knob
  sits on its line under a translucent foreground.

- `LibraryPicker`: the viewer's own picture is cut where the host's bottom
  bars start on the screen, also while the grid runs on under the screen (a
  sheet not raised all the way). Before, the cut was at the grid's own
  bottom, under the screen, and the flight was drawn over the bars.
- `ViewerFlightLayer` and `ViewerFlightLink`: a host mounts the layer
  between its content and its chrome and names the link to the viewer
  (`MediaViewer.flightLink`, `MediaViewer.show`, `PickerViewer.show`, or a
  `ViewerOriginScope`'s `flightLink`). While the viewer opens or closes on
  an origin it draws the flying picture there too, with its corners and
  uncut, so the surface's bars cover it (and their glass blurs it) as they
  cover the item. Before, the picture of an item half under a bar was cut
  at the bar's edge for the whole flight and the part under the bar
  appeared only once it had landed. The viewer's own copy, over its
  background, is still cut to `GalleryOrigin.clip`; the iOS cross-fade's
  copy of the cell moves to the layer. Without a layer nothing changes.
- `ViewerOriginScope.visibleBand` cuts each origin's clip to the part of the
  surface its chrome leaves uncovered.
- `LibraryPicker` mounts a flight layer over its grid and cuts its origins
  to the grid less its bottom padding and `LibraryPicker.chromeOverGrid`
  (a host's bar pinned over the grid's top), so a cell under the host's
  chrome opens and lands with no seam.

- The flight is cut to the origin's clip edge by edge: what shows runs from
  the part of the cell inside `GalleryOrigin.clip` (a list's visible band,
  under its header and above its composer) to the fitted picture. Before, the
  clip ran from that band to the screen, so the picture showed over the
  header and the composer for most of the flight.
- `ViewerOpenStyle.crossFade`, the iOS preset's flight: a copy of the origin
  as the surface shows it (its picture at its size, with its corners,
  stretched to the window) cross-fades with the square picture, timed per
  layer by `ViewerCrossFade` (`ViewerPolicy.crossFade`,
  `ViewerVideoRules.crossFade`). The copy flies under the background, cut to
  the origin's clip. `ViewerOpenStyle.reveal` stays for hosts that chose it.
- `ViewerPolicy.closeBackgroundFadeDuration`: the iOS background goes in
  0.1 s on the close.
- The backdrop scale can run on its own (`ViewerPolicy.backdropMotion`,
  `ViewerBackdropMotion`, `ViewerSettlingSpringCurve`) and outlast the
  flight. `ViewerBackdropScope.maybeOf` returns a `ViewerBackdropScale`
  (still a `ValueNotifier<double>`) that settles after the viewer is gone.
  `ViewerBackdropZoom.layer` and `ViewerPolicy.backdropLayer` pick what
  scales: the whole surface (Android, 1.1) or its content under the bars
  (iOS, 0.94 on a 0.45 s spring). A library viewer never scales a content
  layer.
- The viewer's open and close flight reads the origin again on every frame,
  so it lands on the cell where the surface draws it now: a surface zoomed
  behind the viewer (`ViewerBackdropZoom`) settles back as the viewer closes,
  and a flight aimed at where the cell was as the close began landed beside
  it, larger, and the cell jumped in under it.
- `ViewerPolicy.flightCorners` (`ViewerFlightCorners`): the Android preset
  draws each of the picture's corners at the scale the picture flies at, so
  they stay round for most of the open and come back early on the close; the
  other presets interpolate them on screen, as before.
- The Android preset's flight runs on `ViewerAccelerateDecelerateCurve` (half
  a cosine wave), the platform's default interpolator, instead of
  `Curves.easeInOut`.
- `ViewerChrome.showsCounter`: a gallery that does not know its count yet
  (it opened on the item alone and is still finding its place in a larger
  list) hides the "N of M" counter until it does. Without it the counter
  shows for more than one item, as before.
- The viewer keeps the item it shows when its gallery changes: items carry the
  host's id (`GalleryItem.id`) and the gallery answers where an id is now
  (`GallerySource.indexOf`, which every source now implements). A gallery
  that learns of items before the one shown, drops some, or opens on one item
  and learns its place later moves the viewer with the item, without a page
  change (`GalleryPagerController.rebase`); its surface is told the new
  indexes. A gallery without ids keeps its indexes as before.
- The thumbnail strip can show one group of the gallery
  (`ViewerChrome.groupOf`, `GalleryGroup`): the pictures of one message in a
  gallery of a whole conversation; no strip for an item alone.
  `ViewerThumbnailStrip.group` does the same for a strip used on its own.
- `ViewerController.bottomBar`: how far up the viewer's bottom controls (the
  strip, the video's bar) reach while they show, for a host that keeps its
  notices above them; `ViewerChrome.stripGroupOf` says which strip shows.
- `mpx_ui.dart` compiles for the web: `LibraryPlayerSources` no longer
  imports the player's `native.dart` (and through it `dart:ffi`).
- The viewer's player starts with sound: a player a list left muted (volume 0,
  kept warm) opened silent in the viewer.
- `FeedClip.onPlay` also shows play over a clip that should play and reads as a
  picture (its decoder could not play it, `AssetLoadState.standsStill`).
- `FeedClip.onPlay`: a clip the autoplay gate holds (a setting, the power
  saver, a size over the limit) shows play over its picture, with the host's
  action behind it (`FeedController.requestPlay` for a clip that plays in
  place, the viewer for a video); a clip that plays, or is paused for a
  moment, shows none.
- The badge and the status control `FeedClip` lays over a clip fade with the
  viewer's morph, as every mark over an item does (`ViewerOriginOverlay`).
- Closing on a video stands its player still on the frame the origin's loop
  is handed, with its position and picture: the loop takes up at the frame the
  flight shows, with no step back or forward as the picture lands.
- The thumbnail strip is drawn and moved as the usual strip is
  (`ViewerThumbnailStrip`, `ViewerStripLayout`): the thumbnail on show is as
  wide as its picture at the strip's height (between 42 and 84) with a gap of
  8 on each side and the strip keeps it in the middle; it follows a page swipe
  as the finger moves (the item that goes shrinks as the next one grows, the
  row moves with it); a tap on a thumbnail, or a jump of the item, moves the
  focus over 200 ms (100 ms to the next), easing out, growing the new item and
  shrinking the old; a drag along the strip scrubs through the items and
  settles on the one it stops at, and a strip of ten items or more is carried on
  by a fling (the platform's deceleration), stopping against its ends. The
  strip comes in with a fade of its own (200 ms) besides the chrome's. The
  thumbnails are decoded once at the
  grown size, not at every size they pass through.
- The play button fades while the caption is over it and comes back when it
  is not (`ViewerVideoControls.captionTop`).
- The parts of the chrome animate when the item changes, by default: the title, the subtitle and the counter slide 8 px the way the
  item went over 320 ms (ease-out-quint), the caption crossfades over 200 ms.
  `ViewerChrome.titleTransition`, `subtitleTransition`, `counterTransition`
  and `captionTransition` take a `ViewerChangeTransition` (`slide`, `fade`,
  `none` or a host's own), and `ViewerChangeSwitcher` gives a host's own
  widget over the viewer the same change.
- The controls keep shown while a finger is down anywhere on the viewer and
  the wait starts again when it leaves (every touch cancels the hide, and it is scheduled on release); a caption scrolled away from its start
  keeps them too.
- Closing a zoomed picture flies from the picture as it is drawn (zoom and pan
  included) to its origin in one motion instead of
  jumping to its fitted size first.
- `ViewerSystemBars` is `keep`, `hideStatusBar` (the default: only the status
  bar goes with the controls, as a messenger's viewer does) or `hideAll`.
- The caption is a scroll view over the room between the top bar and the video
  controls (`ViewerCaptionSheet`): its text starts as
  low as five lines (two in landscape) and a drag up takes it over the picture,
  the box behind it growing, then scrolls it. It gives under a pull past an end
  (a move followed by the share of the room not yet given, and its
  spring) even when all of the text shows, its edges fade while there is
  more, and the picture above its box takes the touches. The caption and the video bar hide as one block: they
  slide by the same amount over the same time.
- The chrome and the video controls fade in with the open morph instead of appearing when it ends.
- The video's settings button is in the top bar (`ViewerChrome.settingsIcon`),
  and the settings panel closes on a tap outside. The controls do not hide by
  themselves while the settings or the overflow menu is open.
- The viewer's speed control is a button beside the seek bar that goes
  through `ViewerSpeedRule.cycle` (1x, 1.5x, 2x by default, back to the first
  after the last), and a settings button under the top bar that lists every
  `ViewerSpeedRule.presets` speed and the qualities. The slider and the
  panel under the caption are gone; the quality button moved to the
  settings. `ViewerVideoStrings.settings` is the new button's label.
- `ViewerSystemBars` (`MediaViewer.systemBars`): by default the system bars
  hide with the viewer's controls and come back, edge to edge, with them and
  when the viewer closes; `keep` leaves them to the host.
- Paging in the viewer moves the hidden cell with the page: the cell of the
  item left shows again, and the item the viewer is on is the one that is
  empty, so a dismiss drag over another item no longer shows its cell twice.
- The viewer's time reads whole (with its total) under a host text style
  with letter spacing.
- The viewer's seek bar is a piece of its own: `ViewerSeekController` (the
  playhead, the preview a finger moves, the seek made when it leaves) and
  `ViewerSeekBar`, drawn as a `ViewerSeekBarStyle` says. The viewer looks and
  behaves as before; a host that draws its own video surface (a reels page)
  takes the same bar and restyles it instead of copying its rules.
- What a video that cannot be played shows is the policy's
  (`ViewerVideoRules.failure`): `silent` (a picker's:
  the page keeps its picture and play tries again), `alert` (Open in
  another app or Cancel, where the host gives `MediaViewer.onOpenElsewhere`;
  the card without it), or `card` (the old card with Retry, now
  `ViewerVideoFailureCard`). A failed video keeps play in its centre.
- A surface's overlays on the item the viewer shows (a cell's check and
  marks) fade back only once the close has landed, with the picture back
  in its place, not as the close starts.
- Paging onto a video no longer flashes: its loop is held on the page's own
  picture, not on the origin cell's frame of another moment, which every
  surface of the content (the page under the player included) swapped to
  and back as the player faded in. The open still holds on the origin's
  frame, the picture the morph flies.
- `GalleryItem.standIn`: a sharp still (a recording's first frame) a viewer
  page draws under its picture when it has no frame of its own to stand in,
  so paging back to a video whose player was let go never shows black while
  a new one starts. A picker's captures carry their poster
  (`PickerCaptureKeys.standInOf`).
- Follows mpx_core's rename: every `ContentView` here is an `AssetView`.
- `ViewerBackdropScope` / `ViewerBackdropZoom`: a viewer with no
  `onBackdropScale` of its own reports its backdrop scale to the scope
  above its navigator, and every `ViewerBackdropZoom` under it draws its
  surface at it (1.1 open on `$Android`, rolled back by a dismiss drag, 1
  again as the close lands), so a picker's or chat's viewer zooms what it
  covers with no host code beyond the two widgets.
- `OriginBridge.setCovered` and `ViewerOriginOverlay`: what a surface draws
  over an item (the grid cell's check and marks) fades out while the viewer
  shows that item and back as it pages away or starts closing
  (`LibraryGridPolicy.viewerOverlayFade`, 180 ms decelerating). An
  `OriginBridge` implementation adds `setCovered`.
- The swipe selection's edge auto-scroll is `EdgeAutoScroll`, a headless
  session a host can drive under its own list. It keeps the finger on the
  screen: a finger held still at the bottom of a grid in a part-raised sheet
  goes on raising the sheet to its top and then scrolls the grid, where it
  used to stop after a few steps as the grid moved under the finger. Swipe
  moves are read against the grid where it is now (an event's own local
  position is through its place at the down). `$Android` takes the
  usual speed: 80 bands, a step half as deep as the finger is in one
  (`LibraryGridPolicy.autoScrollMaxStep`).
- `PickerSelectionPreview`'s list fills the preview, so the area past the
  picks takes drags too.
- The picker-mode viewer's videos neither autoplay nor loop: a page shown
  waits paused at the start with play shown, and a video played to its end
  is back at its start, paused, play shown. `ViewerVideoRules.autoplay`
  and `ViewerVideoRules.loopNever`; `PickerViewer.videoRules` is the
  picker's rule set, and `PickerViewer.show(video:)` /
  `LibraryPicker.viewerVideo` let a host adjust it. The chat viewer's rules
  are unchanged. A player a policy leaves paused shows its first frame
  sharp over the blurred picture as soon as it is drawn.
- The viewer's selected strip runs on `PickerStripController`, a headless
  behaviour a host can drive with its own row: a deselected item fades where
  it stood (120 ms) while the rest slide into the gap (250 ms) and the shade
  closes with them; a lifted item held within 32 of an end scrolls the row
  through a `PickerStripScrollTarget`. The strip shows a video's duration
  on a bar along the bottom. `PickerViewer.show` / `LibraryPicker` take the
  strip's policy (`PickerStripPolicy`, none for no strip), a builder that
  replaces its look, and `assetOf` for selected items the viewer's album
  has not read. `LibraryPickerState.pages` is the album the grid shows.
- The viewer's selected strip and `PickerSelectionPreview` show a capture
  by its `PickerCapture.thumbnail` when it has one (a recording's first
  frame), as the grid does.
- `PickerCapture.thumbnail`: a still (a recording's first frame) that
  stands for a capture in the grid's cells.
- The viewer over the camera (`PickerViewer.show(overCamera:)`, used by
  `openCaptures` and the first capture): no grid origin, no dismiss drag,
  and a close slides the picture off downwards, fading
  (`ViewerPolicy.plainCloseSlides`). The swipe selection's edge bands sit
  on the grid's part on screen, so a grid reaching below the screen
  auto-scrolls at the screen's bottom.
- The swipe selection's edge auto-scroll drags the list
  (`ScrollPosition.drag`, a step of up to 16 a frame) instead of jumping
  it: a host's position takes it as a user scroll (a sheet rises first, and
  lowers when the scroll goes back past the start), and the drag ends at
  rest when the auto-scroll stops.
- The camera's capture flow: `LibraryPickerState.openCaptures` opens the
  viewer on the newest capture, `PickerViewerItem.close` lets a slot close
  the viewer, `LibraryPicker.onViewerClosed` tells the host it closed.
- Input guards: a viewer close while it opens is ignored, and the picker
  opens one viewer at a time.
- `LibraryGridPolicy.captureViewerEvery` / `opensViewerOnCapture`: on
  `$IOS` the viewer also opens on every 10th capture.
- Captures in the picker: `LibraryPicker.captures` (a host's listenable
  list of `PickerCapture`, keyed by the capture's `MediaKey$Local`, with
  kind, size and duration) shows them first in the grid, newest first, with
  a library item's cell, marks and selection number, and pages them first
  in the viewer. The first capture opens the viewer on it
  (`opensFirstCapture`). `PickerCaptureKeys` maps either kind of item to its
  key; `LibraryGrid.captures`, `LibraryGallerySource(captures:)`.
- `ViewerVideoRules.restarts`: a video plays from its beginning each time
  the viewer comes to it, paged back to or opened again; the picker-mode
  viewer sets it, the gallery keeps a warm player's position.
- `CameraSlotSignals.shouldPause` no longer pauses the camera cell when it
  scrolls off screen (only the viewer over it or an inactive page do): the
  pause and resume closed and reopened the camera while scrolling.
- The picker-mode viewer's bottom slot hears the chrome:
  `PickerViewerItem.chromeShown` (where the chrome heads), `chrome` (its
  fade) and `dismissing` (a dismiss drag under way), also
  `ViewerController.dismissing`.
- `LibraryPicker.viewerBottomSlotHoldsKeyboard` (`PickerViewer.show` and
  `PickerViewerChrome.bottomSlotHoldsKeyboard`): a host dock that holds the
  keyboard's and the safe area's place sits on the screen's bottom edge,
  never lifted; the viewer's controls still stand on its height.
- `ViewerPolicy.controlsReturnOnSpringBack`: the picker-mode viewer's
  chrome comes back when a dismiss drag springs back without closing.
- `ViewerVideoRules.centreWhilePlaying`: the picker-mode viewer leaves the
  centre empty over a playing video and shows play when it pauses; its
  info line comes back when the viewer pages back to the video.
- Picker-mode viewer: a tap on a photo toggles its selection
  (`LibraryGridPolicy.viewerTapSelects`), a tap on a video plays or pauses
  it, and neither hides the chrome. `MediaViewer.onPictureTap` lets a host
  take a picture tap; the gallery viewer's tap is unchanged.
- Order numbers step down to fit three or more digits. The grid's marks
  follow each platform (a play mark before a video's duration, a live
  photo's corner mark, HD on a checked photo with `highQuality`, GIF on
  iOS) as `LibraryAssetMarks`, which the selected-items preview reuses
  (`assetOf`). The preview animates removals and scrolls under a lifted
  item near an edge. The album switcher's arrow is the platform's.
- `ViewerVideoRules.autoHides`: whether a video's controls hide by
  themselves. The picker-mode viewer's chrome never does: it fades in with
  the open, out with the close and on a tap, and stands on top and bottom
  scrims that run under the status bar, with no band behind its bar.
- `LibraryPicker` reads the albums again on a library change (covers and
  counts follow) and drops selected items the library no longer holds
  (`onRemoved` lets a host take them instead). The picker-mode viewer has a
  top bar: back, the host's title (`viewerTitle`), a video's info line on
  `$Android` (`viewerSubtitleOf`, `PickerViewer.videoInfo`), the count and
  the check.
- Picker-mode viewer: the check and the count as a numbered circle and an
  outlined pill on one line; the selected strip shows an item on a tap,
  deselects on its check, reorders on a long press drag (`onReorder` on
  `LibraryPicker` and `PickerViewer.show`) and outlines the item shown; the
  host's bottom bar sits at the bottom, lifted by the keyboard, with the
  viewer's video controls above it.
- Every route, overlay and popup the picker and the viewer push, and the
  grid, the picker and the selected-items preview themselves, draw their
  text from the host's text style or the theme, never the fallback
  (underlined, monospace). `testing.dart`: `expectThemedText`,
  `unthemedHost`. Every close of the viewer fades its chrome.
- `LibraryGridLookup`: the asset of the grid's row at a scroll offset (the
  nearest one held while its page loads, `LibraryPages.nearestAt`), for a
  host that labels places in the grid, a date beside a scroll thumb say.
  `LibraryPicker` passes it, a `controller` and a `gridBuilder` that wraps
  the grid alone, below the header, through to its grid.
- `PickerSelectionPreview`: the selected items in their order, a tap on
  the number deselects, a tap opens, a long press drags to reorder
  (`OrderedPickerSelection.move`).
- `LibraryPlayerSources.of`: a library video's player source, so the
  picker-mode viewer plays library videos on the host's players.
- A library reload or an app resume updates the grid in place, and closing
  the viewer on another item never scrolls the list.
- Library grid: `LibraryGrid` over a media library album, with
  `LibraryGridPolicy.$Android` / `$IOS` (columns, gaps, corners, check,
  selection motion, badges, swipe select, camera slot), the picker
  selection seam `PickerSelection` and its default `OrderedPickerSelection`,
  `LibraryGridCell`, `LibraryGridTokens` and `LibraryGridLabels` from the
  host, and a camera slot the host fills (`CameraSlotBuilder` with
  `CameraSlotSignals`).
- Library picker: `LibraryPicker` with `LibraryAlbumSwitcher`, the access
  states (not determined, denied, restricted, limited and partial banners,
  camera denied, not allowed, empty) in the host's `LibraryPickerLabels`,
  and the picker-mode viewer `PickerViewer` (`LibraryGallerySource`,
  `PickerViewerChrome`, `PickerViewerItem`).
- `MediaViewer`: a fullscreen photo and video viewer that opens from and
  closes to its origin, with seams `GallerySource` and `OriginBridge`
  (`FakeGallerySource` with `insert(index, item)`, `FakeOriginBridge` and
  `OriginBridgeContract` in `testing.dart`). `MediaViewer.show` takes the
  platform's policy and the closest `ViewerOriginScope` when none is given;
  a rebuild with a new `source` or `bridge` moves to it. While the open and
  close morphs run, other surfaces and preloads are held.
- `ViewerController` (`MediaViewer.controller`): index, open state,
  controls, zoom reset, the video's lease, close; it tells listeners after
  the frame when the viewer mounts or unmounts.
- `ViewerPolicy` (`$Android`, `$IOS`, `$Desktop`, `forPlatform`, `copyWith`
  on it and every value) and `ViewerPolicyScope`: morph, dismiss, zoom,
  keyboard and wheel, fullscreen through `onFullscreenChanged`.
- Origins: `ViewerOrigin` and `ViewerOriginScope` register origins in any
  list, grid or bubble by gallery index or media key, measured through
  `ViewportVisibility`. An origin's frame is the picture of its
  `ContentView` alone, without the status control or badge, and a
  placeholder the content replaces. `OriginBridge.frameOf` hands out a
  picture the caller owns and disposes; `handBack`, `GalleryOrigin.position`
  and `fit` keep the content's proportion through the morph.
- Viewer chrome (`ViewerChrome`): top bar, "N of M" counter, caption,
  thumbnail strip and overflow menu; host `ViewerAction`s get the item's
  cached file (`ViewerFile`, `FakeViewerFile`) and the current frame.
- Viewer video (`MediaViewer.players`): `ViewerVideoControls` (play, seek
  bar with preview, time, speed, quality), double-tap seek, auto-hide, hold
  for speed, GIFs muted in a loop; `ViewerQuality`, `ViewerSpeeds`,
  `ViewerVideoStrings`, `ViewerTapTarget`. `ViewerVideoRules` sets the start
  (`start`), the loop on close (`originReturn`), an animation on open
  (`loopOpen`) and `prepareNeighbours`. The opened video's player is leased
  before the morph's first frame, and neighbours are prepared paused.
  `MediaViewer.videoStartOf` and `onVideoLeft` keep a host's place. A failed
  video shows `ViewerVideoFailure` with a retry.
- Embeddable pages: `ViewerPhotoPage` and `ViewerVideoPage`, over
  `ViewerVideoSession`.
- `GalleryPager` replaces the viewer's and the feed pager's `PageView`: one
  gesture owner decides once, from the down point, between a pinch, a pan
  of a zoomed picture, a dismiss drag (tested first) and a page drag, and
  swallows the distance that decided it; a zoomed picture pinned at its
  edge hands the rest of the pan on to the next page. Its values are
  `GalleryPagerPhysics` (claim, release, settle, ends, side taps),
  `GalleryPageTransition` (`stack`, `strip` with parallax, `instant`),
  `GalleryTapRules` (the double-tap wait, fired at the second press) and
  `GalleryKeepAlive`; pages attach `GalleryPageGestures` under a
  `GalleryPageScope`. `ViewerPolicy` gains `pager`, `transition`, `taps`,
  `dismissRatio`, `dismissClaim`, `zoomFocal`, `zoomFling`, `zoomBounce`
  and `pictureClickCloses`; `ViewerVideoRules` gains `doubleTapZooms` and
  `clickPlays`, `ViewerHoldSpeed` `minDuration`. `ViewerPhotoPage.onHoldStart`
  returns whether it took the press. Existing code that expected
  `ViewerPolicy.$Android` to dismiss downward only, or `$IOS` to close past
  a twelfth of the height, now sees both ways and a quarter.
- Viewer loading: `ViewerPolicy.loading` (`ViewerLoadingRules`). The page
  shown has a `ViewerPageStatus` (a spinner or arc for a photo, cancel and
  an arc for a video, download when it waits or failed), rebuilt after a
  frame in which it heard a change. A video's page shows one centre
  control: the status until the player's first frame (the
  `ViewerBufferingSpinner` holds back while it shows), then play / pause,
  with the spinner taking the button's place while it buffers
  (`ViewerBufferingSpinner.presence`, `suppressed`;
  `ViewerVideoControls.centreTaken`). The origin's frame stays over the
  preview and thumbnail until the first frame; a page paged away from keeps
  its player's last picture as its stand-in. A page with nothing to show is
  black.
- Viewer downloads: the item the viewer opened on (by its content key) asks
  for its content whatever the auto-download policy
  (`ContentView.requestsDownload`); other pages follow the policy. A
  download only the page started stops on close or paging away and keeps
  its bytes. `GalleryItem.descriptor` reaches the cache before a page
  attaches; `GalleryItem.downloadContext` is the page's tag;
  `GalleryItem.hasAudio`.
- `FeedListView` (plays every visible clip muted, preloads ahead, any item
  extent) and `FeedPagerView` (the most visible page plays; `muted` null
  keeps the policy's initial mute), built on `FeedController`, `FeedSlot`
  and `FeedClip` (`FeedListViewState.feed`, `FeedPagerViewState.feed`).
  `FeedClip` draws what the controller decides (`FeedItemState.clip`,
  `released`): a `PlayerView` while it holds a player, else the item's
  staged view with its `FeedItem.downloadContext`, the player fading in over
  it. Each `FeedItem.descriptor` reaches the cache before the item preloads
  or attaches.
- Feed status: `FeedClip(status:, badge:)`, and `status` / `badge` on
  `FeedListView` and `FeedPagerView`, lay the status control and badge over
  an item whatever draws it, over a `ContentPicture`, at the corner of the
  picture as it shows (a playing clip's cover fit fills the cell). A
  `FeedPagerView` page with a status control shows one centre control;
  otherwise it shows the buffering spinner past the delay
  (`FeedClip.showsBuffering`).

## 0.0.1

- Initial package skeleton.
