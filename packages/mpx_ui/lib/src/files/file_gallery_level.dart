import 'package:flutter/widgets.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/files/file_browser_controller.dart';
import 'package:mpx_ui/src/files/file_browser_level.dart';
import 'package:mpx_ui/src/files/file_gallery_selection.dart';
import 'package:mpx_ui/src/library/library_album_choice.dart';
import 'package:mpx_ui/src/library/library_album_menu.dart';
import 'package:mpx_ui/src/library/library_album_switcher.dart';
import 'package:mpx_ui/src/library/library_grid_policy.dart';
import 'package:mpx_ui/src/library/library_grid_tokens.dart';
import 'package:mpx_ui/src/library/library_picker.dart';
import 'package:mpx_ui/src/library/library_picker_banner.dart';
import 'package:mpx_ui/src/library/library_picker_status.dart';
import 'package:mpx_ui/src/press/mpx_press.dart';
import 'package:mpx_ui/src/text/mpx_text_root.dart';

/// What a file browser shows its gallery root with. The grid's platform form
/// is the browser's (`FileBrowserPolicy.grid`).
@immutable
final class FileBrowserGallery {
  /// Creates the parts of the level.
  const FileBrowserGallery({
    required this.library,
    required this.labels,
    required this.stateLabels,
    this.tokens = const LibraryGridTokens(),
    this.albumMenu,
    this.statusBuilder,
    this.bannerBuilder,
  });

  /// The media library shown.
  final MediaLibrary library;

  /// The grid's words.
  final LibraryGridLabels labels;

  /// The words of the access states, the banners and the album switcher.
  final LibraryPickerLabels stateLabels;

  /// The colours and text styles of the grid and the switcher.
  final LibraryGridTokens tokens;

  /// Presents the album list in the host's own look; the package's own list
  /// when null.
  final LibraryAlbumMenuPresenter? albumMenu;

  /// Draws the states without a grid; see [FileGalleryLevel.statusBuilder].
  final LibraryPickerStatusBuilder? statusBuilder;

  /// Draws the banners over the grid's items; see
  /// [FileGalleryLevel.bannerBuilder].
  final LibraryPickerBannerBuilder? bannerBuilder;
}

/// The gallery level of a file browser (`FileBrowserLevel$Gallery`): the
/// media library's grid, whose items are picked as files.
///
/// A tap on a picture or its check toggles the item in the browser's one
/// selection ([FileGallerySelection]); opened for one file, a tap delivers
/// it. No viewer opens and there is no camera slot. Refusals and delivers
/// reach the host as the browser's events.
///
/// The library's access is this level's business alone: it is asked for
/// when the level is first built, so build it only for the gallery level,
/// and the denied, limited and empty states show here, in the words of
/// [stateLabels] or as the host's [statusBuilder] draws them.
///
/// Back and the title are the browser's header's. With [albums] the album
/// switcher is left to that header, which places a [FileGalleryTitle] over
/// the same choice; without it the switcher stands over the grid.
class FileGalleryLevel extends StatefulWidget {
  /// Creates the level of [controller] over [library].
  const FileGalleryLevel({
    required this.controller,
    required this.library,
    required this.labels,
    required this.stateLabels,
    this.albums,
    this.policy,
    this.tokens = const LibraryGridTokens(),
    this.albumMenu,
    this.physics,
    this.scrollController,
    this.statusBuilder,
    this.bannerBuilder,
    this.press,
    super.key,
  });

  /// The browser.
  final FileBrowserController controller;

  /// The media library shown.
  final MediaLibrary library;

  /// The grid's words.
  final LibraryGridLabels labels;

  /// The words of the access states, the banners and the switcher.
  final LibraryPickerLabels stateLabels;

  /// The album choice shared with the header's [FileGalleryTitle], over the
  /// same [library]; the host owns it. Each visit starts at the first album:
  /// the choice is reset once the level has given way. Null for a switcher
  /// over the grid.
  final LibraryAlbumChoice? albums;

  /// The grid's platform values; null for those of the browser's policy
  /// (`FileBrowserPolicy.grid`).
  final LibraryGridPolicy? policy;

  /// The grid's colours and text styles.
  final LibraryGridTokens tokens;

  /// Presents the album list of the switcher over the grid; see
  /// [LibraryPicker.albumMenu]. A [FileGalleryTitle] has its own.
  final LibraryAlbumMenuPresenter? albumMenu;

  /// The grid's scroll physics.
  final ScrollPhysics? physics;

  /// The grid's scroll controller, or null for its own. Not one another
  /// level's list holds: both are on screen while the level changes.
  final ScrollController? scrollController;

  /// Draws a state without a grid (loading, failed, denied, restricted, an
  /// empty album) in place of the picker's own; see [LibraryPicker.statusBuilder]. No grid
  /// holds [scrollController] then, so the host's state may scroll on it.
  final LibraryPickerStatusBuilder? statusBuilder;

  /// Draws a banner (limited or partial access) in place of the picker's
  /// own; see [LibraryPicker.bannerBuilder].
  final LibraryPickerBannerBuilder? bannerBuilder;

  /// The press feedback of the level's controls; null for the stock
  /// highlight.
  final MpxPressBuilder? press;

  @override
  State<FileGalleryLevel> createState() => _FileGalleryLevelState();
}

class _FileGalleryLevelState extends State<FileGalleryLevel> {
  final GlobalKey<LibraryPickerState> _picker = GlobalKey();
  late FileGallerySelection _selection = _join();

  @override
  void initState() {
    super.initState();
    widget.controller.change.addListener(_onChange);
  }

  @override
  void dispose() {
    widget.controller.change.removeListener(_onChange);
    super.dispose();
  }

  // Once the level has given way, not while it is still seen leaving.
  void _onChange() {
    if (widget.controller.change.value != null) return;
    switch (widget.controller.level) {
      case FileBrowserLevel$Gallery():
        break;
      case FileBrowserLevel$Root() || FileBrowserLevel$Folder():
        widget.albums?.reset();
    }
  }

  FileGallerySelection _join() => FileGallerySelection(
    widget.controller,
    assetOf: (id) => _picker.currentState?.pages?.assetOf(id),
  );

  @override
  void didUpdateWidget(FileGalleryLevel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.change.removeListener(_onChange);
      widget.controller.change.addListener(_onChange);
      _selection = _join();
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.controller.change,
    // A swipe begun while the browser ignores taps would go on to select by
    // a first cell that never took its state.
    builder: (context, change, picker) =>
        IgnorePointer(ignoring: change != null, child: picker),
    child: LibraryPicker(
      key: _picker,
      library: widget.library,
      selection: _selection,
      labels: widget.labels,
      stateLabels: widget.stateLabels,
      policy: widget.policy ?? widget.controller.policy.grid,
      tokens: widget.tokens,
      albumChoice: widget.albums,
      albumMenu: widget.albumMenu,
      tapSelects: true,
      swipeSelects: !widget.controller.singleSelect,
      onRemoved: _selection.drop,
      physics: widget.physics,
      controller: widget.scrollController,
      statusBuilder: widget.statusBuilder,
      bannerBuilder: widget.bannerBuilder,
      press: widget.press,
    ),
  );
}

/// The title of the gallery level in a file browser's header: the album
/// switcher of the grid shown, over the same [albums] as its
/// [FileGalleryLevel].
///
/// While there is no album to choose (the library is still read, or may not
/// be) it shows [child], the level's plain title
/// (`FileBrowserTitle`). It takes the width it is
/// given, which must be bounded.
class FileGalleryTitle extends StatelessWidget {
  /// Creates the title.
  const FileGalleryTitle({
    required this.albums,
    required this.labels,
    required this.child,
    this.policy = LibraryGridPolicy.$Android,
    this.tokens = const LibraryGridTokens(),
    this.albumMenu,
    this.press,
    super.key,
  });

  /// The choice the level's grid follows.
  final LibraryAlbumChoice albums;

  /// The switcher's words.
  final LibraryPickerLabels labels;

  /// The switcher's platform form.
  final LibraryGridPolicy policy;

  /// The switcher's colours and text styles.
  final LibraryGridTokens tokens;

  /// Presents the album list in the host's own look; the package's own list
  /// when null.
  final LibraryAlbumMenuPresenter? albumMenu;

  /// The switcher's press feedback; null for the stock highlight.
  final MpxPressBuilder? press;

  /// The title without an album.
  final Widget child;

  @override
  Widget build(BuildContext context) => MpxTextRoot.wrap(
    context,
    ListenableBuilder(
      listenable: albums,
      builder: (context, _) => switch ((albums.albums, albums.selected)) {
        (final offered?, final selected?) => LibraryAlbumSwitcher(
          albums: offered,
          selected: selected,
          onSelected: albums.choose,
          labels: labels,
          policy: policy,
          tokens: tokens,
          presentMenu: albumMenu,
          press: press,
        ),
        _ => child,
      },
    ),
  );
}
