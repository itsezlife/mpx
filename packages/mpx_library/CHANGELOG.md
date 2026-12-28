# Changelog

## Unreleased

- `MediaLibrary.requestAccess` asks again for a denied access on Android,
  where the system prompts once more after the first denial; before, one
  denial left only the settings. `MediaLibrary.canPrompt` (new on the
  interface: a library of your own needs it) says whether the system would
  still prompt, so a host opens the settings only once it does not.
- `FakeMediaLibrary` scripts it with `promptsLeft`, and a slow or failing
  read of the albums with `albumsHeld` and `albumsError`.
- `FileSearchSource`: the seam for a host's own file search, a
  `FileSearchQuery` and a `FileCursor` in, a `FileSearchOutcome` (a page of
  sections, nothing, failed) out. `FileNameMatcher` finds the files at hand
  by name, ignoring case and across Cyrillic and Latin letters.
  `FakeFileSearchSource` and `FileSearchContract` are in `testing.dart`.
- `RecentFiles`: files offered without browsing, by page, with a typed
  `RecentFilesOutcome` (a page, nothing, failed) and a kind (local, sent).
  `PlatformRecentFiles.create(folders:)` lists Android's Downloads, newest
  first; `RecentFilesFallback` takes the first source that has files.
  `FakeRecentFiles` and `RecentFilesContract` are in `testing.dart`.
- `FileSource`: the files a user can browse inside the app. It offers
  `FileRoot`s, each with a `FileReach` (walked, system picker, media
  library) and a `FileRootAccess`, and lists a walked root's levels by page:
  folders first, files by `FileSort`, hidden entries left out.
  `PlatformFileSource.create(appFolder:)` gives Android's storage, app folder
  and gallery, and iOS's gallery and system picker; `DirectoryFileSource`
  offers a folder of the host's, `CombinedFileSource` joins sources.
  `FakeFileSource` and `FileSourceContract` are in `testing.dart`. Events
  under category `files` (`FilesOp`), a failure with its error's type and
  stack and without a name or a path. The plugin declares no new permission.
- `IntakeKind.isMedia`: a photo, a video or an animation.
- `DropOffer.items`: how many things a drag carries, and per item its MIME
  type, name, size and whether it is a folder, as far as the platform tells
  (null where it does not). `DropOver.offer` brings what is learned while the
  drag goes on.
- `IntakeDropRegion.answers` says what becomes of a drag where it is
  (`DropAnswer`): taken, refused in words once let go, or nothing there at
  all. `onHover` follows the pointer; `onRelease` is called
  as the drag is let go, before its files are read.
- A dropped picture without a file, and a file its source writes only once it
  is let go (a browser's picture, a mail attachment), come as files in the
  `directory` given to `PlatformIntake.dropSource`; they were refused.
  `DropOfferItem.isBitmap`, `isPromised` and `isTakeable` tell them apart
  before the drop.
- `DropRefusal` gains `unreadable`, `emptyFolder` and `notHere`: every item
  that gives no file says why.
- A drop brings the window to the front on macOS
  (`NativeDropSource.bringsWindowToFront`).
- A dropped folder is its files and those one level below, by name
  (`IntakeFiles.inFolder`); it was refused.
- A drag no longer ends on macOS, Windows and Linux while the pointer rests
  over the region for half a second.
- Breaking for a host's own `DropSource`: `watchdog` (null where the platform
  tells every leave) and `wrap`'s `answers`. `IntakeDropRegion.watchdog` is
  gone. `DropDone.refusals` replaces its count `refused`. `DropEvent` gains `DropRelease`; a source without it is taken to let
  go at `DropDone`.
- `LibraryAsset.name`: the original's file name, read with the page. On
  iOS each asset also carries `byteSize` and `mimeType` now, from the
  resource `original` lends (the full-size render of an edit, named after
  the original with the render's extension); before, iOS gave neither, so
  an item sent as a file had no name, size or type before it was read.
  Android reads the name from `DISPLAY_NAME`. The asset wire map gains
  `name`.

- `FileOpener` opens a local file with what the system has for it (the
  type's app on Android, macOS, Windows and Linux; a Quick Look preview on
  iOS) and shows a saved file in the file manager (`reveal`, desktops).
  `PlatformFileOpener.create()` gives the platform's; `FakeFileOpener` is
  in `testing.dart`. Events under category `open` (`FileOpenOp`).
- `pickFiles` on Android no longer runs out of memory on a pick of several
  large files. It went through `file_selector`, which reads each picked
  file whole and sends its bytes over the channel; the plugin now picks
  the documents itself and copies each into its cache as a stream on its
  pool, answering paths only. A document that cannot be read, or that
  resolves into the app's own data folder, is left out of the answer.
- `FakeMediaLibrary` lends each original as a file of its own and deletes
  it on release, as a platform's copy goes: a host that reads a lent file
  after its release fails in tests as it does on a device.
- `MediaSaver` saves photos, videos and files to the gallery
  (`gallery(album:)`), Downloads (`downloads(subfolder:)`) or a place the
  user picks (`ask()`), a batch as one `SaveJob` with one progress, a
  cancel and a `SaveResult` per item. `saveContent(requests, destination)`
  saves contents by key, downloading those not local through `mpx_core`'s
  `TrackedTransfers`.
- `SaveAccess`, apart from `LibraryAccess`: `access` reads it,
  `requestAccess` asks ahead, a batch asks once by itself. Apple's add-only
  access compiles under `MPX_LIBRARY_SAVE`.
- A saved copy is dated by the save, so it is listed with the newest items
  and not beside the original. `SaveItem` and `SaveRequest` no longer take
  a `createdAt`: Android writes no `DATE_TAKEN`, Photos gets no creation
  date and desktop files keep the time they were written. A copy into iOS
  Documents no longer keeps its source's dates.
- `PlatformMediaSaver` saves on Android, iOS, macOS, Windows, Linux and the
  web; the README lists where each destination lands and what a host
  declares.
- Diagnostics under category `save` (`SaveOp`), listed in the README.
- `testing.dart`: `FakeMediaSaver`, `MediaSaverContract` and
  `MediaSaverHarness`.
- `MediaLibrary.missing`: which of some assets the library no longer
  holds, for a host checking its selection after a change.
  `LibraryAsset.byteSize` (Android). A host that implements `MediaLibrary`
  adds `missing`.
- `MediaLibrary.playable`: the URI a player reads a library video from in
  place (Android's content URI, the iOS original's file URL). A host that
  implements `MediaLibrary` adds it.
- `MediaLibrary`: access with its transitions, albums, pages by offset,
  change events, thumbnails, originals as file leases.
- `LibraryKeys` and `LibraryFetcher`: library assets and their thumbnail
  sizes as `MediaKey`s, served to the asset pipeline.
- `FileIntake` and `IntakeFile`: the system file dialog and the system
  camera.
- `testing.dart`: `FakeMediaLibrary`, `FakeFileIntake`,
  `MediaLibraryContract`, `FileIntakeContract`.
- `PlatformMediaLibrary`: MediaStore on Android (partial access on 14+,
  debounced changes), PhotoKit on iOS under `MPX_LIBRARY_PHOTOS` (limited
  access, change details, iCloud originals with progress).
- `PlatformIntake`: the system file dialog everywhere, the system camera on
  Android and on iOS under `MPX_LIBRARY_CAMERA`, and on the web a file
  input, DOM drag events and the async clipboard.
- `IntakeDropRegion`, `DropTracker`, `ClipboardReader`, `IntakeFiles`,
  `IntakeKind`; `testing.dart`: `FakeDropSource`, `FakeClipboardReader`.
- Native drag and drop and paste through `super_drag_and_drop` and
  `super_clipboard` (`DropSource.wrap` puts the drop region around the
  host's widget); drop events carry the pointer position, which
  `IntakeDropRegion` hands over local to the region (`DropHover`,
  `IntakeDrop`); `DropSourceContract`, `ClipboardReaderContract`.
- The plugin declares no permission; its manifest holds only the system
  camera's file provider.

## 0.0.1

- Initial package.
