import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_ui/src/menu/menu_press.dart';
import 'package:mpx_ui/src/menu/presented_menu.dart';
import 'package:mpx_ui/src/text/mpx_text_root.dart';
import 'package:mpx_ui/src/viewer/gallery_source.dart';
import 'package:mpx_ui/src/viewer/viewer_actions.dart';
import 'package:mpx_ui/src/viewer/viewer_caption.dart';
import 'package:mpx_ui/src/viewer/viewer_change.dart';
import 'package:mpx_ui/src/viewer/viewer_menu.dart';
import 'package:mpx_ui/src/viewer/viewer_policy.dart';
import 'package:mpx_ui/src/viewer/viewer_strip.dart';
import 'package:mpx_ui/src/viewer/viewer_text.dart';
import 'package:mpx_ui/src/viewer/viewer_tokens.dart';
import 'package:mpx_ui/src/viewer/viewer_video.dart';

/// The chrome the viewer draws over its pages: the top bar (back, title and
/// subtitle, bar actions, the overflow button), the "N of M" counter, the
/// caption and the thumbnail strip, and the overflow menu. It shows and
/// hides with [controls], sliding the top up and the bottom down.
///
/// With [ViewerChrome.presentMenu] the host presents the overflow menu and
/// the video settings ([videoSettings]) in its own look; the overlay keeps
/// the buttons, opens one menu at a time and closes it when the controls
/// hide or the item changes.
class ViewerChromeOverlay extends StatefulWidget {
  /// Creates the chrome of the item at [index].
  const ViewerChromeOverlay({
    required this.chrome,
    required this.index,
    required this.source,
    required this.controls,
    required this.tokens,
    required this.policy,
    required this.onBack,
    required this.onSelectIndex,
    required this.onAction,
    super.key,
    this.scope,
    this.bottomInset = 0,
    this.settingsOpen,
    this.settingsLabel = 'Settings',
    this.videoSettings,
    this.videoStrings = const ViewerVideoStrings(),
    this.onMenuChanged,
    this.onCaptionScrolled,
    this.onCaptionTop,
    this.pagePosition,
  });

  /// What the host fills in.
  final ViewerChrome chrome;

  /// The item shown.
  final int index;

  /// The gallery.
  final GallerySource source;

  /// Whether the chrome shows.
  final ValueListenable<bool> controls;

  /// Colours and type.
  final ViewerTokens tokens;

  /// Timings and layout.
  final ViewerPolicy policy;

  /// The back button.
  final VoidCallback onBack;

  /// A thumbnail was tapped.
  final ValueChanged<int> onSelectIndex;

  /// An action was chosen for [index].
  final void Function(ViewerAction action, int index) onAction;

  /// The cache the thumbnails attach to.
  final AssetCacheScope? scope;

  /// Room left at the bottom for the video controls.
  final double bottomInset;

  /// Whether the video's settings are open: when given, the top bar has the
  /// button that opens them, before the overflow button.
  final ValueNotifier<bool>? settingsOpen;

  /// The settings button's semantic label.
  final String settingsLabel;

  /// What the video settings show and set, for a host that presents them
  /// ([ViewerChrome.presentMenu]); the settings button toggles
  /// [settingsOpen] instead when null.
  final ViewerVideoSettings? videoSettings;

  /// The video controls' texts, handed to a host's settings menu.
  final ViewerVideoStrings videoStrings;

  /// Told when the overflow menu or a menu the host presents opens or
  /// closes, so the viewer keeps its controls while it is open.
  final ValueChanged<bool>? onMenuChanged;

  /// Told when the caption is scrolled away from its start or back to it.
  final ValueChanged<bool>? onCaptionScrolled;

  /// Told where the caption's top edge is on the screen.
  final ValueChanged<double>? onCaptionTop;

  /// The pager's continuous page: the thumbnail strip follows a drag by it.
  final ValueListenable<double>? pagePosition;

  @override
  State<ViewerChromeOverlay> createState() => ViewerChromeOverlayState();
}

/// The state of a [ViewerChromeOverlay]: the viewer closes its menu on a back.
class ViewerChromeOverlayState extends State<ViewerChromeOverlay> {
  // The way the item went last: the title, the counter and the rest slide
  // that way as they change.
  int _direction = 1;
  bool _menuState = false;
  // The menu the host presents, while it is up: one at a time.
  PresentedMenu? _presented;
  // The actions of the overflow menu the host presents, while it is up:
  // they follow the host's actions as they change. Not disposed: the host's
  // menu may still remove its listener after the menu has gone, and a
  // notifier holds nothing else.
  ValueNotifier<List<ViewerAction>>? _moreLive;
  bool _reported = false;

  bool get _menuOpen => _menuState;
  set _menuOpen(bool value) {
    if (value == _menuState) return;
    _menuState = value;
    _report();
  }

  // Told after the frame: a close from a rebuild must not rebuild the
  // viewer that is building it.
  void _report() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final open = _menuState || _presented != null;
    if (open == _reported) return;
    _reported = open;
    widget.onMenuChanged?.call(open);
  });

  // Puts up the host's menu, unless one is up already: a burst of taps on
  // the button, or a tap and a press slid out of it, opens one menu.
  PresentedMenu? _present(
    ViewerMenu Function() menu,
    ViewerMenuPresenter present,
  ) {
    if (_presented != null) return null;
    final shown = _presented = present(context, menu());
    _report();
    unawaited(
      shown.closed.then((_) {
        if (!identical(_presented, shown)) return;
        _presented = null;
        _moreLive = null;
        if (mounted) _report();
      }),
    );
    return shown;
  }

  /// Closes the menu that is up, the package's own or the host's, and says
  /// whether there was one. The answer holds at once, with no frame between:
  /// of two backs in a burst the second finds no menu.
  bool closeMenu() {
    if (!_menuState && _presented == null) return false;
    _closePresented();
    if (_menuState) setState(() => _menuOpen = false);
    return true;
  }

  void _closePresented() {
    final shown = _presented;
    if (shown == null) return;
    _presented = null;
    _moreLive = null;
    shown.close();
    if (mounted) _report();
  }

  @override
  void initState() {
    super.initState();
    widget.controls.addListener(_controlsChanged);
  }

  @override
  void didUpdateWidget(ViewerChromeOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controls, widget.controls)) {
      oldWidget.controls.removeListener(_controlsChanged);
      widget.controls.addListener(_controlsChanged);
    }
    if (oldWidget.index != widget.index) {
      _menuOpen = false;
      _closePresented();
      _direction = widget.index > oldWidget.index ? 1 : -1;
    }
  }

  @override
  void dispose() {
    widget.controls.removeListener(_controlsChanged);
    // Closed once this frame's unmounting is over: the host's menu may sit
    // in a tree going away with this one, where its close cannot look up
    // its ancestors any more.
    if (_presented case final shown?) scheduleMicrotask(shown.close);
    _presented = null;
    _moreLive = null;
    super.dispose();
  }

  // The open overflow menu follows the actions as the host gives them now
  // (a right taken away while it is up), as the package's own menu does,
  // and closes, empty, when none is left. Told after the frame: the host's menu
  // must not rebuild during this build.
  void _followLive(List<ViewerAction> actions) {
    final live = _moreLive;
    if (live == null || _sameRows(live.value, actions)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!identical(_moreLive, live)) return;
      // The rows go at once, even the last: a row taken away is not drawn
      // while the menu closes.
      live.value = actions;
      if (actions.isEmpty) _closePresented();
    });
  }

  // Whether two lists of actions make the same rows. The host's builder
  // makes new actions (and icons) on every build, so they are told apart by
  // their labels, which are what a row shows and names.
  static bool _sameRows(List<ViewerAction> a, List<ViewerAction> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].label != b[i].label) return false;
    }
    return true;
  }

  void _controlsChanged() {
    if (!mounted) return;
    if (!widget.controls.value) _closePresented();
    setState(() {
      if (!widget.controls.value) _menuOpen = false;
    });
  }

  // The run of the gallery the strip shows: the group of the item shown, or
  // the whole gallery; none without thumbnails, or for a run of one.
  GalleryGroup? get _stripGroup =>
      widget.chrome.stripGroupOf(widget.index, widget.source.count);

  List<ViewerAction> _actions(GalleryItem item) =>
      widget.chrome.actions?.call(widget.index, item) ?? const [];

  @override
  Widget build(BuildContext context) => MpxTextRoot.wrap(
    context,
    DefaultTextStyle.merge(
      style: widget.tokens.subtitle,
      child: _build(context),
    ),
  );

  Widget _build(BuildContext context) {
    final item = widget.source.itemAt(widget.index);
    final visible = widget.controls.value;
    final padding = MediaQuery.paddingOf(context);
    final metrics = widget.policy.chrome;
    final actions = item == null ? const <ViewerAction>[] : _actions(item);
    final menu = [
      for (final action in actions)
        if (!action.inBar) action,
    ];
    _followLive(menu);
    final stripGroup = _stripGroup;
    final counter = widget.chrome.counterShownAt(
      widget.index,
      widget.source.count,
    );
    return Stack(
      children: [
        Positioned(
          key: const ValueKey('mpx-viewer-top-layer'),
          left: 0,
          right: 0,
          top: 0,
          child: _Shown(
            visible: visible,
            slide: -widget.policy.controlsSlide,
            duration: widget.policy.controlsDuration,
            hideDuration: widget.policy.controlsHideDuration,
            child: Column(
              key: const ValueKey('mpx-viewer-top'),
              mainAxisSize: MainAxisSize.min,
              children: [
                _topBar(context, item, actions, menu, padding.top),
                if (counter) _counter(metrics),
              ],
            ),
          ),
        ),
        if (item != null)
          if (_caption(context, item, metrics, padding) case final caption?)
            Positioned(
              // Keyed, as the bars are: an item with a caption after one
              // without must not take the bottom bar's element by its place
              // (and the strip's, which a finger may be dragging).
              key: const ValueKey('mpx-viewer-caption-layer'),
              left: 0,
              right: 0,
              // Under the top bar and its counter, over the strip, the video
              // controls and the navigation bar: the room a drag grows it in.
              top:
                  padding.top +
                  metrics.topBarHeight +
                  (counter ? metrics.counterGap + metrics.counterHeight : 0),
              bottom:
                  padding.bottom +
                  widget.bottomInset +
                  (stripGroup != null ? metrics.stripHeight : 0),
              child: _Shown(
                visible: visible,
                slide: widget.policy.controlsSlide,
                duration: widget.policy.controlsDuration,
                hideDuration: widget.policy.controlsHideDuration,
                child: caption,
              ),
            ),
        Positioned(
          key: const ValueKey('mpx-viewer-bottom-layer'),
          left: 0,
          right: 0,
          bottom: 0,
          child: _Shown(
            visible: visible,
            slide: widget.policy.controlsSlide,
            duration: widget.policy.controlsDuration,
            hideDuration: widget.policy.controlsHideDuration,
            child: Column(
              key: const ValueKey('mpx-viewer-bottom'),
              mainAxisSize: MainAxisSize.min,
              children: [
                if (stripGroup case final group?) _strip(metrics, group),
                SizedBox(height: widget.bottomInset),
                // The navigation bar's scrim, the bars' fill, as the top
                // bar's covers the status bar: the system bar itself is
                // clear and the picture runs on under it.
                ColoredBox(
                  key: const ValueKey('mpx-viewer-navigation-scrim'),
                  color: widget.tokens.barFill,
                  child: SizedBox(
                    width: double.infinity,
                    height: padding.bottom,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_menuOpen && visible) ..._menu(menu, padding.top, metrics),
      ],
    );
  }

  Widget _topBar(
    BuildContext context,
    GalleryItem? item,
    List<ViewerAction> actions,
    List<ViewerAction> menu,
    double top,
  ) {
    final tokens = widget.tokens;
    final metrics = widget.policy.chrome;
    final chrome = widget.chrome;
    final title = item == null
        ? null
        : chrome.title?.call(context, widget.index, item);
    final subtitle = item == null
        ? null
        : chrome.subtitle?.call(context, widget.index, item);
    return ColoredBox(
      color: tokens.barFill,
      child: Padding(
        padding: EdgeInsets.only(top: top),
        child: SizedBox(
          height: metrics.topBarHeight,
          child: Row(
            children: [
              _button(
                key: const ValueKey('mpx-viewer-back'),
                label: chrome.strings.back,
                icon: chrome.backIcon ?? _Glyph.back(tokens.foreground),
                onTap: widget.onBack,
              ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null)
                      _changing(title, chrome.titleTransition, tokens.title, (
                        'title',
                        widget.index,
                      )),
                    if (subtitle != null)
                      _changing(
                        subtitle,
                        chrome.subtitleTransition,
                        tokens.subtitle,
                        ('subtitle', widget.index),
                      ),
                  ],
                ),
              ),
              for (final action in actions)
                if (action.inBar)
                  _button(
                    label: action.label,
                    icon: action.icon!,
                    onTap: () => widget.onAction(action, widget.index),
                  ),
              if (widget.settingsOpen case final open?)
                switch ((chrome.presentMenu, widget.videoSettings, item)) {
                  (final present?, final settings?, final item?) => _menuButton(
                    key: const ValueKey('mpx-viewer-settings'),
                    label: widget.settingsLabel,
                    icon: _settingsIcon(chrome, settings),
                    present: present,
                    menu: (anchor, {required held}) => ViewerSettingsMenu(
                      anchor: anchor,
                      held: held,
                      index: widget.index,
                      item: item,
                      settings: settings,
                      strings: widget.videoStrings,
                    ),
                  ),
                  _ => _button(
                    key: const ValueKey('mpx-viewer-settings'),
                    label: widget.settingsLabel,
                    icon: _settingsIcon(chrome, widget.videoSettings),
                    onTap: () => open.value = !open.value,
                  ),
                },
              if (menu.isNotEmpty)
                switch ((chrome.presentMenu, item)) {
                  (final present?, final item?) => _menuButton(
                    key: const ValueKey('mpx-viewer-more'),
                    label: chrome.strings.more,
                    icon: chrome.moreIcon ?? _Glyph.more(tokens.foreground),
                    present: present,
                    menu: (anchor, {required held}) => ViewerMoreMenu(
                      anchor: anchor,
                      held: held,
                      index: widget.index,
                      item: item,
                      actions: menu,
                      liveActions: _moreLive = ValueNotifier(menu),
                      onSelected: (action) =>
                          widget.onAction(action, widget.index),
                    ),
                  ),
                  _ => _button(
                    key: const ValueKey('mpx-viewer-more'),
                    label: chrome.strings.more,
                    icon: chrome.moreIcon ?? _Glyph.more(tokens.foreground),
                    onTap: () => setState(() => _menuOpen = !_menuOpen),
                  ),
                },
            ],
          ),
        ),
      ),
    );
  }

  // The settings button's icon: the host's icon at the speed playing when
  // it builds one per speed, else its fixed icon, else the sliders.
  Widget _settingsIcon(ViewerChrome chrome, ViewerVideoSettings? settings) =>
      switch ((chrome.settingsIconOf, settings)) {
        (final iconOf?, final settings?) => ValueListenableBuilder<double>(
          valueListenable: settings.speed,
          builder: (context, speed, _) => iconOf(context, speed),
        ),
        _ => chrome.settingsIcon ?? _Glyph.settings(widget.tokens.foreground),
      };

  Widget _button({
    required String label,
    required Widget icon,
    required VoidCallback onTap,
    Key? key,
  }) {
    final extent = widget.policy.chrome.topBarHeight;
    return Semantics(
      key: key,
      button: true,
      label: label,
      child: SizedBox.square(
        dimension: extent,
        child: widget.chrome.barButton(
          context,
          ViewerBarButton(
            label: label,
            extent: extent,
            onTap: onTap,
            child: Center(
              child: IconTheme(
                data: IconThemeData(color: widget.tokens.foreground, size: 24),
                child: icon,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // A bar button whose menu the host presents: a tap puts it up (or closes
  // it, when it is the one up), and a press dragged down out of the button
  // puts it up and slides over its rows.
  Widget _menuButton({
    required Key key,
    required String label,
    required Widget icon,
    required ViewerMenuPresenter present,
    required ViewerMenu Function(Rect anchor, {required bool held}) menu,
  }) => MenuPress(
    open: (anchor) => _present(() => menu(anchor, held: true), present),
    child: Builder(
      builder: (context) => _button(
        key: key,
        label: label,
        icon: icon,
        onTap: () {
          if (_presented case final shown?) {
            shown.close();
            return;
          }
          final box = context.findRenderObject();
          if (box is! RenderBox || !box.hasSize) return;
          final anchor = box.localToGlobal(Offset.zero) & box.size;
          _present(() => menu(anchor, held: false), present);
        },
      ),
    ),
  );

  // A part of the chrome that changes with the item: a text that is only a
  // text is animated as a text (the runs that differ are swapped), anything
  // else crossfades, sliding the way the item went. A part the next item
  // shares does not change at all.
  Widget _changing(
    Widget content,
    ViewerChangeTransition transition,
    TextStyle style,
    Object fallback,
  ) {
    if (transition.kind != ViewerChangeKind.crossfade &&
        content is Text &&
        content.data != null) {
      return ViewerAnimatedText(
        content.data!,
        style: style.merge(content.style),
        byWords: transition.kind == ViewerChangeKind.words,
        moveAmplitude: transition.amplitude,
        duration: transition.duration,
        curve: transition.curve,
      );
    }
    return ViewerChangeSwitcher(
      transition: transition.kind == ViewerChangeKind.crossfade
          ? transition
          : ViewerChangeTransition(
              duration: transition.duration,
              curve: transition.curve,
              distance: 8,
            ),
      direction: _direction,
      child: KeyedSubtree(
        key: ViewerChangeKey.of(content, fallback),
        child: DefaultTextStyle.merge(
          style: style,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          child: content,
        ),
      ),
    );
  }

  Widget _counter(ViewerChromeMetrics metrics) {
    final text = widget.chrome.strings.counter(
      widget.index + 1,
      widget.source.count,
    );
    return Padding(
      padding: EdgeInsets.only(top: metrics.counterGap),
      child: Container(
        key: const ValueKey('mpx-viewer-counter'),
        height: metrics.counterHeight,
        padding: EdgeInsets.symmetric(horizontal: metrics.counterPadding),
        decoration: BoxDecoration(
          color: widget.tokens.barFill,
          borderRadius: BorderRadius.circular(metrics.counterRadius),
        ),
        // As wide as its text: an alignment on the box itself would stretch
        // the pill across the column, a bar that shows once a zoomed
        // picture lies under it.
        child: Align(
          widthFactor: 1,
          child: _changing(
            Text(text),
            widget.chrome.counterTransition,
            widget.tokens.counter,
            ('counter', widget.index),
          ),
        ),
      ),
    );
  }

  Widget? _caption(
    BuildContext context,
    GalleryItem item,
    ViewerChromeMetrics metrics,
    EdgeInsets padding,
  ) {
    final caption = widget.chrome.caption?.call(context, widget.index, item);
    if (caption == null) return null;
    final style = widget.tokens.caption;
    final line = (style.fontSize ?? 16) * (style.height ?? 1.2);
    // The first height is the metric's lines (two in landscape);
    // a longer caption grows from it under a drag.
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final lines = landscape
        ? math.min(2, metrics.captionMaxLines)
        : metrics.captionMaxLines;
    return ViewerCaptionSheet(
      onScrolled: widget.onCaptionScrolled,
      onTopChanged: widget.onCaptionTop,
      fill: widget.tokens.barFill,
      padding: metrics.captionPadding,
      collapsedHeight: line * lines + metrics.captionPadding.vertical,
      child: ViewerChangeSwitcher(
        transition: widget.chrome.captionTransition,
        direction: _direction,
        alignment: AlignmentDirectional.topStart,
        child: KeyedSubtree(
          key: ViewerChangeKey.of(caption, ('caption', widget.index)),
          child: DefaultTextStyle.merge(style: style, child: caption),
        ),
      ),
    );
  }

  // Keyed by the group: paged into another one, the strip comes in anew on
  // its items, as it does when the chrome shows.
  Widget _strip(ViewerChromeMetrics metrics, GalleryGroup group) =>
      ViewerThumbnailStrip(
        key: ValueKey(('mpx-viewer-strip-group', group.start)),
        group: group,
        source: widget.source,
        index: widget.index,
        position: widget.pagePosition,
        metrics: metrics,
        fill: widget.tokens.barFill,
        placeholder: widget.tokens.placeholder,
        scope: widget.scope,
        onSelect: widget.onSelectIndex,
      );

  List<Widget> _menu(
    List<ViewerAction> menu,
    double top,
    ViewerChromeMetrics metrics,
  ) {
    final tokens = widget.tokens;
    return [
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _menuOpen = false),
        ),
      ),
      Positioned(
        top: top + 4,
        right: 4,
        child: Container(
          key: const ValueKey('mpx-viewer-menu'),
          constraints: BoxConstraints(minWidth: metrics.menuMinWidth),
          color: tokens.menuBackground,
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final action in menu)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      setState(() => _menuOpen = false);
                      widget.onAction(action, widget.index);
                    },
                    child: SizedBox(
                      height: metrics.menuItemHeight,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            if (action.icon != null) ...[
                              IconTheme(
                                data: IconThemeData(
                                  color: tokens.menuForeground,
                                  size: 24,
                                ),
                                child: action.icon!,
                              ),
                              const SizedBox(width: 16),
                            ],
                            Text(
                              action.label,
                              style: tokens.subtitle.copyWith(
                                color: tokens.menuForeground,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ];
  }
}

// Slides [child] by [slide] and fades it out when not [visible], and stops it
// taking touches.
class _Shown extends StatelessWidget {
  const _Shown({
    required this.visible,
    required this.slide,
    required this.duration,
    required this.hideDuration,
    required this.child,
  });

  final bool visible;
  final double slide;
  final Duration duration;
  final Duration hideDuration;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !visible,
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: visible ? 1 : 0),
      duration: visible ? duration : hideDuration,
      builder: (context, t, child) => Transform.translate(
        offset: Offset(0, slide * (1 - t)),
        child: Opacity(opacity: t.clamp(0.0, 1.0), child: child),
      ),
      child: child,
    ),
  );
}

// A plain glyph for a host that brings no icons: a back arrow or three dots.
class _Glyph extends StatelessWidget {
  const _Glyph.back(this.color) : _kind = _GlyphKind.back;

  const _Glyph.more(this.color) : _kind = _GlyphKind.more;

  const _Glyph.settings(this.color) : _kind = _GlyphKind.settings;

  final Color color;
  final _GlyphKind _kind;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(24),
    painter: _GlyphPainter(color, _kind),
  );
}

enum _GlyphKind { back, more, settings }

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.color, this.kind);

  final Color color;
  final _GlyphKind kind;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final w = size.width;
    final h = size.height;
    switch (kind) {
      case _GlyphKind.back:
        // One path, one stroke: the shaft and the chevron meet at the tip
        // in a round join, with no cap laid over another (no bump, and a
        // translucent colour stays even).
        canvas.drawPath(
          Path()
            ..moveTo(w * 0.8, h / 2)
            ..lineTo(w * 0.2, h / 2)
            ..moveTo(w * 0.45, h * 0.25)
            ..lineTo(w * 0.2, h / 2)
            ..lineTo(w * 0.45, h * 0.75),
          paint,
        );
      case _GlyphKind.more:
        paint.style = PaintingStyle.fill;
        for (final y in [0.25, 0.5, 0.75]) {
          canvas.drawCircle(Offset(w / 2, h * y), 2, paint);
        }
      case _GlyphKind.settings:
        // Two sliders: a line each, with a knob. Drawn opaque on a layer of
        // the colour's alpha: where a knob sits on its line a translucent
        // colour is laid once, not twice.
        final opaque = color.withValues(alpha: 1);
        paint.color = opaque;
        canvas
          ..saveLayer(
            (Offset.zero & size).inflate(4),
            Paint()..color = Color.fromRGBO(0, 0, 0, color.a),
          )
          ..drawPath(
            Path()
              ..moveTo(w * 0.1, h * 0.32)
              ..lineTo(w * 0.9, h * 0.32)
              ..moveTo(w * 0.1, h * 0.68)
              ..lineTo(w * 0.9, h * 0.68),
            paint,
          );
        final knob = Paint()..color = opaque;
        canvas
          ..drawCircle(Offset(w * 0.68, h * 0.32), 3.2, knob)
          ..drawCircle(Offset(w * 0.32, h * 0.68), 3.2, knob)
          ..restore();
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.kind != kind;
}
