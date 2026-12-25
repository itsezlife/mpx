import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/library/library_grid_tokens.dart';

/// What a [LibraryCheck] looks like at one moment of its way on or off.
@immutable
final class LibraryCheckFrame {
  /// Creates a frame.
  const LibraryCheckFrame({
    required this.progress,
    this.scale = 1,
    this.sweep = 0,
    this.hole = 0,
    this.fillScale = 1,
    this.fillOpacity = 1,
    this.numberScaleX = 1,
    this.numberScaleY = 1,
    this.numberOpacity = 1,
  });

  /// How far the check is on, 0 to 1.
  final double progress;

  /// The whole check's scale, its ring included.
  final double scale;

  /// How much of the outline is drawn, 0 to 1 of a turn; its opacity too.
  final double sweep;

  /// The radius left open in the middle of the disc, as a part of the disc's.
  final double hole;

  /// The disc's scale.
  final double fillScale;

  /// The disc's opacity.
  final double fillOpacity;

  /// The number's width.
  final double numberScaleX;

  /// The number's height.
  final double numberScaleY;

  /// The number's opacity.
  final double numberOpacity;
}

/// How a check turns on and off.
///
/// | | [LibraryCheckMotion.sweep] | [LibraryCheckMotion.pop] |
/// | --- | --- | --- |
/// | On | the outline sweeps round, the disc fills inward in the first half, the number widens in the second | the disc grows as the number fades in, and the check dips to 0.9, overshoots to 1.1 and settles |
/// | Off | the same, back from where it stands | the disc and the number shrink and fade, and the check dips to 0.9 |
@immutable
sealed class LibraryCheckMotion {
  const LibraryCheckMotion();

  /// An outline that sweeps round and a disc that fills inward.
  const factory LibraryCheckMotion.sweep({Duration duration, Curve curve}) =
      LibraryCheckSweep;

  /// A disc that grows and a check that pops.
  const factory LibraryCheckMotion.pop({
    Duration fillIn,
    Duration fillOut,
    Duration dip,
    Duration rise,
    Duration settle,
  }) = LibraryCheckPop;

  /// How long the way on ([selected]) or off takes.
  Duration durationOf({required bool selected});

  /// The frame [elapsed] into the way on ([selected]) or off, which began
  /// with the check on by [from].
  LibraryCheckFrame frameAt(
    Duration elapsed, {
    required bool selected,
    required double from,
  });

  /// The frame of a check at rest.
  LibraryCheckFrame rest({required bool selected}) => frameAt(
    durationOf(selected: selected),
    selected: selected,
    from: selected ? 1 : 0,
  );

  static double _part(Duration elapsed, Duration of) => of == Duration.zero
      ? 1
      : (elapsed.inMicroseconds / of.inMicroseconds).clamp(0.0, 1.0);
}

/// See [LibraryCheckMotion.sweep].
final class LibraryCheckSweep extends LibraryCheckMotion {
  /// Creates the motion.
  const LibraryCheckSweep({
    this.duration = const Duration(milliseconds: 200),
    this.curve = Curves.easeOut,
  });

  /// How long it takes, from wherever it starts.
  final Duration duration;

  /// Its curve.
  final Curve curve;

  @override
  Duration durationOf({required bool selected}) => duration;

  @override
  LibraryCheckFrame frameAt(
    Duration elapsed, {
    required bool selected,
    required double from,
  }) {
    final t = curve.transform(LibraryCheckMotion._part(elapsed, duration));
    final progress = from + ((selected ? 1 : 0) - from) * t;
    final round = progress >= 0.5 ? 1.0 : progress / 0.5;
    return LibraryCheckFrame(
      progress: progress,
      sweep: progress,
      hole: 1 - round,
      numberScaleX: progress < 0.5 ? 0 : (progress - 0.5) / 0.5,
    );
  }
}

/// See [LibraryCheckMotion.pop].
final class LibraryCheckPop extends LibraryCheckMotion {
  /// Creates the motion.
  const LibraryCheckPop({
    this.fillIn = const Duration(milliseconds: 210),
    this.fillOut = const Duration(milliseconds: 150),
    this.dip = const Duration(milliseconds: 80),
    this.rise = const Duration(milliseconds: 130),
    this.settle = const Duration(milliseconds: 100),
  });

  /// How long the disc grows.
  final Duration fillIn;

  /// How long the disc shrinks.
  final Duration fillOut;

  /// How long the check takes down to 0.9.
  final Duration dip;

  /// How long it takes up from there: to 1.1 on the way on, to 1 on the way
  /// off.
  final Duration rise;

  /// How long it takes back to 1 on the way on.
  final Duration settle;

  static const double _dipped = 0.9;
  static const double _risen = 1.1;

  // The disc runs ahead of the number on the way on.
  static const double _lead = 1.35;

  @override
  Duration durationOf({required bool selected}) {
    final pop = selected ? dip + rise + settle : dip + rise;
    final fill = selected ? fillIn : fillOut;
    return pop > fill ? pop : fill;
  }

  @override
  LibraryCheckFrame frameAt(
    Duration elapsed, {
    required bool selected,
    required double from,
  }) {
    final scale = _scaleAt(elapsed, selected: selected);
    if (selected) {
      final progress = Curves.easeOut.transform(
        LibraryCheckMotion._part(elapsed, fillIn),
      );
      final fill = math.min(1, progress * _lead);
      return LibraryCheckFrame(
        progress: progress,
        scale: scale,
        // The disc's box is inset from both of its sides at once.
        fillScale: math.max(0, 2 * fill - 1),
        numberOpacity: progress,
      );
    }
    final progress =
        1 - Curves.easeIn.transform(LibraryCheckMotion._part(elapsed, fillOut));
    return LibraryCheckFrame(
      progress: progress,
      scale: scale,
      fillScale: progress,
      fillOpacity: progress,
      numberScaleX: progress,
      numberScaleY: progress,
      numberOpacity: progress * progress,
    );
  }

  double _scaleAt(Duration elapsed, {required bool selected}) {
    double between(double a, double b, Curve curve, Duration at, Duration of) =>
        a + (b - a) * curve.transform(LibraryCheckMotion._part(at, of));
    if (elapsed < dip) {
      return between(1, _dipped, Curves.easeOut, elapsed, dip);
    }
    final risen = selected ? _risen : 1.0;
    if (elapsed < dip + rise) {
      return between(_dipped, risen, Curves.easeOut, elapsed - dip, rise);
    }
    return between(risen, 1, Curves.easeIn, elapsed - dip - rise, settle);
  }
}

/// The metrics of a check with an order number, and its motion.
///
/// | | [$Android] | [$IOS] |
/// | --- | --- | --- |
/// | Box, and its inset from the corner | 26, 5 | 29, 3 |
/// | Idle | a faint disc of 11 under the ring | the ring alone, with a soft shadow |
/// | Ring, 1.5 wide | radius 10.5 | radius 11.75 and a physical pixel |
/// | Disc | radius 11.5, over the ring, in an outline | radius 11 and a physical pixel, inside the ring |
/// | Number | 14; 10 at three digits, 8 at more | 16; 15 at two digits, 13 at more |
/// | Motion | [LibraryCheckMotion.sweep] | [LibraryCheckMotion.pop] |
/// | Press | none | to 0.85 in 150 ms, back in 250 ms |
@immutable
final class LibraryCheckStyle {
  /// Creates a style.
  const LibraryCheckStyle({
    required this.extent,
    required this.inset,
    required this.ringRadius,
    required this.fillRadius,
    required this.numberSizes,
    required this.numberWeight,
    required this.motion,
    this.ringWidth = 1.5,
    this.ringShadow = 0,
    this.idleRadius = 0,
    this.outlineRadius = 0,
    this.outlineWidth = 0,
    this.physicalPixels = 0,
    this.pressScale = 1,
    this.pressIn = Duration.zero,
    this.pressOut = Duration.zero,
  });

  /// Android's check.
  static const LibraryCheckStyle $Android = LibraryCheckStyle(
    extent: 26,
    inset: 5,
    idleRadius: 11,
    ringRadius: 10.5,
    fillRadius: 11.5,
    outlineRadius: 11.8,
    outlineWidth: 1.5,
    numberSizes: [14, 14, 10, 8],
    numberWeight: FontWeight.w500,
    motion: LibraryCheckMotion.sweep(),
  );

  /// iOS's check.
  static const LibraryCheckStyle $IOS = LibraryCheckStyle(
    extent: 29,
    inset: 3,
    ringRadius: 11.75,
    fillRadius: 11,
    physicalPixels: 1,
    ringShadow: 2.5,
    numberSizes: [16, 15, 13],
    numberWeight: FontWeight.w500,
    motion: LibraryCheckMotion.pop(),
    pressScale: 0.85,
    pressIn: Duration(milliseconds: 150),
    pressOut: Duration(milliseconds: 250),
  );

  /// The side of the box the check is centred in.
  final double extent;

  /// The box's distance from the picture's top and trailing edges.
  final double inset;

  /// The ring's radius, to the middle of its line.
  final double ringRadius;

  /// The ring's line.
  final double ringWidth;

  /// The blur of the ring's shadow; zero for none.
  final double ringShadow;

  /// The disc behind the ring, on or off; zero for none.
  final double idleRadius;

  /// The disc's radius.
  final double fillRadius;

  /// The radius of the outline round the disc, to the middle of its line.
  final double outlineRadius;

  /// The outline's line; zero for none.
  final double outlineWidth;

  /// How many of the screen's own pixels the ring and the disc are wider by,
  /// each way.
  final double physicalPixels;

  /// The number's size by its count of digits; the last for any more.
  final List<double> numberSizes;

  /// The number's weight.
  final FontWeight numberWeight;

  /// How the check turns on and off.
  final LibraryCheckMotion motion;

  /// The check's scale while it is held; 1 for no change.
  final double pressScale;

  /// How long the check takes to [pressScale].
  final Duration pressIn;

  /// How long it takes back.
  final Duration pressOut;

  /// [ringRadius] on a screen of [devicePixelRatio].
  double ringRadiusAt(double devicePixelRatio) =>
      ringRadius + physicalPixels / devicePixelRatio;

  /// [fillRadius] on a screen of [devicePixelRatio].
  double fillRadiusAt(double devicePixelRatio) =>
      fillRadius + physicalPixels / devicePixelRatio;

  /// The size of the number [order].
  double numberSizeOf(int order) =>
      numberSizes[math.min('$order'.length, numberSizes.length) - 1];
}

/// A check with the order number of what it selects, drawn and moved by a
/// [LibraryCheckStyle]. It takes no input; the first build does not animate.
class LibraryCheck extends StatefulWidget {
  /// Creates a check showing [order], off when null.
  const LibraryCheck({
    required this.style,
    required this.tokens,
    this.order,
    super.key,
  });

  /// Metrics and motion.
  final LibraryCheckStyle style;

  /// Colours, and the number's typeface.
  final LibraryGridTokens tokens;

  /// The 1-based order; null while off.
  final int? order;

  @override
  State<LibraryCheck> createState() => _LibraryCheckState();
}

class _LibraryCheckState extends State<LibraryCheck>
    with SingleTickerProviderStateMixin {
  // How far the way under way has come; at rest, 1.
  late final AnimationController _way = AnimationController(
    vsync: this,
    value: 1,
  );

  // How far on the check was as the way began, and the number it leaves with.
  late double _from = widget.order == null ? 0 : 1;
  late int? _number = widget.order;

  bool get _selected => widget.order != null;

  LibraryCheckFrame get _frame {
    final motion = widget.style.motion;
    final whole = motion.durationOf(selected: _selected);
    return motion.frameAt(whole * _way.value, selected: _selected, from: _from);
  }

  @override
  void didUpdateWidget(LibraryCheck old) {
    super.didUpdateWidget(old);
    _number = widget.order ?? _number;
    if ((old.order != null) == _selected) return;
    final motion = old.style.motion;
    final was = old.order != null;
    _from = motion
        .frameAt(
          motion.durationOf(selected: was) * _way.value,
          selected: was,
          from: _from,
        )
        .progress;
    _way
      ..duration = widget.style.motion.durationOf(selected: _selected)
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _way.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    return SizedBox.square(
      dimension: style.extent,
      child: AnimatedBuilder(
        animation: _way,
        builder: (context, _) {
          final frame = _frame;
          final number = switch (_number) {
            final order? when _selected || frame.progress > 0 => order,
            _ => null,
          };
          return Transform.scale(
            scale: frame.scale,
            child: CustomPaint(
              painter: _CheckPainter(style, widget.tokens, frame, dpr),
              child: number == null
                  ? null
                  : Opacity(
                      opacity: frame.numberOpacity,
                      child: Transform.scale(
                        scaleX: frame.numberScaleX,
                        scaleY: frame.numberScaleY,
                        child: Center(
                          child: Text(
                            '$number',
                            maxLines: 1,
                            softWrap: false,
                            // Drawn into a disc of a fixed size.
                            textScaler: TextScaler.noScaling,
                            style: widget.tokens.checkNumber.copyWith(
                              fontSize: style.numberSizeOf(number),
                              fontWeight: style.numberWeight,
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter(this.style, this.tokens, this.frame, this.dpr);

  final LibraryCheckStyle style;
  final LibraryGridTokens tokens;
  final LibraryCheckFrame frame;
  final double dpr;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    if (style.idleRadius > 0) {
      canvas.drawCircle(
        centre,
        style.idleRadius,
        Paint()..color = tokens.checkIdleFill,
      );
    }
    final ring = Paint()
      ..color = tokens.checkRing
      ..style = PaintingStyle.stroke
      ..strokeWidth = style.ringWidth;
    final radius = style.ringRadiusAt(dpr);
    if (style.ringShadow > 0) {
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..color = tokens.checkRingShadow
          ..style = PaintingStyle.stroke
          ..strokeWidth = style.ringWidth
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            Shadow.convertRadiusToSigma(style.ringShadow),
          ),
      );
    }
    canvas.drawCircle(centre, radius, ring);
    if (frame.progress == 0) return;
    if (style.outlineWidth > 0 && frame.sweep > 0) {
      final colour = tokens.checkOutline;
      canvas.drawArc(
        Rect.fromCircle(center: centre, radius: style.outlineRadius),
        0,
        -2 * math.pi * frame.sweep,
        false,
        Paint()
          ..color = colour.withValues(alpha: colour.a * frame.sweep)
          ..style = PaintingStyle.stroke
          ..strokeWidth = style.outlineWidth,
      );
    }
    final fill = style.fillRadiusAt(dpr) * frame.fillScale;
    if (fill <= 0 || frame.hole >= 1) return;
    final colour = tokens.checkFill;
    final disc = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: centre, radius: fill));
    if (frame.hole > 0) {
      disc.addOval(Rect.fromCircle(center: centre, radius: fill * frame.hole));
    }
    canvas.drawPath(
      disc,
      Paint()..color = colour.withValues(alpha: colour.a * frame.fillOpacity),
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) =>
      old.frame != frame ||
      old.style != style ||
      old.tokens != tokens ||
      old.dpr != dpr;
}

/// The scale of a held check ([LibraryCheckStyle.pressScale]) around
/// [child].
class LibraryCheckPressScale extends StatefulWidget {
  /// Creates the scale.
  const LibraryCheckPressScale({
    required this.style,
    required this.child,
    super.key,
  });

  /// The scale and its times.
  final LibraryCheckStyle style;

  /// What scales; its box takes the press.
  final Widget child;

  @override
  State<LibraryCheckPressScale> createState() => _LibraryCheckPressScaleState();
}

class _LibraryCheckPressScaleState extends State<LibraryCheckPressScale> {
  bool _held = false;

  void _hold({required bool held}) {
    if (_held != held) setState(() => _held = held);
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    if (style.pressScale == 1) return widget.child;
    return Listener(
      onPointerDown: (_) => _hold(held: true),
      onPointerUp: (_) => _hold(held: false),
      onPointerCancel: (_) => _hold(held: false),
      child: AnimatedScale(
        scale: _held ? style.pressScale : 1,
        duration: _held ? style.pressIn : style.pressOut,
        curve: Curves.easeInOut,
        child: widget.child,
      ),
    );
  }
}
