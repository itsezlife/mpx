import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/library/edited_mark.dart';
import 'package:mpx_ui/src/library/library_check.dart';
import 'package:mpx_ui/src/library/library_grid_diagnostics.dart';
import 'package:mpx_ui/src/library/library_grid_policy.dart';
import 'package:mpx_ui/src/library/library_grid_tokens.dart';
import 'package:mpx_ui/src/library/picker_captures.dart';
import 'package:mpx_ui/src/library/picker_editor.dart';
import 'package:mpx_ui/src/press/mpx_press.dart';
import 'package:mpx_ui/src/viewer/viewer_origin.dart';

/// One cell of the library grid: the thumbnail through the asset cache, the
/// check with its order number, the marks, and the host's decoration.
///
/// Built by `LibraryGrid`; public so a host's own grid can draw the same
/// cell.
class LibraryGridCell extends StatelessWidget {
  /// Creates a cell of [asset] (null while its page loads).
  const LibraryGridCell({
    required this.asset,
    required this.extent,
    required this.thumbnailPixels,
    required this.policy,
    required this.tokens,
    required this.labels,
    required this.order,
    required this.dimmed,
    required this.onToggle,
    required this.onOpen,
    this.radius = BorderRadius.zero,
    this.decoration,
    this.originIndex,
    this.highQuality = false,
    this.tapSelects = false,
    this.press,
    this.edited,
    super.key,
  });

  /// The asset's index in the gallery a viewer pages, so the picture is the
  /// viewer's origin under a `ViewerOriginScope` (it opens from and closes
  /// to it, and hides while the viewer covers it); null for none.

  /// The asset, or null while its page loads.
  final LibraryAsset? asset;

  /// The cell's side.
  final double extent;

  /// The thumbnail's pixel size.
  final int thumbnailPixels;

  /// The grid's policy.
  final LibraryGridPolicy policy;

  /// Colours and text styles.
  final LibraryGridTokens tokens;

  /// Words.
  final LibraryGridLabels labels;

  /// The 1-based order of the asset in the selection, or null.
  final int? order;

  /// Whether the selection would refuse the asset now.
  final bool dimmed;

  /// Called by a tap on the check.
  final VoidCallback onToggle;

  /// Called by a tap on the picture.
  final VoidCallback onOpen;

  /// The cell's corners (the first row's outer ones on Android).
  final BorderRadius radius;

  /// The host's mark over the picture (a spoiler, say), or null.
  final Widget? decoration;

  /// See the constructor.
  final int? originIndex;

  /// Whether the checked photo goes in high quality: its badge says so.
  final bool highQuality;

  /// Whether [onOpen] selects the asset instead of opening it: a screen
  /// reader says so.
  final bool tapSelects;

  /// The press feedback of the check, where the policy shows one
  /// ([LibraryGridPolicy.checkPress]); null for the stock highlight. The
  /// picture shows none.
  final MpxPressBuilder? press;

  /// The item's edited picture, shown and marked in place of its thumbnail;
  /// null when it is as it was.
  final EditedPicture? edited;

  bool get _selected => order != null;

  Widget _pressable(BuildContext context, Widget check) => policy.checkPress
      ? (press ?? MpxPress.highlight)(
          context,
          MpxPress(
            onTap: onToggle,
            color: tokens.pressed,
            radius: BorderRadius.circular(policy.checkHitSize / 2),
            child: check,
          ),
        )
      : GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onToggle,
          child: check,
        );

  // The check and the marks fade out while the viewer shows this item, and
  // back once it leaves it: paged on, or the close landed in the cell.
  Widget _overUnderViewer(Widget overlay) => switch (originIndex) {
    final index? => ViewerOriginOverlay(
      index: index,
      duration: policy.viewerOverlayFade,
      curve: policy.viewerOverlayCurve,
      child: overlay,
    ),
    null => overlay,
  };

  @override
  Widget build(BuildContext context) {
    final asset = this.asset;
    if (asset == null) {
      return ClipRRect(
        borderRadius: radius,
        child: ColoredBox(color: tokens.cellPlaceholder),
      );
    }
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    final thumbnail =
        edited?.key ?? PickerCaptureKeys.thumbnailKeyOf(asset, thumbnailPixels);
    final preset = AssetPresets.square(
      extent: extent,
      devicePixelRatio: dpr,
      profile: const AssetProfile(fit: AssetFit.cover),
    );
    Widget picture = AssetView(content: thumbnail, preset: preset);
    if (LibraryGridDiagnostics.enabled) {
      picture = LibraryThumbnailProbe(
        content: thumbnail,
        preset: preset,
        video: asset.kind == LibraryAssetKind.video,
        child: picture,
      );
    }
    if (originIndex case final index?) {
      picture = ViewerOrigin(
        index: index,
        borderRadius: radius,
        child: picture,
      );
    }
    if (policy.selectedImageScale != 1) {
      picture = AnimatedScale(
        scale: _selected ? policy.selectedImageScale : 1,
        duration: policy.selectionDuration,
        curve: policy.selectionCurve,
        child: picture,
      );
    }
    final cell = Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: tokens.cellPlaceholder),
        Semantics(
          label: labels.describe(asset, edited: edited != null),
          selected: _selected,
          button: true,
          onTapHint: tapSelects ? labels.select : labels.open,
          onTap: onOpen,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onOpen,
            child: picture,
          ),
        ),
        ?decoration,
        _overUnderViewer(
          LibraryAssetMarks(
            asset: asset,
            policy: policy,
            tokens: tokens,
            labels: labels,
            highQuality: highQuality && _selected,
            edited: edited != null,
            duration: edited?.duration,
          ),
        ),
        PositionedDirectional(
          top: 0,
          end: 0,
          width: policy.checkHitSize,
          height: policy.checkHitSize,
          child: Semantics(
            checked: _selected,
            label: labels.select,
            value: order?.toString(),
            onTap: onToggle,
            child: _pressable(
              context,
              LibraryCheckPressScale(
                style: policy.check,
                child: Align(
                  alignment: AlignmentDirectional.topEnd,
                  child: Padding(
                    padding: EdgeInsets.all(policy.check.inset),
                    child: _overUnderViewer(
                      LibraryCheck(
                        key: ValueKey(asset.id),
                        style: policy.check,
                        tokens: tokens,
                        order: order,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
    return Opacity(
      opacity: dimmed && !_selected ? policy.disabledOpacity : 1,
      child: ClipRRect(borderRadius: radius, child: cell),
    );
  }
}

/// The marks a library item's picture carries, as the grid draws them on a
/// cell and the selected-items preview on its items. An
/// edited item has a pencil before its duration or HD, or alone in their place.
/// Fills the item's box.
///
/// | | [LibraryGridPolicy.cornerMarks] off | on |
/// | --- | --- | --- |
/// | Video | its duration on a pill after a play mark | an icon at the top start, its duration bare |
/// | Live photo | a mark at the top start | an icon at the top start |
/// | Favourite, slow-motion, time-lapse | none | an icon at the top start, one of them |
/// | Checked photo in high quality | HD on the pill, by the policy | HD bare, by the policy |
class LibraryAssetMarks extends StatelessWidget {
  /// Creates the marks of [asset].
  const LibraryAssetMarks({
    required this.asset,
    required this.policy,
    required this.tokens,
    required this.labels,
    this.highQuality = false,
    this.edited = false,
    this.duration,
    super.key,
  });

  /// How long a video is that is edited; null for the item's own length.
  final Duration? duration;

  /// The item.
  final LibraryAsset asset;

  /// Placement, sizes and which marks show.
  final LibraryGridPolicy policy;

  /// Colours.
  final LibraryGridTokens tokens;

  /// Words.
  final LibraryGridLabels labels;

  /// Whether a photo's badge says HD.
  final bool highQuality;

  /// Whether the item is edited: a pencil among its marks.
  final bool edited;

  bool get _video => asset.kind == LibraryAssetKind.video;

  String? get _text => switch (asset) {
    LibraryAsset(kind: LibraryAssetKind.video, :final duration?) =>
      LibraryGridLabels.formatDuration(this.duration ?? duration),
    _ when highQuality && !_video && policy.highQualityBadge =>
      labels.highQuality,
    _ => null,
  };

  // What the item is, in one icon.
  _MarkIcon? get _icon => switch (asset) {
    _ when !_video && asset.has(LibraryAssetSubtype.live) => _MarkIcon.live,
    _ when asset.has(LibraryAssetSubtype.favourite) => _MarkIcon.favourite,
    _ when _video && asset.has(LibraryAssetSubtype.slowMotion) =>
      _MarkIcon.slowMotion,
    _ when _video && asset.has(LibraryAssetSubtype.timeLapse) =>
      _MarkIcon.timeLapse,
    _ when _video => _MarkIcon.video,
    _ => null,
  };

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Stack(
      fit: StackFit.expand,
      children: policy.cornerMarks ? _bare() : _onPill(),
    ),
  );

  TextStyle get _style => TextStyle(
    color: tokens.badgeForeground,
    fontSize: policy.durationFontSize,
    fontWeight: policy.durationFontWeight,
  );

  Widget _mark(_MarkIcon icon) => CustomPaint(
    key: ValueKey('mpx-mark-${icon.name}'),
    painter: _MarkPainter(icon, tokens.badgeForeground),
  );

  // Before the words, or alone.
  Widget _pencil() => Padding(
    padding: EdgeInsetsDirectional.only(end: _text == null ? 0 : 3),
    child: EditedMark(
      color: tokens.badgeForeground,
      size: policy.durationFontSize + 1,
    ),
  );

  List<Widget> _bare() => [
    if (_icon case final icon?) ...[
      _shade(AlignmentDirectional.topStart),
      PositionedDirectional(
        top: 1,
        start: 0,
        width: 19,
        height: 19,
        child: _mark(icon),
      ),
    ],
    if (_text != null || edited) ...[
      _shade(policy.durationAlignment),
      Align(
        alignment: policy.durationAlignment,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (edited) _pencil(),
              if (_text case final text?)
                Text(
                  text,
                  style: _style.copyWith(
                    shadows: [Shadow(color: tokens.badgeShadow, blurRadius: 4)],
                  ),
                  maxLines: 1,
                ),
            ],
          ),
        ),
      ),
    ],
  ];

  Widget _shade(AlignmentDirectional corner) => CustomPaint(
    key: ValueKey('mpx-mark-shade-$corner'),
    painter: _CornerShade(corner, tokens.shade),
  );

  List<Widget> _onPill() => [
    if (_icon == _MarkIcon.live)
      PositionedDirectional(
        top: 8,
        start: 8,
        width: 22,
        height: 18,
        child: _mark(_MarkIcon.live),
      ),
    if (_text != null || edited)
      Align(
        alignment: policy.durationAlignment,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Container(
            key: const ValueKey('mpx-mark-badge'),
            height: 17,
            padding: const EdgeInsets.symmetric(horizontal: 5),
            decoration: BoxDecoration(
              color: tokens.badgeFill,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Center(
              widthFactor: 1,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (edited) _pencil(),
                  // The words start 13 after the play mark's own start.
                  if (_video && _text != null)
                    SizedBox(
                      width: 13,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: CustomPaint(
                          key: const ValueKey('mpx-mark-play'),
                          size: const Size(8, 9),
                          painter: _PlayMark(tokens.badgeForeground),
                        ),
                      ),
                    ),
                  if (_text case final text?)
                    Text(text, style: _style, maxLines: 1),
                ],
              ),
            ),
          ),
        ),
      ),
  ];
}

/// The shade a bare mark stands on: darkest in its corner, gone 110 along the
/// horizontal edge and 38 along the vertical one.
class _CornerShade extends CustomPainter {
  const _CornerShade(this.corner, this.color);

  final AlignmentDirectional corner;
  final Color color;

  static const double _width = 110;
  static const double _height = 38;

  @override
  void paint(Canvas canvas, Size size) {
    final at = corner.resolve(TextDirection.ltr).alongSize(size);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(at.dx, at.dy)
      ..scale(1, _height / _width)
      ..drawCircle(
        Offset.zero,
        _width,
        Paint()
          ..shader = RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: Offset.zero, radius: _width)),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_CornerShade old) =>
      old.corner != corner || old.color != color;
}

class _PlayMark extends CustomPainter {
  const _PlayMark(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      Path()
        ..moveTo(0, 0)
        ..lineTo(size.width, size.height / 2)
        ..lineTo(0, size.height)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_PlayMark old) => old.color != color;
}

// What an item is, drawn so the package needs no icon font.
enum _MarkIcon { live, favourite, slowMotion, timeLapse, video }

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.icon, this.color);

  final _MarkIcon icon;
  final Color color;

  // The icon's side; it is centred in its box.
  static const double _side = 13;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final fill = Paint()..color = color;
    final c = size.center(Offset.zero);
    const r = _side / 2 - 0.6;
    switch (icon) {
      case _MarkIcon.live:
        canvas
          ..drawCircle(c, r, paint)
          ..drawCircle(c, r * 0.55, paint)
          ..drawCircle(c, r * 0.18, fill);
      case _MarkIcon.slowMotion || _MarkIcon.timeLapse:
        final ticks = icon == _MarkIcon.slowMotion ? 12 : 24;
        for (var i = 0; i < ticks; i++) {
          final a = 2 * math.pi * i / ticks;
          final d = Offset(math.cos(a), math.sin(a));
          canvas.drawLine(c + d * (r * 0.7), c + d * r, paint);
        }
      case _MarkIcon.video:
        canvas.drawPath(
          Path()
            ..addRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(c.dx - 6.5, c.dy - 4, 8.5, 8),
                const Radius.circular(2),
              ),
            )
            ..moveTo(c.dx + 3, c.dy)
            ..lineTo(c.dx + 6.5, c.dy - 3.25)
            ..lineTo(c.dx + 6.5, c.dy + 3.25)
            ..close(),
          fill,
        );
      case _MarkIcon.favourite:
        canvas.drawPath(
          Path()
            ..moveTo(c.dx, c.dy + 5.5)
            ..cubicTo(
              c.dx - 11,
              c.dy - 1.5,
              c.dx - 4.5,
              c.dy - 8.5,
              c.dx,
              c.dy - 3,
            )
            ..cubicTo(
              c.dx + 4.5,
              c.dy - 8.5,
              c.dx + 11,
              c.dy - 1.5,
              c.dx,
              c.dy + 5.5,
            )
            ..close(),
          fill,
        );
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.icon != icon || old.color != color;
}
