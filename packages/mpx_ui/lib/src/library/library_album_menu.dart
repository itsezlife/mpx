import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/library/library_grid_tokens.dart';
import 'package:mpx_ui/src/menu/presented_menu.dart';

/// Presents the library's album list in the host's own look
/// ([LibraryAlbumSwitcher.presentMenu], [LibraryPicker.albumMenu]) and
/// answers the menu it put up.
typedef LibraryAlbumMenuPresenter =
    PresentedMenu Function(BuildContext context, LibraryAlbumMenu menu);

/// The album list a host presents: [albums] in the library's order,
/// [selected] the one shown, [onSelected] to switch (the grid then rebinds
/// and scrolls to its start). Choosing the album already shown is no
/// switch, and calls nothing.
@immutable
final class LibraryAlbumMenu {
  /// The list; the switcher makes them.
  const LibraryAlbumMenu({
    required this.anchor,
    required this.held,
    required this.albums,
    required this.selected,
    required this.onSelected,
    required this.labels,
  });

  /// The switcher, in global coordinates.
  final Rect anchor;

  /// Whether a press still down opened it (dragged down out of the
  /// switcher): the press then drives the menu through
  /// [PresentedMenu.track] and [PresentedMenu.release].
  final bool held;

  /// The albums.
  final List<LibraryAlbum> albums;

  /// The album shown.
  final LibraryAlbum selected;

  /// Switches to an album.
  final ValueChanged<LibraryAlbum> onSelected;

  /// The albums' names ([LibraryPickerLabels.titleOf]).
  final LibraryPickerLabels labels;
}

/// An album's cover: the thumbnail of its [LibraryAlbum.cover], cut to
/// [radius], or [placeholder] for an album without one. It tells the cache
/// in scope the thumbnail's descriptor, as the grid does for its cells: a
/// library key resolves only through it.
class LibraryAlbumCover extends StatelessWidget {
  /// The cover of [album], [extent] square.
  const LibraryAlbumCover({
    required this.album,
    required this.extent,
    required this.placeholder,
    this.radius = 4,
    super.key,
  });

  /// The album.
  final LibraryAlbum album;

  /// The cover's side.
  final double extent;

  /// The fill of an album without a cover, and under a cover loading.
  final Color placeholder;

  /// The corners.
  final double radius;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    final pixels = (extent * dpr).ceil();
    final asset = album.cover;
    if (asset != null) {
      AssetCacheProvider.maybeOf(
        context,
      )?.know(LibraryKeys.thumbnailDescriptorOf(asset, pixels));
    }
    return SizedBox.square(
      dimension: extent,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: asset == null
            ? ColoredBox(color: placeholder)
            : AssetView(
                content: LibraryKeys.thumbnailKeyOf(asset, pixels),
                preset: AssetPresets.square(
                  extent: extent,
                  devicePixelRatio: dpr,
                  profile: const AssetProfile(fit: AssetFit.cover),
                ),
              ),
      ),
    );
  }
}
