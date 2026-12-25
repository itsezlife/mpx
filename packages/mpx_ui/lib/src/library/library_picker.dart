import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_ui/src/library/library_access_session.dart';
import 'package:mpx_ui/src/library/library_album_choice.dart';
import 'package:mpx_ui/src/library/library_album_menu.dart';
import 'package:mpx_ui/src/library/library_album_switcher.dart';
import 'package:mpx_ui/src/library/library_grid.dart';
import 'package:mpx_ui/src/library/library_grid_policy.dart';
import 'package:mpx_ui/src/library/library_grid_tokens.dart';
import 'package:mpx_ui/src/library/library_pages.dart';
import 'package:mpx_ui/src/library/library_picker_banner.dart';
import 'package:mpx_ui/src/library/library_picker_banner_view.dart';
import 'package:mpx_ui/src/library/library_picker_status.dart';
import 'package:mpx_ui/src/library/library_picker_status_view.dart';
import 'package:mpx_ui/src/library/picker_captures.dart';
import 'package:mpx_ui/src/library/picker_editor.dart';
import 'package:mpx_ui/src/library/picker_selection.dart';
import 'package:mpx_ui/src/library/picker_strip_controller.dart';
import 'package:mpx_ui/src/library/picker_viewer.dart';
import 'package:mpx_ui/src/press/mpx_press.dart';
import 'package:mpx_ui/src/press/request_guard.dart';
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
/// | denied | `$Android`: an empty view with camera and access buttons (the prompt while the system still shows it, then the settings); `$IOS`: a placeholder with Open Settings and a camera tile |
/// | restricted | the host's text |
/// | limited (iOS) | the grid under a Manage banner (Select more, Change settings) |
/// | partial (Android 14) | the chosen items under a banner that asks again |
/// | full | the grid |
///
/// Until the albums are read a spinner shows; when they could not be read,
/// the host's words and a retry.
///
/// Every state scrolls on [controller] like the grid, with its content
/// centred in what [chromeOverGrid] and the bottom padding leave free; the
/// banners stand over the first row and scroll away with it. The requests
/// behind the buttons run one at a time ([LibraryAccessSession]).
///
/// Without [mediaAllowed] the grid is hidden behind the host's
/// [notAllowedText]. With [cameraDenied] a banner stands in place of the
/// camera slot, on `$Android` in the all-media album only; a policy that
/// keeps the slot tells its builder.
/// Access and albums are read again when the app resumes. Strings,
/// colours and the switcher's place ([headerBuilder]) come from the host;
/// so can the states without a grid ([statusBuilder]), the banners
/// ([bannerBuilder]) and the press feedback ([press]).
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
    this.topInset = 0,
    this.active = true,
    this.captures,
    this.opensFirstCapture = true,
    this.onViewerClosed,
    this.statusBuilder,
    this.bannerBuilder,
    this.press,
    this.editor,
    super.key,
  });

  /// The editor the viewer's tools and the edited pictures come from. The
  /// host makes and disposes it, and its asset pipeline serves the pictures
  /// (`EditedFetcher`). Without one nothing can be edited here.
  final PickerEditor? editor;

  /// Draws a state without a grid (loading, failed, denied, restricted, not
  /// allowed, an empty album) in place of the picker's own: given the
  /// [LibraryPickerStatus], with what acting on it takes. A null builder,
  /// or a null from it, keeps the picker's own for that state.
  final LibraryPickerStatusBuilder? statusBuilder;

  /// Draws a banner (limited or partial access, the camera denied) in place
  /// of the picker's own, given the [LibraryPickerBanner] with what acting on
  /// it takes. It stands over the grid's first row and scrolls with it. A
  /// null builder, or a null from it, keeps the picker's own.
  final LibraryPickerBannerBuilder? bannerBuilder;

  /// The press feedback of the picker's controls: the album switcher, the
  /// states' buttons, the banners, the checks where the policy shows one.
  /// Null for the stock highlight.
  final MpxPressBuilder? press;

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

  /// The album choice shared with a header outside the picker, over the
  /// same [library]: with it the picker draws no switcher and no header of
  /// its own, and [headerBuilder] is not asked. The host owns it, and the
  /// album chosen in it outlives the picker. Without [mediaAllowed] the host
  /// hides its switcher itself.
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

  /// The room the grid leaves over its first row, for a host's header
  /// floating over it: the rows scroll through it, under the header. Name
  /// the header in [chromeOverGrid] too.
  final double topInset;

  /// Whether the host's page holding the picker is active and uncovered.
  final bool active;

  @override
  State<LibraryPicker> createState() => LibraryPickerState();
}

/// The state of a [LibraryPicker]; public for tests.
class LibraryPickerState extends State<LibraryPicker> {
  // The picker's own choice, while the host gives none.
  LibraryAlbumChoice? _own;
  // The one listened to.
  late LibraryAlbumChoice _choice = _choiceOf(widget);
  // The album [_pages] are of; it stays while the library cannot be read.
  LibraryAlbum? _album;
  LibraryPages? _pages;
  LibraryGallerySource? _gallery;
  AppLifecycleListener? _lifecycle;
  late LibraryAccessSession _access = _accessOf(widget);
  // The host's camera, from a state's button; the limited banner's menu; a
  // failed read's retry.
  final RequestGuard _camera = RequestGuard();
  final RequestGuard _menu = RequestGuard();
  final RequestGuard _retry = RequestGuard();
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
    _choice.addListener(_onChoice);
    _bind(_choice.selected);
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

  static LibraryAccessSession _accessOf(LibraryPicker picker) =>
      LibraryAccessSession(picker.library, policy: picker.policy);

  @override
  void didUpdateWidget(LibraryPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.library, widget.library) ||
        !identical(oldWidget.policy, widget.policy)) {
      _access.dispose();
      _access = _accessOf(widget);
    }
    if (!identical(oldWidget.captures, widget.captures)) {
      oldWidget.captures?.removeListener(_onCaptures);
      widget.captures?.addListener(_onCaptures);
      _captureCount = widget.captures?.value.length ?? 0;
      _bind(_album);
    } else if (!identical(oldWidget.editor, widget.editor)) {
      _bind(_album);
    }
    if (!identical(oldWidget.library, widget.library)) {
      oldWidget.library.access.removeListener(_onAccess);
      widget.library.access.addListener(_onAccess);
      unawaited(_changes?.cancel());
      _changes = widget.library.changes.listen(_onChange);
    }
    final otherLibrary = !identical(oldWidget.library, widget.library);
    if (otherLibrary || !identical(oldWidget.albumChoice, widget.albumChoice)) {
      _choice.removeListener(_onChoice);
      _own?.dispose();
      _own = null;
      _choice = _choiceOf(widget)..addListener(_onChoice);
      _bind(_choice.selected);
      _onAccess();
    }
  }

  LibraryAlbumChoice _choiceOf(LibraryPicker picker) {
    final choice =
        picker.albumChoice ?? (_own = LibraryAlbumChoice(picker.library));
    assert(
      identical(choice.library, picker.library),
      'A LibraryPicker and its albumChoice are over one library.',
    );
    return choice;
  }

  void _onChoice() {
    if (!widget.library.access.value.canRead) return setState(() {});
    setState(() {
      final album = _choice.selected;
      if (album != null && album.id == _album?.id) {
        _album = album;
      } else {
        _bind(album);
      }
    });
  }

  @override
  void dispose() {
    _access.dispose();
    _camera.dispose();
    _menu.dispose();
    _retry.dispose();
    _flight.dispose();
    _choice.removeListener(_onChoice);
    _own?.dispose();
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
    unawaited(_access.begin());
    if (access.canRead) {
      unawaited(reload());
    } else if (mounted) {
      setState(() {});
    }
  }

  /// Reads the albums again and rebinds the grid's pages (the app resumed,
  /// access changed, or the library changed).
  Future<void> reload() async {
    final before = _pages;
    await _choice.reload();
    if (!mounted) return;
    // The album shown is still there: its pages read again in place, so a
    // resume that changed nothing changes nothing on screen.
    if (identical(before, _pages)) before?.reload();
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
        : LibraryGallerySource(
            _pages!,
            captures: widget.captures,
            editor: widget.editor,
          );
  }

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
      onSelected: _choice.choose,
      labels: widget.stateLabels,
      policy: widget.policy,
      tokens: widget.tokens,
      presentMenu: widget.albumMenu,
      press: widget.press,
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
    final access = widget.library.access.value;
    if (!widget.mediaAllowed) {
      return _state(context, LibraryPickerStatus.notAllowed(access: access));
    }
    switch (access) {
      case LibraryAccess.notDetermined:
        return _state(context, const LibraryPickerStatus.undetermined());
      case LibraryAccess.restricted:
        return _state(
          context,
          LibraryPickerStatus.restricted(ask: _access.ask),
        );
      case LibraryAccess.denied:
        return _state(
          context,
          LibraryPickerStatus.denied(
            ask: _access.ask,
            onCamera: switch (widget.onCamera) {
              _ when widget.cameraDenied && !widget.policy.repeatsPrompt =>
                null,
              final open? => () => unawaited(_camera.run(open)),
              null => null,
            },
          ),
        );
      case LibraryAccess.limited || LibraryAccess.partial || LibraryAccess.full:
        break;
    }
    final albums = _choice.albums;
    if (albums == null) {
      return _state(context, switch (_choice.error) {
        final error? => LibraryPickerStatus.failed(
          access: access,
          error: error,
          retry: () => _retry.run(_choice.reload),
        ),
        null => LibraryPickerStatus.loading(access: access),
      });
    }
    final tokens = widget.tokens;
    final album = _album;
    final pages = _pages;
    final banners = _banners(context, access, album);
    if (album == null || pages == null) {
      return _state(
        context,
        LibraryPickerStatus.empty(access: access, banners: banners),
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
      editor: widget.editor,
      physics: widget.physics,
      controller: widget.controller,
      lookup: widget.lookup,
      tapSelects: widget.tapSelects,
      swipeSelects: widget.swipeSelects,
      viewerOpen: _viewerOpen,
      active: widget.active,
      leading: _underHeader(banners),
      press: widget.press,
    );
    return ColoredBox(
      color: tokens.background,
      child: Column(
        children: [
          ?header,
          Expanded(
            child:
                album.count == 0 &&
                    pages.total == 0 &&
                    (widget.captures?.value.isEmpty ?? true)
                ? _state(
                    context,
                    LibraryPickerStatus.empty(
                      access: access,
                      album: album,
                      banners: banners,
                    ),
                  )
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

  // What leads the grid: the room for a header floating over it, then the
  // banners.
  Widget? _underHeader(Widget? banners) => widget.topInset == 0
      ? banners
      : Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: widget.topInset),
            ?banners,
          ],
        );

  Widget _state(BuildContext context, LibraryPickerStatus status) =>
      widget.statusBuilder?.call(context, status) ??
      LibraryPickerStatusView(
        status: status,
        labels: widget.stateLabels,
        notAllowedText: widget.notAllowedText,
        policy: widget.policy,
        tokens: widget.tokens,
        press: widget.press,
        controller: widget.controller,
        physics: widget.physics,
        chrome: widget.chromeOverGrid,
      );

  // Everything the items leave out, one under another; null for nothing.
  Widget? _banners(
    BuildContext context,
    LibraryAccess access,
    LibraryAlbum? album,
  ) {
    final banners = <LibraryPickerBanner>[
      if (access == LibraryAccess.limited)
        LibraryPickerBanner.limited(
          selectMore: _access.selectMore,
          openSettings: _access.openSettings,
        ),
      if (access == LibraryAccess.partial)
        LibraryPickerBanner.partial(selectMore: _access.selectMore),
      if (widget.cameraDenied &&
          !widget.policy.keepsDeniedCameraSlot &&
          (!widget.policy.repeatsPrompt ||
              album?.kind == LibraryAlbumKind.allMedia))
        switch (widget.onCameraTap) {
          final open? when widget.policy.repeatsPrompt =>
            LibraryPickerBanner.cameraDenied(
              step: LibraryAccessStep.prompt,
              ask: () => _camera.run(open),
            ),
          _ => LibraryPickerBanner.cameraDenied(
            step: LibraryAccessStep.settings,
            ask: _access.openSettings,
          ),
        },
    ];
    if (banners.isEmpty) return null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final banner in banners)
          widget.bannerBuilder?.call(context, banner) ??
              LibraryPickerBannerView(
                banner: banner,
                labels: widget.stateLabels,
                tokens: widget.tokens,
                press: widget.press,
                onManage: _manage,
              ),
      ],
    );
  }

  // One menu at a time: the banner stays under it.
  void _manage(BuildContext context, LibraryPickerBanner$Limited banner) {
    Future<void> manage() async {
      final choice = await LibraryManageMenu.show(
        context,
        labels: widget.stateLabels,
        tokens: widget.tokens,
        press: widget.press,
      );
      switch (choice) {
        case LibraryManageChoice.selectMore:
          await banner.selectMore();
        case LibraryManageChoice.changeSettings:
          await banner.openSettings();
        case null:
          return;
      }
    }

    unawaited(_menu.run(manage));
  }
}
