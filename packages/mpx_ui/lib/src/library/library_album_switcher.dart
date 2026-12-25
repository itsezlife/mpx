import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/library/library_album_menu.dart';
import 'package:mpx_ui/src/library/library_grid_policy.dart';
import 'package:mpx_ui/src/library/library_grid_tokens.dart';
import 'package:mpx_ui/src/menu/menu_press.dart';
import 'package:mpx_ui/src/menu/presented_menu.dart';
import 'package:mpx_ui/src/press/mpx_press.dart';
import 'package:mpx_ui/src/text/mpx_text_root.dart';

/// The library album switcher: an anchor that shows the current album's
/// name and opens the list of albums under it.
///
/// [LibraryGridPolicy.$Android] opens a drop-down of rows with the cover,
/// the name and the count; [LibraryGridPolicy.$IOS] a compact menu from the
/// title, names with their counts and a small cover at the end. Choosing an
/// album calls [onSelected]; the grid then rebinds and scrolls to the top
/// (to the end for an album that `startsAtEnd`).
///
/// With [presentMenu] the host presents the list in its own look, opened by
/// a tap or by a press dragged down out of the switcher; the switcher keeps
/// one list up at a time.
class LibraryAlbumSwitcher extends StatefulWidget {
  /// Creates the switcher.
  const LibraryAlbumSwitcher({
    required this.albums,
    required this.selected,
    required this.onSelected,
    required this.labels,
    this.policy = LibraryGridPolicy.$Android,
    this.tokens = const LibraryGridTokens(),
    this.presentMenu,
    this.press,
    super.key,
  });

  /// The albums, in the library's order.
  final List<LibraryAlbum> albums;

  /// The album shown.
  final LibraryAlbum selected;

  /// Called with the album chosen.
  final ValueChanged<LibraryAlbum> onSelected;

  /// Words.
  final LibraryPickerLabels labels;

  /// Android's drop-down or iOS's menu.
  final LibraryGridPolicy policy;

  /// Colours and text styles.
  final LibraryGridTokens tokens;

  /// Presents the album list in the host's own look; the package's own
  /// drop-down (Android) or menu (iOS) when null.
  final LibraryAlbumMenuPresenter? presentMenu;

  /// The press feedback of the anchor and of the package's own list; null
  /// for the stock highlight.
  final MpxPressBuilder? press;

  @override
  State<LibraryAlbumSwitcher> createState() => _LibraryAlbumSwitcherState();
}

class _LibraryAlbumSwitcherState extends State<LibraryAlbumSwitcher> {
  // The list the host presents, while it is up: one at a time.
  PresentedMenu? _presented;
  // The package's own list, while its route is up.
  bool _opening = false;

  List<LibraryAlbum> get albums => widget.albums;
  LibraryAlbum get selected => widget.selected;
  LibraryPickerLabels get labels => widget.labels;
  LibraryGridTokens get tokens => widget.tokens;

  bool get _ios => identical(widget.policy, LibraryGridPolicy.$IOS);

  @override
  void dispose() {
    // Closed once this frame's unmounting is over: the host's menu may sit
    // in a tree going away with this one, where its close cannot look up
    // its ancestors any more.
    if (_presented case final shown?) scheduleMicrotask(shown.close);
    _presented = null;
    super.dispose();
  }

  // Puts up the host's list, unless one is up already: a burst of taps, or
  // a tap and a press slid out of the switcher, opens one list.
  PresentedMenu? _present(Rect anchor, {required bool held}) {
    final present = widget.presentMenu;
    if (present == null || _presented != null) return null;
    final shown = present(
      context,
      LibraryAlbumMenu(
        anchor: anchor,
        held: held,
        albums: albums,
        selected: selected,
        labels: labels,
        onSelected: (album) {
          if (album.id != widget.selected.id) widget.onSelected(album);
        },
      ),
    );
    setState(() => _presented = shown);
    unawaited(
      shown.closed.then((_) {
        if (!identical(_presented, shown)) return;
        _presented = null;
        if (mounted) setState(() {});
      }),
    );
    return shown;
  }

  void _tap() {
    if (widget.presentMenu == null) {
      unawaited(_open(context));
      return;
    }
    if (_presented case final shown?) {
      shown.close();
      return;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    _present(box.localToGlobal(Offset.zero) & box.size, held: false);
  }

  @override
  Widget build(BuildContext context) {
    final switcher = _switcher();
    if (widget.presentMenu == null) return switcher;
    return MenuPress(
      open: (anchor) => _present(anchor, held: true),
      child: switcher,
    );
  }

  Widget _switcher() => Semantics(
    button: true,
    label: labels.titleOf(selected),
    onTap: _tap,
    child: ExcludeSemantics(
      key: const ValueKey('mpx-album-switcher'),
      child: (widget.press ?? MpxPress.highlight)(
        context,
        MpxPress(
          onTap: _tap,
          color: tokens.pressed,
          radius: BorderRadius.circular(8),
          child: Opacity(
            // `$IOS`: the title is dimmed while its list is up.
            opacity: _ios && _presented != null ? 0.5 : 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      labels.titleOf(selected),
                      style: tokens.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  // `$Android`: the drop-down triangle, a 10 x 5 filled arrow in a
                  // 24 box, right after the title. `$IOS`: a 14 x 8 chevron in
                  // a 24 box 1 after it, at 40% of the title's colour.
                  if (_ios)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 1),
                      child: Opacity(
                        opacity: 0.4,
                        child: CustomPaint(
                          key: const ValueKey('mpx-album-arrow'),
                          size: const Size.square(24),
                          painter: _Chevron(
                            tokens.title.color ?? const Color(0xFFFFFFFF),
                          ),
                        ),
                      ),
                    )
                  else
                    CustomPaint(
                      key: const ValueKey('mpx-album-arrow'),
                      size: const Size.square(24),
                      painter: _DropTriangle(
                        tokens.title.color ?? const Color(0xFFFFFFFF),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> _open(BuildContext context) async {
    if (_opening) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final anchor = box.localToGlobal(Offset.zero) & box.size;
    final text = MpxTextRoot.styleOf(context);
    // The route stands beside this widget's own, not under it: the covers'
    // cache may be provided between the two.
    final cache = AssetCacheProvider.maybeOf(context);
    _opening = true;
    final chosen = await Navigator.of(context).push<LibraryAlbum>(
      PageRouteBuilder<LibraryAlbum>(
        opaque: false,
        barrierDismissible: true,
        barrierColor: const Color(0x33000000),
        transitionDuration: const Duration(milliseconds: 150),
        reverseTransitionDuration: const Duration(milliseconds: 100),
        pageBuilder: (context, _, _) {
          final menu = _AlbumMenu(
            anchor: anchor,
            albums: albums,
            selected: selected,
            labels: labels,
            tokens: tokens,
            ios: _ios,
            press: widget.press ?? MpxPress.highlight,
          );
          return MpxTextRoot.over(
            text,
            cache == null
                ? menu
                : AssetCacheProvider(scope: cache, child: menu),
          );
        },
        transitionsBuilder: (context, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
    _opening = false;
    if (!mounted) return;
    if (chosen != null && chosen.id != widget.selected.id) {
      widget.onSelected(chosen);
    }
  }
}

class _AlbumMenu extends StatelessWidget {
  const _AlbumMenu({
    required this.anchor,
    required this.albums,
    required this.selected,
    required this.labels,
    required this.tokens,
    required this.ios,
    required this.press,
  });

  final Rect anchor;
  final List<LibraryAlbum> albums;
  final LibraryAlbum selected;
  final LibraryPickerLabels labels;
  final LibraryGridTokens tokens;
  final bool ios;
  final MpxPressBuilder press;

  // Once: a second tap of a burst would pop what lies under the list.
  static void _choose(BuildContext context, LibraryAlbum album) {
    if (ModalRoute.of(context)?.isCurrent ?? false) {
      Navigator.of(context).pop(album);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.maybeSizeOf(context) ?? const Size(400, 800);
    final cover = ios ? 28.0 : 40.0;
    final row = ios ? 44.0 : 56.0;
    final width = ios ? 250.0 : 280.0;
    final left = anchor.left.clamp(8.0, screen.width - width - 8);
    final maxHeight = screen.height - anchor.bottom - 16;
    Widget coverOf(LibraryAlbum album) => LibraryAlbumCover(
      album: album,
      extent: cover,
      placeholder: tokens.cellPlaceholder,
      radius: ios ? 4 : 6,
    );

    return Stack(
      children: [
        Positioned(
          left: left,
          top: anchor.bottom + 4,
          width: width,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight.clamp(row, 600)),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: tokens.menuFill,
                borderRadius: BorderRadius.circular(ios ? 12 : 8),
              ),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                children: [
                  for (final album in albums)
                    Semantics(
                      button: true,
                      selected: album.id == selected.id,
                      label: '${labels.titleOf(album)}, ${album.count}',
                      onTap: () => _choose(context, album),
                      child: ExcludeSemantics(
                        key: ValueKey('mpx-album-${album.id.value}'),
                        child: press(
                          context,
                          MpxPress(
                            color: tokens.pressed,
                            onTap: () => _choose(context, album),
                            child: SizedBox(
                              height: row,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: Row(
                                  children: [
                                    if (!ios) ...[
                                      coverOf(album),
                                      const SizedBox(width: 12),
                                    ],
                                    Expanded(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            labels.titleOf(album),
                                            style: tokens.text,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          Text(
                                            '${album.count}',
                                            style: tokens.secondaryText,
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (ios) coverOf(album),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DropTriangle extends CustomPainter {
  const _DropTriangle(this.color);

  final Color color;

  // A 10 x 5 triangle pointing down, centred in its box.
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    canvas.drawPath(
      Path()
        ..moveTo(c.dx - 5, c.dy - 2.5)
        ..lineTo(c.dx + 5, c.dy - 2.5)
        ..lineTo(c.dx, c.dy + 2.5)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_DropTriangle old) => old.color != color;
}

class _Chevron extends CustomPainter {
  const _Chevron(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    // Stroked 1.8 wide, so 14 x 8 as drawn.
    Path()
      ..moveTo(size.width / 2 - 6.1, size.height / 2 - 3.1)
      ..lineTo(size.width / 2, size.height / 2 + 3.1)
      ..lineTo(size.width / 2 + 6.1, size.height / 2 - 3.1),
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );

  @override
  bool shouldRepaint(_Chevron old) => old.color != color;
}
