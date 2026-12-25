# ADR 0014: File browser

A host lets the user pick files inside the app: from the entry points the
device or the host offers, from folders walked level by level, from files
offered without browsing, and by search. mpx holds it in the two packages
that already hold picking. `mpx_library` gains the **file source** (roots,
levels, access), the **recent files** seam with a stock local source, and the
**file search source** seam. `mpx_ui` gains the **file browser**: a
widget-free controller (level stack, loading, recents, search, sort), a
selection seam, a per-platform policy, and the pieces that draw it (list,
header, search field, file row, **file badge**). The browser hands the host
picks; mpx knows nothing of chats, messages, captions or sending. Desktop and
web hosts keep the system file picker alone.

**Status**: Accepted (decided with the maintainer 2026-12-24)
**Relates to**: 0001, 0006, 0011, 0013
**Amends**: 0011 (the intake is no longer the only way to a file on Android
and iOS; the library grid becomes reachable as a level of the browser)

## Context

ADR 0011 gave hosts the system file dialog, drop and paste, and a grid over
the photo library. A host that wants the user to pick a document had the
dialog and nothing else: no list of files to choose from, no search, no file
row to draw. chat_scroll_view's first picker cut the in-app screen for that
reason (its ADR 046).

The four messenger clients were read end to end (chat_scroll_view
`.scratch/file-browser/research/`, file and line per fact). They agree on
this much:

- Desktop and web have no in-app file screen. The system dialog, a drop and a
  paste lead to one confirmation.
- Android and iOS have one: rows that start something (a storage root, the
  gallery as files, the system picker), then files offered without browsing,
  then search.
- The two mobile clients fill the same slots from different places. "Recent
  files" is the device's Downloads on Android and the user's previously sent
  files, from the server, on iOS. Search is local plus server on Android and
  server only on iOS. A tap marks a file on Android and sends it on iOS.
- On Android 11 and later the in-app folder walk covers only the app's own
  folder; a storage root opens the system picker, because the client does not
  hold all-files access.

So the mechanism is one (roots, levels, recents, search, selection) and the
values differ by platform and by what the host can provide. Nothing in it is
a chat's.

## Decision

### Packages

No new package and no new edge: `mpx_ui -> mpx_library` exists (ADR 0011).

| Package | Gains | Never |
| --- | --- | --- |
| `mpx_library` | The **file source** seam and the platform source; the **recent files** seam and the local source; the **file search source** seam; file classification already there | Widgets; a permission prompt of its own beyond what a root's access needs; anything about sent messages |
| `mpx_ui` | The **file browser** controller, its selection seam, its policy and tokens, the list, header, search field, composite, file row and file badge | A sheet, a route, a theme of its own, a network or message search |

### File source (`mpx_library`)

| Area | Decision |
| --- | --- |
| Seam | `FileSource`: the **file roots** it offers, a level's entries by page for a root and a path under it, and each root's access. A host composes sources: the platform one, its own trees, both |
| File root | An id, a kind (device storage, removable storage, the app's folder, the gallery as files, a host kind), and a **reach**: sealed, *walked* (the browser lists its levels) or *system picker* (the root opens the system file picker). The gallery root's reach is the media library |
| Level entry | Sealed: a folder (name, path under the root) or a file (an **intake file**, so a pick from the browser and a pick from the dialog are the same value). Folders first, by name; files by the browser's sort. Hidden entries are left out |
| Access | Per root: available, needs a grant (with the call that asks), denied, gone (a removed volume). The browser never asks on show, at any level: a walked root that needs a grant asks when the user opens it, and the gallery level asks through the media library's own access when it is opened |
| Changes | A root reports when its tree changed (a volume mounted or removed); the browser re-lists the level it shows |
| Android | Device and removable storage are *walked* only where the OS lets the app read the tree (API 29 and lower, or all-files access granted to the host's app); otherwise *system picker*. On API 29 and lower that takes a declared `READ_EXTERNAL_STORAGE` and, on 29, the old storage model; without them nobody can grant the walk, so the root is a *system picker*. The app's folder is walked. No permission is declared by the plugin |
| iOS | No walked device root. The system picker root and the gallery root only; a host may add its own walked trees (the app's documents folder) |
| Desktop, web | No platform source. Hosts use the intake |

### Recent files (`mpx_library`)

| Area | Decision |
| --- | --- |
| Seam | `RecentFiles`: pages of intake files in an order the source states, with a typed outcome (a page, nothing, failed). Two kinds: **local** (found on the device) and **sent** (files the user sent before; the host's, since only it knows them) |
| Local source | Android: the public Downloads folder, non-recursive, what the OS lets the app read, newest first; the host may name more folders. iOS and the others: none |
| Sort | By date or by name, the browser's choice, applied by the source when it can and by the browser otherwise |
| Fallback | The browser takes an ordered list of sources and shows the first that has files. A host that passes local then sent gets sent files when the device offers none |

### File search (`mpx_library`)

| Area | Decision |
| --- | --- |
| Local | The browser's own: the shown level's files, and the recent files at the root; a case-insensitive substring of the name, with a transliterated form of the query tried as well; not recursive |
| Seam | `FileSearchSource`, optional, the host's: a query and a cursor in, a page of sections (a header and intake files) out. Shown under the local matches. Stale answers are dropped by the request's order |
| Filters | None in the seam now. The query is a value type so that filters join it later without a new seam |

### File browser (`mpx_ui`)

| Area | Decision |
| --- | --- |
| Controller | `FileBrowserController`, widget-free: the level stack (root list, folders, the gallery level), each level's phase (loading, ready, empty, failed, no access), the recent files' phase, the search (closed, typing, results with their own phases), the sort. `open(root)`, `enter(folder)`, `back()` (search first, then one level; false at the root with search closed), `openSearch`, `query`, `closeSearch`, `toggleSort`. Listenable per part, so a header rebuilds without the list. A level change in flight holds `open`, `enter`, `back`, `openSearch` and `toggleSort`. A host leaves out a root it has no place for with `offersRoot`, not by wrapping the source |
| Selection | A seam shaped like the grid's picker selection: contains, toggle, the place of a pick among everything selected, a gate that refuses a file with a typed reason, a change signal. A reason only the host knows travels as the host's own value (`FileRefusal.host`), so no adapter maps it onto another one. A default ordered implementation; a host with its own selection implements the seam. Selection survives level changes and search |
| Tap | The policy's **tap action**: *toggle* the file in the selection, or *deliver* it at once (the browser reports one pick and the host finishes). Under *deliver*, a long-press offers "Select" and the browser enters selecting, where a tap toggles. Single select always delivers |
| System pick | The policy's **system pick result**: *join* the selection or *deliver*. Both stock presets join; see *Why* |
| Files picked elsewhere | A selected file that neither the level nor the recent files show (from the system picker, from a folder) would be counted and never seen. The root lists such files in a section of their own above the recent ones, as ordinary rows a tap lets go; the policy may turn it off, both presets have it. Picking one again from the system picker keeps it |
| Action rows | The root level's first section, in the policy's order: the roots the source offers, then rows the host adds (a label, a glyph, a callback). A host's row is how a scanner or any other entry joins without a change here |
| Gallery level | The gallery root opens the library grid as a level of the same stack, with the same header and back. Its picks reach the host marked as files (a `FilePick.asset` in the browser's one selection). A tap on a picture toggles it, as one on its check does: no viewer, no camera slot. The album switcher goes to the header's title through a `LibraryAlbumChoice`, which owns the albums and the one shown; the grid and the header both read it. The library's access is asked for and shown on this level only |
| File filter | What may be picked: any file, images, audio, or a host predicate. Files outside it are drawn disabled |
| Pieces | `FileBrowserList` (the level, a scrollable the host gives a controller and physics), `FileBrowserHeader` (back, title, search and sort buttons), `FileBrowserSearchField`, and `FileBrowser`, the three in a column for a host with no header of its own: it owns the album choice of the gallery level, keeps clear of the safe area and the keyboard, and takes the system's back before its route does (held during a level change). The host places the pieces; mpx ships no sheet and no route |
| File row and badge | `FileRow` and `FileBadge` are public on their own: a thumbnail when the file has one, otherwise a tile coloured by the extension's family with the extension text; a name elided in the middle; a subtitle the policy composes (size, or size and date). A host's confirm surface draws the same row |
| Policy | `FileBrowserPolicy.$Android` and `$IOS`, `forPlatform`; a host may pick either. Tap action (`$Android` toggle, `$IOS` deliver), system pick result, where the search field sits (`$Android` in the header, `$IOS` a bottom field), when the search button shows (`$Android` at the root or in a folder with files, `$IOS` above ten recent files or while loading), debounces, whether sort is offered (`$Android` yes), the subtitle's form, how long a level change holds the taps, whether files picked elsewhere are listed, the grid policy of the gallery level (so the two cannot differ by accident). It holds behaviour and imports no widgets. Values come from the teardown |
| Style | `FileBrowserStyle.$Android` and `$IOS`, `forPlatform`: the metrics of rows, sections, header, search field, placeholders and notices, and the form of the level transition. The skin carries it to the pieces |
| Tokens and labels | Colours, type and every string from the host, as for the grid. Empty, no-results, failed-search and no-access states are a host slot with a picture and a text by default; a host may give the picture alone and keep the stock layout and words. A search whose host source failed is never "no results": local matches still show, and without one the failed state does |
| Guards | A level change in flight drops a second one; a tap during the level transition is ignored; a deliver is reported once per browser, until a host whose finish was refused resumes picking (`resumePicking`) |
| Refusals | A refused toggle goes to the host with its reason; the package plays no feedback beyond the policy's haptic |
| Semantics | Name, size, kind and selection state per row; folders and action rows as buttons; RTL through `Directionality` |
| Diagnostics | Listing, recents and search report through ADR 0013's events: ids, counts and codes, never a file name |

### What stays with the host

The surface that shows the browser (a sheet page, a route, a panel) and its
back handling; the sent-files source and the search source; the feedback for
a refusal; what a pick becomes; the caption, the send button and the
confirmation, where there is one.

## Why

- **In mpx, not in the chat.** A profile's document upload, an editor's
  import and a chat's attach all need the same screen. The grid went the same
  way in ADR 0011.
- **A controller and pieces, not one widget.** A host sheet has its own
  pinned header and its own back; a browser that drew a header inside its
  list would put a header under a header. The composite covers the host that
  has neither.
- **Roots with a reach, not a storage walker.** On current Android most of
  the tree is behind the system picker. A reach on the root lets one screen
  hold a walked folder, a system picker row and a host's own tree, and lets a
  host with all-files access switch the walk on without a second screen.
- **Two recent sources behind one seam.** The reference clients mean two
  different things by the same header. One seam with an ordered fallback
  serves both and keeps the section from being empty on a scoped-storage
  device.
- **The system pick joins the selection.** Both reference clients send a
  system pick at once, with no caption and no way back. A browser that has a
  selection gains nothing by skipping it, so both presets join. A host that
  wants the reference behaviour sets *deliver*.
- **No prompt on show.** The reference Android client asks for the media
  permission before the tab opens. Nothing on the root level needs it: the
  system picker needs no permission and the app's folder is the app's. What
  asks is a level the user opened: a walked storage root that needs a grant
  (Android 10 and lower), and the gallery level through the media library's
  own access.

## Rejected

- **A file mode of the library grid.** The grid is a fixed-extent mosaic over
  paged library assets; a file list has folders, sections and search. They
  share a selection shape and nothing else.
- **A walked browser on desktop.** It would repeat the system's file manager;
  no reference client has one. On the web the page cannot read a tree at all.
- **All-files access by default.** The store grants it to file managers and
  the like; a picker that needs it cannot ship in most apps.
- **Filter chips for chat and date in the search.** That is a message search
  with its own model. The seam leaves room; it is not designed here.
- **A stock sheet in mpx.** mpx has no sheet surface, and each host already
  has one.

## Consequences

- `mpx_library` gains platform code on Android (listing a tree, Downloads)
  and none elsewhere; `mpx_ui` gains the browser beside the grid.
- The grid gains a way to be hosted as a level: its header and back come from
  the browser, and its picks carry the "as file" mark.
- chat_scroll_view's Files page becomes a host of the browser (its ADR 060)
  and its confirm box draws `FileRow`.
- A glossary for mpx is still owed; until it exists the terms are defined in
  chat_scroll_view's Attach glossary and in this ADR.

## Later

Document scan and an audio mode (playback preview, a mini player) as their
own decisions; search filters; a walked source for macOS; renaming a picked
file.

## Provenance

chat_scroll_view ADR 060 and `.scratch/file-browser/` (spec; research
`android.md`, `ios-desktop-web.md`). Decided with the maintainer 2026-12-24:
the browser in mpx, no in-app screen on desktop and web, roots with a reach,
two recent sources with a fallback, tap action by platform, the system pick
joining the selection, the gallery as a level, local search plus a host seam,
a controller with separate pieces, no permission prompt on show, two
platform presets with host slots for the empty states.

## Related

ADR 0011 (library, intake, grid), 0006 (the viewer, which the gallery level
does not open), 0013 (diagnostics).
