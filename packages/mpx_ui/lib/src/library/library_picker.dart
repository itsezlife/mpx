import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_ui/src/library/library_album_menu.dart';
import 'package:mpx_ui/src/library/library_album_switcher.dart';
import 'package:mpx_ui/src/library/library_grid.dart';
import 'package:mpx_ui/src/library/library_grid_policy.dart';
import 'package:mpx_ui/src/library/library_grid_tokens.dart';
import 'package:mpx_ui/src/library/library_pages.dart';
import 'package:mpx_ui/src/library/picker_captures.dart';
import 'package:mpx_ui/src/library/picker_selection.dart';
import 'package:mpx_ui/src/library/picker_strip_controller.dart';
import 'package:mpx_ui/src/library/picker_viewer.dart';
import 'package:mpx_ui/src/text/mpx_text_root.dart';
import 'package:mpx_ui/src/viewer/viewer_flight_layer.dart';
import 'package:mpx_ui/src/viewer/viewer_origin.dart';
import 'package:mpx_ui/src/viewer/viewer_policy.dart';

/// The library picker: the album switcher, the library grid and the
/// picker-mode viewer over a [MediaLibrary], in every library access
/// state.
///
/// | Access | Shows |
/// | --- | --- |
/// | not determined | a spinner; access is asked on the first show |
/// | denied | `$Android`: an empty view with camera and access buttons; `$IOS`: a placeholder with Open Settings and a camera tile |
/// | restricted | the host's text |
/// | limited (iOS) | the grid under a Manage banner (Select more, Change settings) |
/// | partial (Android 14) | the chosen items under a banner that asks again |
/// | full | the grid |
///
/// Without [mediaAllowed] the grid is hidden behind the host's
/// [notAllowedText]. With [cameraDenied] `$IOS` shows a banner instead of
/// the camera slot; `$Android` keeps the slot and tells its builder.
/// Access and albums are read again when the app resumes. Strings,
/// colours and the switcher's place ([headerBuilder]) come from the host.
class LibraryPicker extends StatefulWidget {
  /// Creates the picker.
  const LibraryPicker({
    required this.library,
    required this.selection,
    required this.labels,
    required this.stateLabels,
    this.policy = LibraryGridPolicy.$Android,
    this.tokens = const LibraryGridTokens(),
    this.mediaAllowed = true,
    this.notAllowedText,
    this.cameraDenied = false,
    this.cameraSlotBuilder,
    this.onCameraTap,
    this.onCameraLongPress,
    this.onCamera,
    this.onRefused,
    this.onReorder,
    this.viewerAssetOf,
    this.viewerVideo,
    this.viewerSelectedStrip = PickerStripPolicy.$Android,
    this.viewerSelectedStripBuilder,
    this.viewerTitle,
    this.viewerBottomSlotHoldsKeyboard = false,
    this.viewerSubtitleOf,
    this.onRemoved,
    this.onOpen,
    this.viewerBottomBuilder,
    this.players,
    this.headerBuilder,
    this.albumChoice,
    this.albumMenu,
    this.decorationBuilder,
    this.highQuality = false,
    this.physics,
    this.controller,
    this.lookup,
    this.gridBuilder,
    this.tapSelects = false,
    this.swipeSelects = true,
    this.chromeOverGrid = EdgeInsets.zero,
    this.active = true,
    this.captures,
    this.opensFirstCapture = true,
    this.onViewerClosed,
    super.key,
  });

  /// The host's captures (from its camera), oldest first: shown ahead of the
  /// album in the grid, newest first, and paged first in the viewer. The
  /// host owns the list and selects a capture by its key like any item;
  /// null for none.
  final ValueListenable<List<PickerCapture>>? captures;

  /// Called when the picker's viewer has closed, whatever closed it.
  final VoidCallback? onViewerClosed;

  /// Whether a capture opens the viewer on it: the first (the list growing
  /// from empty), and those the policy adds (`captureViewerEvery`). Others
  /// only join the grid and the selection.
  final bool opensFirstCapture;

  /// The library read.
  final MediaLibrary library;

  /// The selection the checks change.
  final PickerSelection selection;

  /// The grid's words.
  final LibraryGridLabels labels;

  /// The states', banners' and switcher's words.
  final LibraryPickerLabels stateLabels;

  /// The platform values.
  final LibraryGridPolicy policy;

  /// Colours and text styles.
  final LibraryGridTokens tokens;

  /// Whether the host lets media be picked here at all.
  final bool mediaAllowed;

  /// What shows instead of the grid without [mediaAllowed].
  final String? notAllowedText;

  /// Whether camera access is denied.
  final bool cameraDenied;

  /// Fills the camera slot.
  final CameraSlotBuilder? cameraSlotBuilder;

  /// Called by a tap on the camera slot.
  final VoidCallback? onCameraTap;

  /// Called by a long press on the camera slot.
  final VoidCallback? onCameraLongPress;

  /// Called by the denied states' camera button or tile.
  final VoidCallback? onCamera;

  /// Called when the selection refused a key.
  final void Function(MediaKey key, PickerRefusal reason)? onRefused;

  /// A selected item the picker-mode viewer's strip lifted was dragged to
  /// the place [to] (0-based) of the selection: `OrderedPickerSelection.move`
  /// for the default selection; no reorder when null.
  final void Function(MediaKey key, int to)? onReorder;

  /// The item behind a selected key the viewer's album has not read (one
  /// picked in another album), so the viewer's strip shows its marks; see
  /// `PickerViewerChrome.assetOf`.
  final LibraryAsset? Function(MediaKey key)? viewerAssetOf;

  /// Adjusts the picker-mode viewer's video rules; see `PickerViewer.show`'s
  /// `video`.
  final ViewerVideoRules Function(ViewerVideoRules picker)? viewerVideo;

  /// The picker-mode viewer's selected strip; none when null. See
  /// `PickerViewerChrome.selectedStrip`.
  final PickerStripPolicy? viewerSelectedStrip;

  /// Draws the viewer's selected strip over its behaviour, in place of the
  /// viewer's own. See `PickerViewerChrome.selectedStripBuilder`.
  final Widget Function(BuildContext context, PickerStripController strip)?
  viewerSelectedStripBuilder;

  /// Whether the picker-mode viewer's bottom slot holds the keyboard's and
  /// the safe area's place itself (a host dock): see
  /// `PickerViewerChrome.bottomSlotHoldsKeyboard`.
  final bool viewerBottomSlotHoldsKeyboard;

  /// The picker-mode viewer's title: where the media goes (a chat's name);
  /// none when null.
  final String? viewerTitle;

  /// The picker-mode viewer's info line for an item; by default a video's
  /// size, duration and approximate bytes (`PickerViewer.videoInfo`), and
  /// nothing for a photo.
  final String? Function(LibraryAsset asset)? viewerSubtitleOf;

  /// Told the selected library items a library change took away (deleted
  /// on the device, or no longer allowed). When null the picker deselects
  /// them itself (`PickerSelection.toggleRange` to false), so the rest
  /// renumber; a host that keeps its own record of picks takes them here.
  final void Function(List<MediaKey> keys)? onRemoved;

  /// Called by a tap on a picture instead of the picker-mode viewer.
  final void Function(LibraryAsset asset, int index)? onOpen;

  /// Fills the picker-mode viewer's bottom slot.
  final Widget Function(BuildContext context, PickerViewerItem item)?
  viewerBottomBuilder;

  /// The players the viewer's videos play on.
  final PlayerPool? players;

  /// Places the album switcher (a header, a title); the switcher alone at
  /// the top when null.
  final Widget Function(BuildContext context, Widget switcher)? headerBuilder;

  /// The album choice handed to a header outside the picker: with it the
  /// picker draws no switcher and no header of its own, and
  /// [headerBuilder] is not asked. The host owns it.
  final LibraryAlbumChoice? albumChoice;

  /// Presents the album switcher's list in the host's own look; the
  /// package's own list when null ([LibraryAlbumSwitcher.presentMenu]).
  final LibraryAlbumMenuPresenter? albumMenu;

  /// Builds a host mark over a cell's picture.
  final Widget? Function(BuildContext context, LibraryAsset asset)?
  decorationBuilder;

  /// Whether checked photos go in high quality: their badges say HD.
  final bool highQuality;

  /// The grid's scroll physics.
  final ScrollPhysics? physics;

  /// The grid's scroll controller, or null for the grid's own (or the
  /// ambient primary one).
  final ScrollController? controller;

  /// Answers what the grid holds at a scroll offset ([LibraryGrid.lookup]).
  final LibraryGridLookup? lookup;

  /// Wraps the grid in the host's widgets over its area only (a scroll
  /// thumb, say), below the header and banners; null shows the grid as is.
  final Widget Function(BuildContext context, Widget grid)? gridBuilder;

  /// Whether a tap on a picture toggles it, as one on its check does; no
  /// viewer opens then, and [onOpen] is not called.
  final bool tapSelects;

  /// Whether a swipe across the cells selects them.
  final bool swipeSelects;

  /// The host's chrome drawn over the grid's edges (a bar pinned over its
  /// top), besides the bars over its bottom that come as its bottom
  /// padding. The viewer's flight shows above the chrome only where the
  /// chrome leaves the grid uncovered; under the chrome the grid's flight
  /// layer draws it, and the chrome covers it as it covers the cells.
  final EdgeInsets chromeOverGrid;

  /// Whether the host's page holding the picker is active and uncovered.
  final bool active;

  @override
  State<LibraryPicker> createState() => LibraryPickerState();
}

/// The albums a [LibraryPicker] offers and the one it shows, for an album
/// switcher that stands outside the picker (in the title of a host's own
/// header).
///
/// The host makes one, hands it to the picker ([LibraryPicker.albumChoice])
/// and disposes it. It speaks for the picker it is attached to: with none,
/// or while the library cannot be read, there are no albums. Its listeners
/// are told when an answer may have changed.
final class LibraryAlbumChoice extends ChangeNotifier {
  LibraryPickerState? _picker;
  bool _disposed = false;

  /// The albums, in the library's order; null while there are none to
  /// choose from.
  List<LibraryAlbum>? get albums => _picker?._offered;

  /// The album shown; null exactly when [albums] is, or is empty.
  LibraryAlbum? get selected => albums == null ? null : _picker?._album;

  /// Shows [album], one of [albums]; nothing with no picker attached.
  void choose(LibraryAlbum album) => _picker?._choose(album);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _attach(LibraryPickerState picker) {
    _picker = picker;
    _tellLater();
  }

  void _detach(LibraryPickerState picker) {
    if (!identical(_picker, picker)) return;
    _picker = null;
    _tellLater();
  }

  void _tell() => notifyListeners();

  // For a change made while the tree is built or torn down, when a listener
  // may not rebuild.
  void _tellLater() => scheduleMicrotask(() {
    if (!_disposed) notifyListeners();
  });
}

/// The state of a [LibraryPicker]; public for tests.
class LibraryPickerState extends State<LibraryPicker> {
  List<LibraryAlbum>? _albums;
  LibraryAlbum? _album;
  LibraryPages? _pages;
  LibraryGallerySource? _gallery;
  AppLifecycleListener? _lifecycle;
  bool _asked = false;
  bool _viewerOpen = false;
  final GlobalKey<ViewerOriginScopeState> _origins = GlobalKey();

  // The grid's flight layer, over the grid and under the host's chrome,
  // and the box it covers.
  final ViewerFlightLink _flight = ViewerFlightLink();
  final GlobalKey _gridBox = GlobalKey();

  // The part of the grid the host's chrome leaves uncovered, in global
  // coordinates as drawn; null while the grid is not laid out. The bars
  // over the grid's bottom stand on the screen's bottom: a grid that runs
  // on under the screen (a sheet not raised all the way) is cut there
  // first, then by the bars.
  Rect? _visibleBand() {
    final box = _gridBox.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final screenBottom = box
        .globalToLocal(Offset(0, MediaQuery.sizeOf(context).height))
        .dy;
    final shown = Rect.fromLTWH(
      0,
      0,
      box.size.width,
      math.min(box.size.height, screenBottom),
    );
    final covered =
        widget.chromeOverGrid +
        EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom);
    final band = covered.deflateRect(shown);
    return MatrixUtils.transformRect(
      box.getTransformTo(null),
      band.height < 0
          ? Rect.fromLTWH(band.left, band.top, band.width, 0)
          : band,
    );
  }

  /// The pages of the album the grid shows, or null before one is chosen:
  /// a host's own view of the same album (a camera page's strip listing it
  /// after the shots) reads the pages the grid has read. Replaced when the
  /// album changes.
  LibraryPages? get pages => _pages;
  int _captureCount = 0;

  // A capture that the policy names (the first; on iOS every 10th too)
  // opens the viewer on the newest capture (index 0), once the grid has it.
  void _onCaptures() {
    final count = widget.captures?.value.length ?? 0;
    final grew = count > _captureCount;
    _captureCount = count;
    if (!grew ||
        !widget.policy.opensViewerOnCapture(count) ||
        !widget.opensFirstCapture ||
        _viewerOpen) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final asset = _gallery?.assetAt(0);
      if (!mounted || asset == null || _viewerOpen) return;
      // A capture opens the viewer over the camera.
      unawaited(_open(asset, 0, overCamera: true));
    });
  }

  /// Opens the viewer on the newest capture, paging the captures and then
  /// the album (a camera's shots counter); nothing without captures or
  /// while a viewer is open. Like the viewer a capture opens, it stands over
  /// the camera: no dismiss drag, and a close slides the picture off
  /// downwards (no grid cell to return to).
  Future<void> openCaptures() async {
    final asset = _gallery?.assetAt(0);
    if (asset == null || (widget.captures?.value.isEmpty ?? true)) return;
    await _open(asset, 0, overCamera: true);
  }

  /// The album shown, or null before the albums load.
  LibraryAlbum? get album => _album;

  @override
  void initState() {
    super.initState();
    widget.albumChoice?._attach(this);
    widget.library.access.addListener(_onAccess);
    widget.captures?.addListener(_onCaptures);
    _captureCount = widget.captures?.value.length ?? 0;
    _lifecycle = AppLifecycleListener(onResume: reload);
    _changes = widget.library.changes.listen(_onChange);
    _onAccess();
  }

  StreamSubscription<LibraryChange>? _changes;
  bool _changePending = false;
  bool _changeHeld = false;

  // A change (one per album it touched, arriving together) reads the
  // albums again, so covers and counts follow, and checks the selection's
  // library items are still there: a platform's change may not say what
  // went.
  void _onChange(LibraryChange _) {
    // A policy that holds changes while the viewer is open (the viewer
    // pages the same pages) takes them when it closes.
    if (_viewerOpen && widget.policy.defersChangesWhileViewerOpen) {
      _changeHeld = true;
      return;
    }
    if (_changePending) return;
    _changePending = true;
    scheduleMicrotask(() async {
      _changePending = false;
      if (!mounted) return;
      await reload();
      await _dropMissing();
    });
  }

  Future<void> _dropMissing() async {
    final selected = <LibraryAssetId, MediaKey>{
      for (final key in widget.selection.keys)
        if (LibraryKeys.read(key) case final target? when !target.isThumbnail)
          target.asset: key,
    };
    if (selected.isEmpty) return;
    final gone = await widget.library.missing(selected.keys);
    if (!mounted || gone.isEmpty) return;
    final keys = [for (final id in gone) selected[id]!];
    if (widget.onRemoved case final told?) return told(keys);
    for (final (key, reason) in widget.selection.toggleRange(keys, to: false)) {
      widget.onRefused?.call(key, reason);
    }
  }

  @override
  void didUpdateWidget(LibraryPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.albumChoice, widget.albumChoice)) {
      oldWidget.albumChoice?._detach(this);
      widget.albumChoice?._attach(this);
    }
    if (!identical(oldWidget.captures, widget.captures)) {
      oldWidget.captures?.removeListener(_onCaptures);
      widget.captures?.addListener(_onCaptures);
      _captureCount = widget.captures?.value.length ?? 0;
      _bind(_album);
    }
    if (!identical(oldWidget.library, widget.library)) {
      oldWidget.library.access.removeListener(_onAccess);
      widget.library.access.addListener(_onAccess);
      unawaited(_changes?.cancel());
      _changes = widget.library.changes.listen(_onChange);
      _bind(null);
      _albums = null;
      widget.albumChoice?._tellLater();
      _onAccess();
    }
  }

  @override
  void dispose() {
    _flight.dispose();
    widget.albumChoice?._detach(this);
    widget.library.access.removeListener(_onAccess);
    widget.captures?.removeListener(_onCaptures);
    unawaited(_changes?.cancel());
    _lifecycle?.dispose();
    _gallery?.dispose();
    _pages?.dispose();
    super.dispose();
  }

  void _onAccess() {
    final access = widget.library.access.value;
    if (access == LibraryAccess.notDetermined && !_asked) {
      _asked = true;
      unawaited(widget.library.requestAccess());
    }
    if (access.canRead) {
      unawaited(reload());
    } else if (mounted) {
      setState(() {});
      widget.albumChoice?._tellLater();
    }
  }

  /// Reads the albums again and rebinds the grid's pages (the app resumed,
  /// access changed, or the library changed).
  Future<void> reload() async {
    final albums = await widget.library.albums();
    if (!mounted) return;
    final keep = _album == null
        ? null
        : albums.where((a) => a.id == _album!.id).firstOrNull;
    setState(() {
      _albums = albums;
      if (keep != null && _pages != null) {
        // The album shown is still there: its pages read again in place,
        // so a resume that changed nothing changes nothing on screen.
        _album = keep;
        _pages!.reload();
      } else {
        _bind(albums.firstOrNull);
      }
    });
    widget.albumChoice?._tell();
  }

  void _bind(LibraryAlbum? album) {
    _gallery?.dispose();
    _pages?.dispose();
    _album = album;
    _pages = album == null
        ? null
        : LibraryPages(library: widget.library, album: album);
    _gallery = _pages == null
        ? null
        : LibraryGallerySource(_pages!, captures: widget.captures);
  }

  void _choose(LibraryAlbum album) {
    setState(() => _bind(album));
    widget.albumChoice?._tell();
  }

  // The albums a switcher may offer now: none while the grid is not shown.
  List<LibraryAlbum>? get _offered =>
      widget.mediaAllowed && widget.library.access.value.canRead
      ? _albums
      : null;

  Future<void> _open(
    LibraryAsset asset,
    int index, {
    bool overCamera = false,
  }) async {
    if (widget.onOpen case final open?) return open(asset, index);
    // One viewer at a time: taps while it opens, shows or closes do nothing.
    if (_viewerOpen) return;
    final gallery = _gallery;
    if (gallery == null) return;
    setState(() => _viewerOpen = true);
    await PickerViewer.show(
      context,
      source: gallery,
      initialIndex: index,
      selection: widget.selection,
      labels: widget.labels,
      gridPolicy: widget.policy,
      tokens: widget.tokens,
      players: widget.players,
      bottomBuilder: widget.viewerBottomBuilder,
      onRefused: widget.onRefused,
      onReorder: widget.onReorder,
      assetOf: widget.viewerAssetOf,
      video: widget.viewerVideo,
      selectedStrip: widget.viewerSelectedStrip,
      selectedStripBuilder: widget.viewerSelectedStripBuilder,
      title: widget.viewerTitle,
      bottomSlotHoldsKeyboard: widget.viewerBottomSlotHoldsKeyboard,
      subtitleOf: widget.viewerSubtitleOf,
      overCamera: overCamera,
      bridge: _origins.currentState?.bridgeFor(gallery),
      flightLink: _flight,
    );
    if (mounted) setState(() => _viewerOpen = false);
    widget.onViewerClosed?.call();
    if (_changeHeld && mounted) {
      _changeHeld = false;
      _onChange(const LibraryChange.reload());
    }
  }

  Widget _header(
    BuildContext context,
    List<LibraryAlbum> albums,
    LibraryAlbum album,
  ) {
    final switcher = LibraryAlbumSwitcher(
      albums: albums,
      selected: album,
      onSelected: _choose,
      labels: widget.stateLabels,
      policy: widget.policy,
      tokens: widget.tokens,
      presentMenu: widget.albumMenu,
    );
    return widget.headerBuilder?.call(context, switcher) ??
        Align(alignment: AlignmentDirectional.centerStart, child: switcher);
  }

  // The text root: the grid and its states draw text of their own, and a
  // host that pushed them without one would draw it in the fallback style.
  @override
  Widget build(BuildContext context) =>
      MpxTextRoot.wrap(context, _content(context));

  Widget _content(BuildContext context) {
    final tokens = widget.tokens;
    final labels = widget.stateLabels;
    final ios = identical(widget.policy, LibraryGridPolicy.$IOS);
    if (!widget.mediaAllowed) {
      return _Message(text: widget.notAllowedText ?? '', tokens: tokens);
    }
    final access = widget.library.access.value;
    switch (access) {
      case LibraryAccess.notDetermined:
        return _Loading(tokens: tokens);
      case LibraryAccess.restricted:
        return _Message(text: labels.restricted, tokens: tokens);
      case LibraryAccess.denied:
        return _Denied(
          ios: ios,
          labels: labels,
          tokens: tokens,
          onCamera: widget.onCamera,
          onAccess: ios
              ? widget.library.openSettings
              : () async {
                  await widget.library.requestAccess();
                  if (widget.library.access.value == LibraryAccess.denied) {
                    await widget.library.openSettings();
                  }
                },
        );
      case LibraryAccess.limited || LibraryAccess.partial || LibraryAccess.full:
        break;
    }
    final albums = _albums;
    final album = _album;
    final pages = _pages;
    final banners = <Widget>[
      if (access == LibraryAccess.limited)
        _Banner(
          key: const ValueKey('mpx-limited-banner'),
          text: labels.limitedText,
          action: labels.manage,
          tokens: tokens,
          onTap: () => unawaited(_manage(context)),
        ),
      if (access == LibraryAccess.partial)
        _Banner(
          key: const ValueKey('mpx-partial-banner'),
          text: labels.partialText,
          action: labels.manage,
          tokens: tokens,
          onTap: () => unawaited(widget.library.manageSelected()),
        ),
      if (ios && widget.cameraDenied)
        _Banner(
          key: const ValueKey('mpx-camera-denied-banner'),
          text: labels.cameraDeniedText,
          action: labels.openSettings,
          tokens: tokens,
          onTap: () => unawaited(widget.library.openSettings()),
        ),
    ];
    if (albums == null || album == null || pages == null) {
      return Column(
        children: [
          ...banners,
          Expanded(child: _Loading(tokens: tokens)),
        ],
      );
    }
    final header = widget.albumChoice == null
        ? _header(context, albums, album)
        : null;
    final grid = LibraryGrid(
      key: ValueKey('mpx-grid-${album.id.value}'),
      library: widget.library,
      album: album,
      pages: pages,
      captures: widget.captures,
      selection: widget.selection,
      labels: widget.labels,
      policy: widget.policy,
      tokens: tokens,
      onOpen: (asset, index) => unawaited(_open(asset, index)),
      onRefused: widget.onRefused,
      cameraSlotBuilder: widget.cameraSlotBuilder,
      cameraDenied: widget.cameraDenied,
      onCameraTap: widget.onCameraTap,
      onCameraLongPress: widget.onCameraLongPress,
      decorationBuilder: widget.decorationBuilder,
      highQuality: widget.highQuality,
      physics: widget.physics,
      controller: widget.controller,
      lookup: widget.lookup,
      tapSelects: widget.tapSelects,
      swipeSelects: widget.swipeSelects,
      viewerOpen: _viewerOpen,
      active: widget.active,
    );
    return ColoredBox(
      color: tokens.background,
      child: Column(
        children: [
          ?header,
          ...banners,
          Expanded(
            child:
                album.count == 0 &&
                    pages.total == 0 &&
                    (widget.captures?.value.isEmpty ?? true)
                ? _Message(text: labels.empty, tokens: tokens)
                : ViewerOriginScope(
                    key: _origins,
                    source: _gallery,
                    visibleBand: _visibleBand,
                    flightLink: _flight,
                    child: Stack(
                      key: _gridBox,
                      fit: StackFit.expand,
                      children: [
                        widget.gridBuilder?.call(context, grid) ?? grid,
                        // Over the grid, under whatever the host draws
                        // over the picker.
                        ViewerFlightLayer(link: _flight),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _manage(BuildContext context) async {
    final labels = widget.stateLabels;
    final text = MpxTextRoot.styleOf(context);
    final choice = await Navigator.of(context).push<int>(
      PageRouteBuilder<int>(
        opaque: false,
        barrierDismissible: true,
        barrierColor: const Color(0x55000000),
        pageBuilder: (context, _, _) => MpxTextRoot.over(
          text,
          _ManageMenu(labels: labels, tokens: widget.tokens),
        ),
      ),
    );
    switch (choice) {
      case 0:
        await widget.library.manageSelected();
      case 1:
        await widget.library.openSettings();
    }
  }
}

class _Loading extends StatefulWidget {
  const _Loading({required this.tokens});

  final LibraryGridTokens tokens;

  @override
  State<_Loading> createState() => _LoadingState();
}

class _LoadingState extends State<_Loading>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: widget.tokens.background,
    child: Center(
      child: RotationTransition(
        key: const ValueKey('mpx-picker-loading'),
        turns: _spin,
        child: CustomPaint(
          size: const Size.square(28),
          painter: _Arc(widget.tokens.accent),
        ),
      ),
    ),
  );
}

class _Arc extends CustomPainter {
  const _Arc(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawArc(
    Offset.zero & size,
    0,
    math.pi * 1.4,
    false,
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round,
  );

  @override
  bool shouldRepaint(_Arc old) => old.color != color;
}

class _Message extends StatelessWidget {
  const _Message({required this.text, required this.tokens});

  final String text;
  final LibraryGridTokens tokens;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: tokens.background,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          text,
          style: tokens.secondaryText,
          textAlign: TextAlign.center,
        ),
      ),
    ),
  );
}

class _Button extends StatelessWidget {
  const _Button({
    required this.label,
    required this.tokens,
    this.onTap,
    super.key,
  });

  final String label;
  final LibraryGridTokens tokens;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    onTap: onTap,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          color: tokens.accent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(label, style: tokens.text),
      ),
    ),
  );
}

class _Denied extends StatelessWidget {
  const _Denied({
    required this.ios,
    required this.labels,
    required this.tokens,
    required this.onAccess,
    this.onCamera,
  });

  final bool ios;
  final LibraryPickerLabels labels;
  final LibraryGridTokens tokens;
  final Future<void> Function() onAccess;
  final VoidCallback? onCamera;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          labels.deniedTitle,
          style: tokens.title,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          labels.deniedText,
          style: tokens.secondaryText,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
      ],
    );
    if (ios) {
      // A placeholder with Open Settings, beside a camera tile.
      return ColoredBox(
        color: tokens.background,
        child: Column(
          children: [
            if (onCamera != null)
              Align(
                alignment: AlignmentDirectional.topStart,
                child: GestureDetector(
                  key: const ValueKey('mpx-denied-camera-tile'),
                  onTap: onCamera,
                  child: Container(
                    width: 120,
                    height: 120,
                    margin: const EdgeInsets.all(1),
                    color: tokens.cameraSlotBackground,
                    alignment: Alignment.center,
                    child: Text(labels.camera, style: tokens.text),
                  ),
                ),
              ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      text,
                      _Button(
                        key: const ValueKey('mpx-denied-settings'),
                        label: labels.openSettings,
                        tokens: tokens,
                        onTap: () => unawaited(onAccess()),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return ColoredBox(
      color: tokens.background,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              text,
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  if (onCamera != null)
                    _Button(
                      key: const ValueKey('mpx-denied-camera'),
                      label: labels.camera,
                      tokens: tokens,
                      onTap: onCamera,
                    ),
                  _Button(
                    key: const ValueKey('mpx-denied-access'),
                    label: labels.allowAccess,
                    tokens: tokens,
                    onTap: () => unawaited(onAccess()),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.text,
    required this.action,
    required this.tokens,
    required this.onTap,
    super.key,
  });

  final String text;
  final String action;
  final LibraryGridTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$text, $action',
    onTap: onTap,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ColoredBox(
        color: tokens.bannerFill,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Expanded(child: Text(text, style: tokens.secondaryText)),
              const SizedBox(width: 12),
              Text(
                action.toUpperCase(),
                style: tokens.text.copyWith(color: tokens.accent),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ManageMenu extends StatelessWidget {
  const _ManageMenu({required this.labels, required this.tokens});

  final LibraryPickerLabels labels;
  final LibraryGridTokens tokens;

  @override
  Widget build(BuildContext context) {
    Widget item(int value, String label) => GestureDetector(
      key: ValueKey('mpx-manage-$value'),
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pop(value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Text(label, style: tokens.text),
      ),
    );
    return Align(
      alignment: Alignment.bottomCenter,
      child: SafeArea(
        child: Container(
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: tokens.menuFill,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              item(0, labels.selectMore),
              item(1, labels.changeSettings),
            ],
          ),
        ),
      ),
    );
  }
}
