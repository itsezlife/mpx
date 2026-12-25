# mpx_library

Optional device media library, file intake and file sources for mpx: access with its transitions, albums, paged assets, change events, the original of an asset as a file, a fetcher that serves library thumbnails to the asset pipeline, folders, recent files and search for an in-app file browser, and a saver that writes photos, videos and files to the gallery or Downloads.

## Install

Not published yet. Depend on it from git:

```yaml
dependencies:
  mpx_library:
    git:
      url: https://github.com/itsezlife/mpx.git
      path: packages/mpx_library
```

## Usage

```dart
import 'package:mpx_library/mpx_library.dart';

final MediaLibrary library = PlatformMediaLibrary(); // or FakeMediaLibrary

if (library.access.value == LibraryAccess.notDetermined) {
  await library.requestAccess();
}
final albums = await library.albums();           // all-media first
final page = await library.page(albums.first.id, offset: 0, limit: 60);

for (final asset in page.assets) {
  // A grid cell draws the thumbnail key through the asset cache.
  final thumb = LibraryKeys.thumbnailDescriptorOf(asset, 256);
}

library.changes.listen((change) {
  // LibraryChange.album(...) or LibraryChange.reload(): read pages again.
});

// The host's fetcher routes library keys here, ahead of its network one.
final fetcher = LibraryFetcher(library);
```

Saving into the gallery, Downloads or a place the user picks:

```dart
final MediaSaver saver = PlatformMediaSaver(); // or FakeMediaSaver

final job = saver.save([
  SaveItem.file(path, name: 'photo.jpg', mimeType: 'image/jpeg',
      kind: SaveItemKind.photo),
], const SaveDestination.gallery());

job.progress.addListener(() => showProgress(job.progress.value));
final results = await job.results; // one SaveResult per item
```

Saving content by its key, downloaded first when it is not local, through
the composition's `TrackedTransfers`:

```dart
final saver = PlatformMediaSaver(transfers: transfers);

final job = saver.saveContent([
  SaveRequest(key, name: 'clip.mp4', mimeType: 'video/mp4',
      kind: SaveItemKind.video),
], const SaveDestination.gallery());
```

Browsing files inside the app:

```dart
final FileSource source = CombinedFileSource([
  ?PlatformFileSource.create(appFolder: appFolderPath),
  DirectoryFileSource(id: const FileRootId('projects'), path: projectsPath),
]);

for (final root in await source.roots()) {
  switch (root.reach) {
    case FileReach$Walked():
      final page = await source.page(root.id, FolderPath.top,
          offset: 0, limit: 100);
    case FileReach$SystemPicker():
      // Open FileIntake.pickFiles.
    case FileReach$MediaLibrary():
      // Show the library's items as files.
  }
}
```

Files to offer without browsing, and the host's own search (`mpx_ui`'s
`FileBrowserController` takes the file source, the list of recent sources and
the search, and does the asking):

```dart
final recents = RecentFilesFallback([
  ?PlatformRecentFiles.create(),  // Downloads, on Android
  sentFiles,                      // the host's own RecentFiles
]);
final RecentFilesChoice(:source, :outcome) =
    await recents.first(limit: 60, sort: FileSort.date);

final class ServerFileSearch implements FileSearchSource {
  @override
  Future<FileSearchOutcome> search(
    FileSearchQuery query, {
    FileCursor? cursor,
  }) async {
    final found = await api.files(query.text, from: cursor?.value);
    if (found.isEmpty) return const FileSearchOutcome.nothing();
    return FileSearchOutcome.page([
      FileSearchSection(found.month, found.files), // IntakeFiles
    ], next: found.next == null ? null : FileCursor(found.next!));
  }
}
```

## Features

- `MediaLibrary`: `access` as a `ValueListenable<LibraryAccess>`
  (`notDetermined`, `denied`, `restricted`, `limited`, `partial`, `full`),
  `requestAccess` (on Android a denied access is asked for again) with
  `canPrompt` (whether the system would still show its prompt),
  `manageSelected` (limited and partial access only),
  `openSettings`, `albums`, `page(album, offset, limit)`, `changes`,
  `thumbnail`, `original` (a `LibraryFileLease`) and `isCloudHeld`.
- `LibraryAsset`: platform id, kind (photo or video), subtypes (live, slow
  motion, time-lapse, favourite, screenshot, animated), dimensions,
  duration, created and modified dates, MIME type.
- `LibraryKeys`: an asset is `MediaKey.external('device-library:<id>')`; a
  thumbnail is a key of its own with its pixel size in it, so the asset
  cache keeps sizes apart. Descriptors for both.
- `LibraryFetcher`, a `ContentFetcher` over the library's thumbnails and
  originals; only a cloud-held original needs a download.
- `FileIntake`: the system file dialog (`pickFiles(filter, multiple)`) and
  the system camera (`captureWithSystemCamera(kind)`), answering
  `IntakeFile`s with a de-duplication key. A picked file is always a local
  path, never bytes in memory: Android copies each picked document into
  the plugin's cache as a stream, off the main thread; iOS imports it into
  the app's own folder; the desktops answer the chosen paths; the web
  answers the `File` handle.
- `FileSource`: the roots a file browser starts from, each with its reach
  and access, a walked root's levels by page (`FileEntry`: a folder, or a
  file as an `IntakeFile`), and a change signal per root. Nothing is asked
  before `requestAccess`. A level is read on a worker isolate at its first
  page, and later pages are cut from that reading.
- `RecentFiles`: files offered without browsing, by page, sorted by date or
  by name (`FileSort`). `PlatformRecentFiles` is the device's Downloads on
  Android; a host implements it for files the user sent before, and
  `RecentFilesFallback([local, sent])` takes the first that has files.
- `FileSearchSource`: the seam for a host's own search, by page, in sections
  the host names. `FileNameMatcher` finds the files at hand by name with
  nothing asked, ignoring case and across Cyrillic and Latin letters.
- `IntakeDropRegion` over a `DropSource` (enter / over / leave / release /
  drop, a size ceiling; the pointer's position local to the
  region while hovering and at the drop, so a host can split the region into
  zones, and `answers` to say where a drag is taken, refused in words or has
  nothing to be let go on). `DropOffer` tells
  before the drop what the platform does: the count, and per item the type,
  name, size and whether it is a folder; what is not told is null, and an
  offer may get better while the drag goes on. A dropped folder comes as its
  files and those one level below. A picture without a file, and
  one its source writes only after the drop, are written into the `directory`
  of `PlatformIntake.dropSource`; the host deletes them. `onRefused` hears of
  each item that gave no file, with why. A drop brings the window to the front
  on macOS only. The keyboard's modifiers are not told.
- `ClipboardReader`, `IntakeFiles.fromPath` / `fromBytes` for a host field
  that already reads pasted media, and `IntakeKind.classify` (photo, video,
  animation, audio, file).
- `MediaSaver`: a batch of photos, videos, animations and files saved as
  one `SaveJob` (progress over the batch, cancel, a result per item). A
  file sent to the gallery goes by its MIME type; a leased cache file is
  copied, never moved, and its lease released when its item ends. The
  saver knows no rights: the caller decides before it calls. It asks for
  its own `SaveAccess` (`access`, `requestAccess`; a batch asks once by
  itself), apart from the library's read access. `PlatformMediaSaver` saves
  on Android, iOS, macOS, Windows, Linux and the web.
- `MediaSaver.saveContent`: `SaveRequest`s (key, name, MIME type, kind) as
  one `SaveJob` over `mpx_core`'s `TrackedTransfers`: a content not local
  is downloaded as the user's tracked download (or joins one under way),
  leased, saved and released; one progress (download 90 %, copy 10 %, an
  item already local all copy); cancel stops only the downloads the job
  started. Without `TrackedTransfers` every item fails `unavailable`.

## Platforms

| Route | Android | iOS | macOS, other desktops | Web |
| --- | --- | --- | --- | --- |
| `PlatformMediaLibrary` | MediaStore (API 24+), partial access on 14+ | PhotoKit, limited access (opt-in) | none yet | none |
| `PlatformIntake.fileIntake()` | system dialog, camera intent | system dialog, image picker camera (opt-in) | system dialog | hidden file input |
| `PlatformFileSource.create()` | storage, removable volumes, app folder, gallery | gallery, system picker | none | none |
| `PlatformRecentFiles.create()` | Downloads and the folders the host names | none | none | none |
| `PlatformIntake.dropSource()` | drop region | drop region | drop region | DOM drag events |
| `PlatformIntake.clipboardReader()` | system clipboard | system clipboard | system clipboard | async clipboard |
| `PlatformMediaSaver` | MediaStore, public directories on API 28 and below | Photos, Documents or export picker | Photos, `~/Downloads`, save panel (macOS); Pictures, Videos, Downloads, save dialog (Windows, Linux) | browser download or save picker |

Android: albums are All media, All photos, All videos, the Camera folder,
then the other folders by their newest item; pages are newest first by
modified date (taken date on API 28 and below); MediaStore's change
notifications are collected for 2 s into one `LibraryChange.reload()`.
`manageSelected` asks again, so Android 14 shows its choice of items.
Originals are copied into the app's cache folder for the lease.

iOS: albums are Recents (newest first), Favorites, the non-empty smart
albums, then user albums, newest created first; albums other than Recents
are oldest first and `startsAtEnd`. Changes come out per album from
PhotoKit's change details. Originals download from iCloud with progress.

On the web a pick that answers nothing within a second of the window
getting its focus back ends empty (browsers say nothing when the dialog is
dismissed), and files are blob handles (`IntakeSource.blob`).

Native drag and drop and paste go through `super_drag_and_drop` and
`super_clipboard` 0.9: a dropped or pasted file URI comes back as its file,
pasted image data is written to a file. Their native core pins `win32` 5
(through `device_info_plus` < 12), so a host takes `share_plus` 12, not
13.

## Saving

Where each destination lands:

| Platform | `gallery(album:)` | `downloads(subfolder:)` | `ask()` |
| --- | --- | --- | --- |
| Android 10 and later | MediaStore images under `Pictures/<album>`, video under `Movies/<album>` | MediaStore downloads under `Download/<subfolder>` | create-document dialog, one per item |
| Android 9 and below | public Pictures or Movies directory | public Download directory | create-document dialog, one per item |
| iOS | one Photos change block | the app's Documents in Files, else the export picker | export picker over the batch |
| macOS | one Photos change block | `~/Downloads/<subfolder>` | save panel, one per item |
| Windows, Linux | Pictures or Videos folder, the album a sub-folder | Downloads | save dialog, one per item |
| Web | browser download | browser download | save picker where there is one, else a download |

A result is `saved(ref)` (a content URI, a Photos asset id or a path; null on
the web), `cancelled`, or `failed` with `accessDenied`, `noSpace`,
`unsupportedFormat` or `unavailable` and the platform's code. A named album
needs read and write access on iOS and macOS (see Permissions); the
Android album is a sub-folder and needs nothing.

A saved copy is dated by the save on every platform, so the gallery or
the folder lists it with the newest items, not beside the original: the
saver writes no date of its own (no `DATE_TAKEN` on Android, no creation
date on Apple, no file time on desktop). Where the platform reads a date
from the file itself (EXIF, a video's creation time), it uses that one.
A copy into iOS Documents is dated at the save rather than keeping its
source's dates.

Saving on Android: from API 29 a save is a MediaStore row inserted pending
(`IS_PENDING`), so other apps see nothing until every byte is in.
`gallery(album:)` is the images (photos, GIFs) under `Pictures/<album>` or
the video (videos, video animations) under `Movies/<album>`;
`downloads(subfolder:)` is the downloads under
`Download/<subfolder>`. The store renames a taken name and the result is
`renamed`. On API 28 and below the file is written hidden in the public
Pictures, Movies or Download directory, renamed into place (`name(1)` to
`name(10)` when taken) and handed to the media scanner. `ask` opens the
system's create-document dialog per item; dismissing it cancels the rest
of the batch. A save is always a copy (`move` deletes the host's file
after it). The copy runs off the main thread a few MiB at a time, with
progress and cancel; a cancelled or failed copy leaves nothing behind. The
ref is the content URI.

Saving on iOS: a batch is one native call and one atomic result.
`gallery(album:)` is one Photos change block for the whole batch, so one
prompt; each asset gets the item's name and its type from the MIME type.
A GIF animation saves as an animated
image, a video animation as a video. A named album is found or made in
the same block; under limited access, which cannot reach albums, the
assets are saved without it. `downloads(subfolder:)` copies into the app's
Documents, which the Files app shows when the host declares
`UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` in
`Info.plist`; without both the batch goes to the export picker, as `ask`.
A taken name there gets ` (1)`, ` (2)`, … before its extension, and a
failed copy takes back the copies made before it. `ask` opens the system
export picker over the whole batch; dismissing it cancels every item. A
cancel counts only before the block begins: once Photos or the picker has
the batch, it runs to its end. A failure is the batch's and carries the
platform's code (`photos.3305`, `cocoa.640`, …). A `SaveItem.bytes` item
is written to a temporary file under its name for the block and removed
after. The saved ref is the asset's local identifier, or the saved file's
path.

Saving on macOS: the gallery is Photos, one change block per batch as on iOS.
Downloads and `ask` are files written from Dart, item by item, with
progress and a cancel inside a copy: `~/Downloads/<subfolder>`, where a
taken name gets ` (1)`, and the system save panel, one per item, a dismissed one cancelling the rest of
the batch. An animation sent there is written as the file it is.

Saving on Windows and Linux: there is no gallery, so a save is a file in a
folder. `gallery(album:)` is the Pictures folder (photos, GIFs) or the
Videos folder (videos, video animations), with the album as a sub-folder;
`downloads(subfolder:)` is Downloads; `ask` opens the system save dialog
per item, and dismissing it cancels the rest of the batch. The folders are
the Windows known folders (a moved Downloads is found where it is) and the
XDG user directories (`user-dirs.dirs`, the home when a folder is not
set). A taken name gets ` (1)`, ` (2)`, … before its extension. The bytes go
into a hidden `.<name>.part` beside the name and are renamed over it at the
end, so the name never holds part of a file; a cancel or any failure
removes both. The copy streams on a worker isolate with progress and
cancel. Nothing to declare: no access is asked.

On the web every save is a download: `gallery` and `downloads` hand each
item to the browser (`<a download>`; the browser decides whether to ask
where, and an album or a sub-folder has no meaning there). `ask` opens the
browser's save picker for each item where it has one (Chromium) and writes
the item into the picked file; a dismissed picker cancels the rest of the
batch. Without a picker, or for an item the page has no user gesture left
to open one for, `ask` is a download too. A saved item is `saved(null)`:
the browser confirms nothing. Items are `SaveItem.bytes`, or a file in the
origin's private file system at the item's path. `saveContent` saves on
the web too: the bytes cache keeps content in browser storage and lends no
file, so a content already cached is read whole into memory and saved as
bytes with no download, and one not cached is downloaded once first. The
web needs no access and the host declares nothing.

## Browsing files

A storage root on Android is walked only where the system lets the app read
the tree, which the host's manifest decides; everywhere else it opens the
system picker, which needs no permission:

| Android | Walked when | Otherwise |
| --- | --- | --- |
| 11 and later | the user gave the app all-files access (`MANAGE_EXTERNAL_STORAGE`; the host asks) | system picker |
| 10 | the host declares `READ_EXTERNAL_STORAGE` and `android:requestLegacyExternalStorage="true"` | system picker |
| 9 and below | the host declares `READ_EXTERNAL_STORAGE` | system picker |

A walked root whose read permission was not asked for yet is `needsGrant`;
`requestAccess(root)` shows the prompt. The app's folder is always walked. A
volume mounted or removed changes the roots (`rootsChanged`), and a removed
one is `gone`. The storage is read again when the app resumes.

`PlatformRecentFiles` reads Downloads without asking for anything, so with
scoped storage it lists what the system shows the app: its own downloads, and
media the app has access to. A host that wants the section filled puts a
source of its own after it. A page states its order, or none, and then the
reader sorts it (`RecentFilesOutcome$Page.sortedBy`). No file and a failure are
outcomes, for recent files and for a search alike; neither throws.

`FileSearchSource` is asked for a query with something in it, page by page, in
sections the host names. `FileNameMatcher(query)` finds the files at hand
without it.

Events: category `files`, op enum `FilesOp` (`rootsListed`, `rootsFailed`,
`rootChanged`, `accessRequested`, `levelListed`, `levelFailed`,
`recentsListed`, `recentsFailed`, `recentsChosen`), with root ids, counts and
codes, never a name or a path.

## Opening files

`PlatformFileOpener.create()` gives a `FileOpener`: `open(path, name:,
mimeType:)` hands a local file to the system, `reveal(path)` shows a saved
file in the file manager. The file is copied first under `name` when its own
name differs (a cache file has none the user knows), a copy per source kept
for a day.

| Platform | `open` | `reveal` |
| --- | --- | --- |
| Android | `ACTION_VIEW` through the plugin's file provider; a type no app takes is tried as plain text, then `noHandler` | `unavailable` |
| iOS | a Quick Look preview over the app (its share button reaches the other apps and Files) | `unavailable` |
| macOS | the type's default app (`NSWorkspace`) | selected in the Finder |
| Windows | `explorer.exe` (the system's "open with" when no app is set) | `explorer.exe /select,` |
| Linux | `xdg-open` | the file manager's `ShowItems` over D-Bus, else the folder |
| Web | `unavailable` | `unavailable` |

The host declares nothing. Events: category `open`, op enum `FileOpenOp`
(`opened`, `openFailed`, `revealed`, `revealFailed`), with the platform,
the MIME top type and, on a failure, the result and the platform's code;
never a path or a name.

## Diagnostics

The saver reports under category `save` through `MpxDiagnostics`, op enum
`SaveOp`, never with a name, path, album, sub-folder, ref or URL. Every event
of a batch carries the `SaveJob`'s id as `jobId`; an item's carry its `index`.

| Ops | Meaning |
| --- | --- |
| `jobStarted`, `progress`, `jobFinished` | a batch began, moved (stage `download` or `copy`), ended with its counts |
| `itemSaved`, `itemFailed`, `itemCancelled` | an item's end, with the platform code on a failure and `renamed` on a taken name |
| `moveRefused`, `routedByMime` | a `move` of a cache file copied instead; a `file` routed to the gallery or refused by its MIME type |
| `accessRequested`, `defineMissing` | the access prompt and its result; a gallery batch refused for want of `MPX_LIBRARY_SAVE` |
| `changeBlock`, `albumSkipped`, `fallbackToAsk` | a Photos block's end and cancel phase; an album skipped under limited access; a save that went the `ask` way (`noFileSharing`, `noSavePicker`, `noActivation`) |
| `downloadStarted`, `downloadShared`, `leaseMissing`, `leaseReleased`, `trackedTransfersMissing`, `downloadsCancelled` | the `saveContent` steps, carrying the item's `mediaKey` |

## Permissions

The package declares no permission, so a host that only links it pays none.
A host that reads the library or saves declares them itself.

**Android** (`AndroidManifest.xml`):

```xml
<uses-permission android:name="android.permission.READ_MEDIA_IMAGES" />
<uses-permission android:name="android.permission.READ_MEDIA_VIDEO" />
<uses-permission android:name="android.permission.READ_MEDIA_VISUAL_USER_SELECTED" />
<uses-permission
    android:name="android.permission.READ_EXTERNAL_STORAGE"
    android:maxSdkVersion="32" />
```

**iOS**: PhotoKit and the system camera compile only when the host opts in
with the Swift conditions `MPX_LIBRARY_PHOTOS` and `MPX_LIBRARY_CAMERA`;
without them the library reports `restricted` and the camera intake is
unavailable. With CocoaPods, in the app's `Podfile`:

```ruby
post_install do |installer|
  installer.pods_project.targets.each do |target|
    flutter_additional_ios_build_settings(target)
    next unless target.name == 'mpx_library'
    target.build_configurations.each do |config|
      config.build_settings['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] =
        '$(inherited) MPX_LIBRARY_PHOTOS MPX_LIBRARY_CAMERA'
    end
  end
end
```

The host that opts in adds the usage strings to `Info.plist`:

```xml
<key>NSPhotoLibraryUsageDescription</key>
<string>Lets you pick photos and videos to share.</string>
<key>NSCameraUsageDescription</key>
<string>Lets you take a photo or a video to share.</string>
```

### Saving

`MediaSaver` asks for its own access, never the library's. What the host
adds, per platform:

| Platform | Access asked | The host adds |
| --- | --- | --- |
| Android 10 (API 29) and later | none | nothing |
| Android 9 (API 28) and below | `WRITE_EXTERNAL_STORAGE`, for the gallery and Downloads | the permission with `android:maxSdkVersion="28"` |
| iOS, macOS: gallery | Photos add-only access | `NSPhotoLibraryAddUsageDescription` and the `MPX_LIBRARY_SAVE` condition |
| iOS, macOS: gallery with an album | Photos read and write access | also `NSPhotoLibraryUsageDescription` and `MPX_LIBRARY_PHOTOS` |
| macOS sandbox | | `com.apple.security.personal-information.photos-library` for the gallery, `com.apple.security.files.downloads.read-write` for Downloads, `com.apple.security.files.user-selected.read-write` for the save panel |
| iOS, macOS: Downloads, the save dialog; Windows, Linux, web | none | nothing |
| iOS: Downloads shown in Files | none | `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` set to true in `Info.plist`; without them Downloads opens the export picker |

**Android** (`AndroidManifest.xml`):

```xml
<uses-permission
    android:name="android.permission.WRITE_EXTERNAL_STORAGE"
    android:maxSdkVersion="28" />
```

From API 29 an app adds media and downloads it owns to the MediaStore
without a permission, so the declaration stops at 28. A permission the host
did not declare reads `SaveAccess.restricted`.

**iOS and macOS**: the save code compiles only under the Swift condition
`MPX_LIBRARY_SAVE`, beside `MPX_LIBRARY_PHOTOS` and `MPX_LIBRARY_CAMERA`.
Without it the gallery reads `SaveAccess.unavailable` and a batch to it
fails every item `unavailable` (code `defineMissing`); Downloads and the save
dialog need no Photos code. Add-only access reads nothing, so a host that
only saves links no library reading. A named album needs read and write
access, so it also needs `MPX_LIBRARY_PHOTOS`; without it an album save is
`unavailable` too. In the `Podfile`'s `post_install`, as above:

```ruby
config.build_settings['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] =
  '$(inherited) MPX_LIBRARY_SAVE'
```

and in `Info.plist`:

```xml
<key>NSPhotoLibraryAddUsageDescription</key>
<string>Saves photos and videos to your library.</string>
```

A sandboxed macOS host adds to its entitlements:

```xml
<key>com.apple.security.personal-information.photos-library</key>
<true/>
<key>com.apple.security.files.downloads.read-write</key>
<true/>
<key>com.apple.security.files.user-selected.read-write</key>
<true/>
```

## Testing

`package:mpx_library/testing.dart` has `FakeMediaLibrary` (scripted access
transitions, generated assets, added albums, change events, slow cloud-held
originals), `FakeFileIntake` (scripted picks and captures),
`FakeDropSource`, `FakeClipboardReader`, `FakeMediaSaver` (a settable
`SaveAccess`), `FakeFileOpener` (records opens and reveals, a scripted
result), `FakeFileSource` (scripted roots, levels, access and removed
volumes), `FakeRecentFiles`, `FakeFileSearchSource`, and the
`MediaLibraryContract`, `FileIntakeContract`, `FileSourceContract`,
`RecentFilesContract`, `FileSearchContract`, `DropSourceContract`,
`ClipboardReaderContract` and `MediaSaverContract` suites every implementation meets. The web routes have
browser tests: `flutter test --platform chrome test/web`.

## Docs

- [Spec](../../docs/spec.md)
- [Package topology (ADR 0001)](../../docs/adr/0001-package-topology.md)
- [Library, intake, preparation and picking (ADR 0011)](../../docs/adr/0011-library-and-picking.md)
- [File browser (ADR 0014)](../../docs/adr/0014-file-browser.md)
