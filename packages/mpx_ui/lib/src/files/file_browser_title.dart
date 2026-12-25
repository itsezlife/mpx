import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/files/file_browser_controller.dart';
import 'package:mpx_ui/src/files/file_browser_level.dart';
import 'package:mpx_ui/src/files/file_browser_skin.dart';
import 'package:mpx_ui/src/files/file_gallery_level.dart';
import 'package:mpx_ui/src/library/library_album_choice.dart';
import 'package:mpx_ui/src/text/mpx_text_root.dart';

/// The title of a file browser's level: the skin's title at the root, the
/// folder's name in a folder, and over the gallery its album switcher once
/// there are albums, its name until then.
///
/// `FileBrowserHeader` and `FileBrowser` draw this one, and a host with a
/// header of its own puts it there: without a [level] it follows the shown
/// one. The width it is given must be bounded.
class FileBrowserTitle extends StatelessWidget {
  /// Creates the title of [level], or of the shown one.
  const FileBrowserTitle({
    required this.controller,
    required this.skin,
    this.level,
    this.gallery,
    this.albums,
    super.key,
  });

  /// The browser.
  final FileBrowserController controller;

  /// The words, the type and the colour.
  final FileBrowserSkin skin;

  /// The level named; null for the one shown.
  final FileBrowserLevel? level;

  /// What the gallery level is shown with, for its album switcher; without
  /// it, or without [albums], that level has its name for a title.
  final FileBrowserGallery? gallery;

  /// The choice the gallery level's grid follows.
  final LibraryAlbumChoice? albums;

  @override
  Widget build(BuildContext context) => switch (level) {
    final level? => _titleOf(context, level),
    null => ValueListenableBuilder(
      valueListenable: controller.levels,
      builder: (context, levels, _) => _titleOf(context, levels.last),
    ),
  };

  Widget _titleOf(BuildContext context, FileBrowserLevel level) => switch ((
    level,
    gallery,
    albums,
  )) {
    (
      FileBrowserLevel$Gallery(),
      FileBrowserGallery(:final stateLabels, :final tokens, :final albumMenu),
      final albums?,
    ) =>
      FileGalleryTitle(
        albums: albums,
        labels: stateLabels,
        policy: controller.policy.grid,
        tokens: tokens,
        albumMenu: albumMenu,
        press: skin.press,
        child: _name(context, level),
      ),
    _ => _name(context, level),
  };

  Widget _name(BuildContext context, FileBrowserLevel level) =>
      MpxTextRoot.wrap(
        context,
        Semantics(
          container: true,
          header: true,
          child: Text(
            skin.labels.titleOf(level),
            style: skin.style.header.titleStyle.copyWith(
              color: skin.tokens.title,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
}
