import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/files/file_browser_controller.dart';
import 'package:mpx_ui/src/files/file_browser_header.dart';
import 'package:mpx_ui/src/files/file_browser_level.dart';
import 'package:mpx_ui/src/files/file_browser_list.dart';
import 'package:mpx_ui/src/files/file_browser_policy.dart';
import 'package:mpx_ui/src/files/file_browser_search_field.dart';
import 'package:mpx_ui/src/files/file_browser_skin.dart';
import 'package:mpx_ui/src/files/file_gallery_level.dart';
import 'package:mpx_ui/src/library/library_album_menu.dart';
import 'package:mpx_ui/src/library/library_grid_tokens.dart';
import 'package:mpx_ui/src/library/library_picker.dart';

/// What a [FileBrowser] shows its gallery root with. The grid's platform
/// form is the browser's ([FileBrowserPolicy.grid]).
@immutable
final class FileBrowserGallery {
  /// Creates the parts of the level.
  const FileBrowserGallery({
    required this.library,
    required this.labels,
    required this.stateLabels,
    this.tokens = const LibraryGridTokens(),
    this.albumMenu,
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
}

/// A whole file browser over [controller], for a host with no header of its
/// own: a route, a panel, a pane.
///
/// It is the pieces put together: a [FileBrowserHeader], a
/// [FileBrowserList] under it, the [FileBrowserSearchField] over the keyboard
/// where the policy puts the search at the bottom, and a [FileGalleryLevel]
/// for the gallery root with its album switcher in the header. A host with a
/// header or a back of its own (a sheet) places the pieces itself.
///
/// In a route the system's back closes the search, then leaves a level, and
/// only then the route; during a level change it does nothing. The browser
/// keeps clear of the ambient [MediaQuery]'s padding and of the keyboard, and
/// fills what it covers with the skin's background.
///
/// It needs an `Overlay` and Material's localizations above it for the search
/// field, and an [AssetCacheProvider] for thumbnails: one that reads library
/// keys (`LibraryFetcher`) when there is a [gallery].
class FileBrowser extends StatefulWidget {
  /// Creates the browser of [controller].
  const FileBrowser({
    required this.controller,
    required this.skin,
    this.onBack,
    this.gallery,
    this.scrollController,
    this.physics,
    this.actions = const [],
    this.thumbnailOf,
    this.notice,
    this.onOfferSelect,
    this.onOpenSettings,
    super.key,
  });

  /// The browser; the host owns it.
  final FileBrowserController controller;

  /// Colours, words, glyphs and press feedback.
  final FileBrowserSkin skin;

  /// What the header's back does at the root; null for no button there. A
  /// burst of taps does it once.
  final VoidCallback? onBack;

  /// The media library behind the gallery root; its level is empty without
  /// one.
  final FileBrowserGallery? gallery;

  /// Scrolls the shown list; see [FileBrowserList.scrollController]. The
  /// gallery level scrolls on its own.
  final ScrollController? scrollController;

  /// The physics of the lists and of the grid, or null for the platform's.
  final ScrollPhysics? physics;

  /// The host's rows, after the roots.
  final List<FileBrowserAction> actions;

  /// The picture of a file, or null for none.
  final MediaKey? Function(IntakeFile file)? thumbnailOf;

  /// Builds a state in place of files; null, or an answer of null, for the
  /// stock one.
  final Widget? Function(BuildContext context, FileBrowserNotice notice)?
  notice;

  /// Shows the menu of a file held down; without it such a file is selected
  /// at once.
  final FileOfferSelect? onOfferSelect;

  /// Opens the system's settings, for a root whose access was refused.
  final VoidCallback? onOpenSettings;

  @override
  State<FileBrowser> createState() => _FileBrowserState();
}

class _FileBrowserState extends State<FileBrowser> {
  // The grid follows it and the header's title shows it.
  final LibraryAlbumChoice _albums = LibraryAlbumChoice();

  @override
  void dispose() {
    _albums.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final FileBrowser(:controller, :skin) = widget;
    return ListenableBuilder(
      listenable: Listenable.merge([controller.canGoBack, controller.change]),
      builder: (context, child) => PopScope<Object?>(
        // During a change the level it leads to is shown already, but back is
        // held, or a burst of it would leave the route as well.
        canPop: !controller.canGoBack.value && controller.change.value == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) controller.back();
        },
        child: child!,
      ),
      child: ColoredBox(
        color: skin.tokens.background,
        child: SafeArea(
          // What scrolls runs on under the home indicator.
          bottom: false,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: MediaQuery.removeViewInsets(
              context: context,
              removeBottom: true,
              child: Column(
                children: [
                  FileBrowserHeader(
                    controller: controller,
                    skin: skin,
                    onBack: widget.onBack,
                    title: _title,
                  ),
                  Expanded(
                    child: switch (controller.policy.searchPlacement) {
                      FileSearchPlacement.header => _list(context, 0),
                      FileSearchPlacement.bottom => _overField(context),
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _overField(BuildContext context) {
    final FileBrowser(:controller, :skin) = widget;
    return Stack(
      fit: StackFit.expand,
      children: [
        ValueListenableBuilder(
          valueListenable: controller.search,
          builder: (context, search, _) => _list(
            context,
            search.isOpen ? controller.policy.searchField.outerHeight : 0,
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: SafeArea(
            top: false,
            child: FileBrowserSearchField(controller: controller, skin: skin),
          ),
        ),
      ],
    );
  }

  // [covered] is what a search field takes of its bottom.
  Widget _list(BuildContext context, double covered) => FileBrowserList(
    controller: widget.controller,
    skin: widget.skin,
    scrollController: widget.scrollController,
    physics: widget.physics,
    padding: EdgeInsets.only(
      bottom: MediaQuery.paddingOf(context).bottom + covered,
    ),
    actions: widget.actions,
    gallery: widget.gallery == null ? null : _gallery,
    thumbnailOf: widget.thumbnailOf,
    notice: widget.notice,
    onOfferSelect: widget.onOfferSelect,
    onOpenSettings: widget.onOpenSettings,
  );

  Widget _gallery(BuildContext context, FileBrowserLevel$Gallery level) =>
      switch (widget.gallery) {
        null => const SizedBox.expand(),
        FileBrowserGallery(
          :final library,
          :final labels,
          :final stateLabels,
          :final tokens,
        ) =>
          FileGalleryLevel(
            controller: widget.controller,
            library: library,
            albums: _albums,
            labels: labels,
            stateLabels: stateLabels,
            tokens: tokens,
            physics: widget.physics,
          ),
      };

  Widget? _title(BuildContext context, FileBrowserLevel level) => switch ((
    level,
    widget.gallery,
  )) {
    (
      FileBrowserLevel$Gallery(),
      FileBrowserGallery(:final stateLabels, :final tokens, :final albumMenu),
    ) =>
      FileGalleryTitle(
        albums: _albums,
        labels: stateLabels,
        policy: widget.controller.policy.grid,
        tokens: tokens,
        albumMenu: albumMenu,
        child: FileBrowserTitle(
          controller: widget.controller,
          skin: widget.skin,
          level: level,
        ),
      ),
    _ => null,
  };
}
