/// Optional media UI for mpx: a fullscreen media viewer, feed list and pager
/// widgets, a media picker with an editor, and a file browser.
///
/// `MediaViewer` pages through a host's `GallerySource`, opening from and
/// closing to each item's place on the host's surface through an
/// `OriginBridge`, with the gestures of a `ViewerPolicy` (`$Android`) and
/// the colours of the host's `ViewerTokens`. `ViewerOrigin`s under a
/// `ViewerOriginScope` are that bridge for thumbnails in any list; a
/// `ViewerController` drives the viewer, and its photo and video pages work
/// alone in a host's own pager.
///
/// `GalleryPager` is the viewer's pager, and any host's: one gesture owner
/// decides once, from the down point, between a pinch, a pan of a zoomed
/// picture, a dismiss drag and a page drag, with its own
/// `GalleryPagerPhysics`, tap timings and `GalleryPageTransition`; a zoomed
/// page hands the rest of a pan on to its neighbour at its edge.
///
/// `FeedListView` plays every visible clip of a list muted, as a list-mode
/// `FeedPolicy` of `mpx_player` says, and preloads the items ahead through
/// the core's asset cache scope. `FeedPagerView` plays the page shown with
/// sound and keeps its neighbours' players prepared, as a pager-mode policy
/// says. Both are built on `mpx_player`'s `FeedController` and `FeedSlot`;
/// `FeedClip` draws a slot's media in a host's own scrollable.
///
/// `LibraryGrid` shows a `mpx_library` album: fixed cells, thumbnails
/// through the asset cache, a `PickerSelection` (`OrderedPickerSelection`
/// by default) with numbered checks and swipe select, as a
/// `LibraryGridPolicy` (`$Android`, `$IOS`) says, and a camera slot the host
/// fills.
///
/// `FileRow` draws one file: its `FileBadge` (a thumbnail, or a tile with
/// the extension in its family's colour), its name cut in the middle
/// (`MiddleElidedText`), a subtitle, a trailing slot and a check, with a
/// `FileRowStyle` (`$Android`, `$IOS`). `FileSizeLabels` words a size in the
/// host's units.
///
/// `FileBrowserPolicy` (`$Android`, `$IOS`) holds how a file browser behaves
/// on a platform, `FileBrowserStyle` how it looks there. The policy's
/// `outcomeOf` answers what a tap, a long press, a returned system pick or
/// back does in a `FileBrowserState`.
/// `FileBrowserController` is the headless browser over a file source, recent
/// files and a host's search: the stack of levels, the search, the sort and
/// what is picked, each a listenable of its own. The picks go into a
/// `FileBrowserSelection` (`OrderedFileSelection` by default), and what
/// concerns the host comes to it as a `FileBrowserEvent`.
///
/// `FileBrowser` is the whole of it as one widget, for a route or a panel.
/// `FileBrowserList`, `FileBrowserHeader` and `FileBrowserSearchField` draw
/// the browser piece by piece, with the host's `FileBrowserSkin`: its
/// `FileBrowserStyle`, `FileBrowserLabels`, `FileBrowserTokens`, glyphs and
/// press feedback (`MpxPressBuilder`). A builder gives the gallery level:
/// `FileGalleryLevel`, the library grid picking items as files.
///
/// `PlayerVideoSurface` is the core's `VideoSurface` over a `PlayerPool`: what
/// a video editor shows and drives without knowing the player.
library;

export 'src/feed/feed_clip.dart';
export 'src/feed/feed_list_view.dart';
export 'src/feed/feed_pager_view.dart';
export 'src/files/file_badge.dart';
export 'src/files/file_browser.dart';
export 'src/files/file_browser_controller.dart';
export 'src/files/file_browser_event.dart';
export 'src/files/file_browser_glyph.dart';
export 'src/files/file_browser_header.dart';
export 'src/files/file_browser_level.dart';
export 'src/files/file_browser_list.dart';
export 'src/files/file_browser_notice.dart';
export 'src/files/file_browser_op.dart';
export 'src/files/file_browser_policy.dart';
export 'src/files/file_browser_recents.dart' hide FileRecentsReader;
export 'src/files/file_browser_search.dart'
    hide FileSearchReader, FileSearchScope;
export 'src/files/file_browser_search_field.dart' hide FileSearchInput;
export 'src/files/file_browser_selection.dart';
export 'src/files/file_browser_skin.dart';
export 'src/files/file_browser_style.dart';
export 'src/files/file_browser_taps.dart';
export 'src/files/file_browser_title.dart';
export 'src/files/file_gallery_level.dart';
export 'src/files/file_gallery_selection.dart';
export 'src/files/file_level_transition.dart';
export 'src/files/file_pick.dart';
export 'src/files/file_row.dart';
export 'src/files/file_row_style.dart';
export 'src/files/file_size_labels.dart';
export 'src/gallery/gallery_gesture_recognizer.dart' show GalleryDragPhase;
export 'src/gallery/gallery_keep_alive.dart';
export 'src/gallery/gallery_page_gestures.dart';
export 'src/gallery/gallery_page_transition.dart';
export 'src/gallery/gallery_pager.dart';
export 'src/gallery/gallery_pager_physics.dart';
export 'src/gallery/gallery_tap_recognizer.dart' show GalleryTapRules;
export 'src/haptics/mpx_haptics.dart';
export 'src/library/edge_auto_scroll.dart';
export 'src/library/edited_keys.dart';
export 'src/library/edited_mark.dart';
export 'src/library/excerpt_player_sources.dart';
export 'src/library/library_access_session.dart';
export 'src/library/library_album_choice.dart';
export 'src/library/library_album_menu.dart';
export 'src/library/library_album_switcher.dart';
export 'src/library/library_check.dart';
export 'src/library/library_grid.dart';
export 'src/library/library_grid_cell.dart';
export 'src/library/library_grid_diagnostics.dart';
export 'src/library/library_grid_layout.dart';
export 'src/library/library_grid_policy.dart';
export 'src/library/library_grid_tokens.dart';
export 'src/library/library_pages.dart';
export 'src/library/library_picker.dart';
export 'src/library/library_picker_banner.dart';
export 'src/library/library_picker_status.dart';
export 'src/library/library_player_sources.dart';
export 'src/library/picker_captures.dart';
export 'src/library/picker_edit_layer.dart';
export 'src/library/picker_edit_state.dart';
export 'src/library/picker_editor.dart';
export 'src/library/picker_selection.dart';
export 'src/library/picker_selection_preview.dart';
export 'src/library/picker_strip_controller.dart';
export 'src/library/picker_video_desk.dart';
export 'src/library/picker_viewer.dart';
export 'src/menu/presented_menu.dart';
export 'src/press/mpx_press.dart';
export 'src/press/request_guard.dart';
export 'src/text/middle_elided_text.dart';
export 'src/video/player_video_surface.dart';
export 'src/viewer/gallery_source.dart';
export 'src/viewer/media_viewer.dart';
export 'src/viewer/origin_bridge.dart';
export 'src/viewer/viewer_actions.dart';
export 'src/viewer/viewer_backdrop.dart';
export 'src/viewer/viewer_caption.dart';
export 'src/viewer/viewer_change.dart';
export 'src/viewer/viewer_chrome_overlay.dart';
export 'src/viewer/viewer_flight_layer.dart'
    show ViewerFlightLayer, ViewerFlightLink;
export 'src/viewer/viewer_loading.dart'
    show ViewerBufferingSpinner, ViewerPageStatus;
export 'src/viewer/viewer_menu.dart';
export 'src/viewer/viewer_origin.dart';
export 'src/viewer/viewer_photo_page.dart';
export 'src/viewer/viewer_policy.dart';
export 'src/viewer/viewer_policy_scope.dart';
export 'src/viewer/viewer_seek.dart';
export 'src/viewer/viewer_strip.dart';
export 'src/viewer/viewer_system_bars.dart';
export 'src/viewer/viewer_text.dart';
export 'src/viewer/viewer_tokens.dart';
export 'src/viewer/viewer_video.dart';
export 'src/viewer/viewer_video_host.dart';
export 'src/viewer/viewer_video_page.dart';
export 'src/viewer/viewer_video_session.dart';
