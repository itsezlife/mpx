import 'package:flutter/material.dart';
import 'package:mpx_editor/src/surface/editor_focus.dart';
import 'package:mpx_editor/src/surface/editor_press_tokens.dart';
import 'package:mpx_editor/src/text/editor_text_root.dart';

/// Where an [EditorSheet] stands and how it comes.
enum EditorSheetForm {
  /// It slides up from the bottom, and can be pulled down.
  sheet,

  /// It fades in, in the middle.
  box,
}

/// The look and the motion of an [EditorSheet].
@immutable
final class EditorSheetTokens {
  /// Creates tokens; the defaults are the preset look.
  const EditorSheetTokens({
    this.form = EditorSheetForm.sheet,
    this.fill = const Color(0xFF252525),
    this.handle = const Color(0xFF5B5B5B),
    this.barrier = const Color(0x4D000000),
    this.radius = 14,
    this.maxWidth = 440,
    this.duration = const Duration(milliseconds: 250),
    this.curve = Curves.easeOutCubic,
  });

  /// The look in a window: a box that fades.
  static const EditorSheetTokens $Desktop = EditorSheetTokens(
    form: EditorSheetForm.box,
    barrier: Color(0x7F000000),
    radius: 8,
    duration: Duration(milliseconds: 200),
    curve: Curves.linear,
  );

  /// Where it stands.
  final EditorSheetForm form;

  /// Behind the content.
  final Color fill;

  /// The bar on top, which says that the sheet can be pulled down.
  final Color handle;

  /// Over what is behind the sheet. Light: the picture is what is changed.
  final Color barrier;

  /// The radius of the upper corners, and of all of a box's.
  final double radius;

  /// The widest the sheet gets; it stands in the middle of a wider surface.
  final double maxWidth;

  /// How long it takes to come and to go.
  final Duration duration;

  /// How it does.
  final Curve curve;

  /// These tokens with the given fields replaced.
  EditorSheetTokens copyWith({
    EditorSheetForm? form,
    Color? fill,
    Color? handle,
    Color? barrier,
    double? radius,
    double? maxWidth,
    Duration? duration,
    Curve? curve,
  }) => EditorSheetTokens(
    form: form ?? this.form,
    fill: fill ?? this.fill,
    handle: handle ?? this.handle,
    barrier: barrier ?? this.barrier,
    radius: radius ?? this.radius,
    maxWidth: maxWidth ?? this.maxWidth,
    duration: duration ?? this.duration,
    curve: curve ?? this.curve,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorSheetTokens &&
      other.form == form &&
      other.fill == fill &&
      other.handle == handle &&
      other.barrier == barrier &&
      other.radius == radius &&
      other.maxWidth == maxWidth &&
      other.duration == duration &&
      other.curve == curve;

  @override
  int get hashCode => Object.hash(
    form,
    fill,
    handle,
    barrier,
    radius,
    maxWidth,
    duration,
    curve,
  );
}

/// The one sheet of the editor: it comes up from the bottom, and goes when it
/// is pulled down, when what is behind it is tapped, or on back. As a box
/// ([EditorSheetForm.box]) it fades in the middle.
///
/// It keeps clear of the keyboard, and its text starts from the text root of
/// who opened it. Opening it closes the keyboard; closing it does not bring
/// the keyboard back.
abstract final class EditorSheet {
  /// Opens a sheet over the route of [context], and returns what it was
  /// closed with, or null.
  ///
  /// [barrierLabel] is what screen readers call the way out. Asked for while
  /// another route is over that of [context] nothing opens: a burst of taps
  /// is one sheet.
  static Future<T?> show<T>(
    BuildContext context, {
    required String barrierLabel,
    required WidgetBuilder builder,
    EditorSheetTokens tokens = const EditorSheetTokens(),
  }) {
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return Future.value();
    // Not only lets go of the focus: the route must not give it back.
    EditorFocus.letGo();
    return Navigator.of(context).push(
      _SheetRoute<T>(
        builder: builder,
        tokens: tokens,
        // The route is not under the opener's scope.
        press: EditorPressScope.of(context),
        style: EditorTextRoot.styleOf(context),
        barrierLabel: barrierLabel,
        isStill: MediaQuery.maybeDisableAnimationsOf(context) ?? false,
      ),
    );
  }
}

final class _SheetRoute<T> extends PopupRoute<T> {
  _SheetRoute({
    required this.builder,
    required this.tokens,
    required this.press,
    required this.style,
    required this.barrierLabel,
    required this.isStill,
  });

  final WidgetBuilder builder;
  final EditorSheetTokens tokens;
  final EditorPressTokens press;
  final TextStyle style;
  final bool isStill;
  bool _isPulled = false;

  @override
  final String barrierLabel;

  @override
  Color get barrierColor => tokens.barrier;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => isStill ? Duration.zero : tokens.duration;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => EditorTextRoot.over(
    style,
    _Sheet(
      tokens: tokens,
      controller: controller!,
      onPulled: () => _isPulled = true,
      onClosed: () {
        if (isCurrent) navigator!.pop();
      },
      child: EditorPressScope(
        tokens: press,
        child: Builder(builder: builder),
      ),
    ),
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Under a finger the sheet is where the finger is, and goes on from there.
    final position = _isPulled
        ? animation
        : animation.drive(CurveTween(curve: tokens.curve));
    if (tokens.form == EditorSheetForm.box) {
      return Center(
        child: FadeTransition(opacity: position, child: child),
      );
    }
    return Align(
      alignment: Alignment.bottomCenter,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 1),
          end: Offset.zero,
        ).animate(position),
        child: child,
      ),
    );
  }
}

class _Sheet extends StatefulWidget {
  const _Sheet({
    required this.tokens,
    required this.controller,
    required this.onPulled,
    required this.onClosed,
    required this.child,
  });

  final EditorSheetTokens tokens;
  final AnimationController controller;
  final VoidCallback onPulled;
  final VoidCallback onClosed;
  final Widget child;

  @override
  State<_Sheet> createState() => _SheetState();
}

class _SheetState extends State<_Sheet> {
  // A pull this fast closes, in logical pixels a second, and so does one past
  // this part of the sheet.
  static const double _flingSpeed = 700;
  static const double _closesPast = 0.4;

  final GlobalKey _content = GlobalKey();

  bool _isPulled = false;

  void _pull(DragUpdateDetails details) {
    // Not while it still comes or goes by itself.
    if (!_isPulled && !widget.controller.isCompleted) return;
    final height = _content.currentContext?.size?.height ?? 0;
    if (height <= 0) return;
    _isPulled = true;
    widget
      ..onPulled()
      ..controller.value -= details.primaryDelta! / height;
  }

  void _letGo(DragEndDetails details) {
    if (!_isPulled) return;
    _isPulled = false;
    final speed = details.primaryVelocity ?? 0;
    if (speed > _flingSpeed ||
        speed > -_flingSpeed && widget.controller.value < 1 - _closesPast) {
      widget.onClosed();
    } else {
      widget.controller.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final media = MediaQuery.of(context);
    final isBox = tokens.form == EditorSheetForm.box;
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: ConstrainedBox(
        key: _content,
        constraints: BoxConstraints(maxWidth: tokens.maxWidth),
        child: Material(
          color: tokens.fill,
          clipBehavior: Clip.antiAlias,
          textStyle: DefaultTextStyle.of(context).style,
          borderRadius: isBox
              ? BorderRadius.circular(tokens.radius)
              : BorderRadius.vertical(top: Radius.circular(tokens.radius)),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isBox)
                    const SizedBox(height: 16)
                  else
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragUpdate: _pull,
                      onVerticalDragEnd: _letGo,
                      child: SizedBox(
                        height: 24,
                        width: double.infinity,
                        child: Center(
                          child: DecoratedBox(
                            decoration: ShapeDecoration(
                              color: tokens.handle,
                              shape: const StadiumBorder(),
                            ),
                            child: const SizedBox(width: 36, height: 4),
                          ),
                        ),
                      ),
                    ),
                  widget.child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
