import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/library/library_grid_policy.dart';
import 'package:mpx_ui/src/library/library_grid_tokens.dart';
import 'package:mpx_ui/src/library/library_picker_status.dart';
import 'package:mpx_ui/src/press/mpx_press.dart';

/// The library picker's own drawing of a [LibraryPickerStatus].
///
/// It scrolls on [controller] even when it fits, so a sheet that moves with
/// its scrollable moves with it as with the grid, and its content stands
/// centred between [chrome] and the bottom padding.
class LibraryPickerStatusView extends StatelessWidget {
  /// Creates the view of [status].
  const LibraryPickerStatusView({
    required this.status,
    required this.labels,
    required this.policy,
    required this.tokens,
    this.notAllowedText,
    this.press,
    this.controller,
    this.physics,
    this.chrome = EdgeInsets.zero,
    super.key,
  });

  /// The state drawn.
  final LibraryPickerStatus status;

  /// The words.
  final LibraryPickerLabels labels;

  /// The words of [LibraryPickerNotAllowed].
  final String? notAllowedText;

  /// The denied state's platform form.
  final LibraryGridPolicy policy;

  /// Colours and text styles.
  final LibraryGridTokens tokens;

  /// The buttons' press feedback; null for the stock highlight.
  final MpxPressBuilder? press;

  /// The host's scroll controller, as the grid takes it.
  final ScrollController? controller;

  /// The scroll physics, as the grid takes them; made always scrollable.
  final ScrollPhysics? physics;

  /// The host's chrome over the view's edges.
  final EdgeInsets chrome;

  @override
  Widget build(BuildContext context) => switch (status) {
    LibraryPickerNotAllowed() => _view(context, _message(notAllowedText ?? '')),
    LibraryPickerUndetermined() ||
    LibraryPickerLoading() => _view(context, _Spinner(tokens.accent)),
    LibraryPickerRestricted(:final ask) => switch (policy.accessStep(
      status.access,
    )) {
      LibraryAccessStep.none => _view(context, _message(labels.restricted)),
      LibraryAccessStep.prompt || LibraryAccessStep.settings => _view(
        context,
        _titled(
          title: labels.deniedTitle,
          text: _message(labels.restricted),
          buttons: [
            _button(
              const ValueKey('mpx-restricted-settings'),
              labels.openSettings,
              () => unawaited(ask()),
            ),
          ],
        ),
      ),
    },
    LibraryPickerEmpty(:final banners) => _view(
      context,
      _message(labels.empty),
      leading: banners,
    ),
    LibraryPickerFailed(:final retry) => _view(
      context,
      _titled(
        text: _message(labels.failed),
        buttons: [
          _button(
            const ValueKey('mpx-failed-retry'),
            labels.retry,
            () => unawaited(retry()),
          ),
        ],
      ),
    ),
    LibraryPickerDenied(:final ask, :final onCamera) =>
      policy.repeatsPrompt
          ? _view(
              context,
              _titled(
                title: labels.deniedTitle,
                text: _message(labels.deniedText),
                buttons: [
                  if (onCamera case final open?)
                    _button(
                      const ValueKey('mpx-denied-camera'),
                      labels.camera,
                      open,
                    ),
                  _button(
                    const ValueKey('mpx-denied-access'),
                    labels.allowAccess,
                    () => unawaited(ask()),
                  ),
                ],
              ),
            )
          : _view(
              context,
              _titled(
                title: labels.deniedTitle,
                text: _message(labels.deniedText),
                buttons: [
                  _button(
                    const ValueKey('mpx-denied-settings'),
                    labels.openSettings,
                    () => unawaited(ask()),
                  ),
                ],
              ),
              leading: switch (onCamera) {
                final open? => _cameraTile(context, open),
                null => null,
              },
            ),
  };

  Widget _view(BuildContext context, Widget child, {Widget? leading}) =>
      ColoredBox(
        color: tokens.background,
        child: CustomScrollView(
          controller: controller,
          physics: AlwaysScrollableScrollPhysics(parent: physics),
          slivers: [
            SliverPadding(padding: EdgeInsets.only(top: chrome.top)),
            if (leading != null) SliverToBoxAdapter(child: leading),
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  24,
                  24,
                  24,
                  24 + chrome.bottom + MediaQuery.paddingOf(context).bottom,
                ),
                child: Center(child: child),
              ),
            ),
          ],
        ),
      );

  Widget _message(String text) =>
      Text(text, style: tokens.secondaryText, textAlign: TextAlign.center);

  Widget _titled({
    required Widget text,
    required List<Widget> buttons,
    String? title,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (title != null) ...[
        Text(title, style: tokens.title, textAlign: TextAlign.center),
        const SizedBox(height: 8),
      ],
      text,
      const SizedBox(height: 16),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 12,
        runSpacing: 12,
        children: buttons,
      ),
    ],
  );

  Widget _button(Key key, String label, VoidCallback onTap) => _Pressable(
    key: key,
    label: label,
    onTap: onTap,
    fill: tokens.accent,
    pressed: tokens.pressed,
    radius: BorderRadius.circular(8),
    press: press,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      child: Text(label, style: tokens.buttonText ?? tokens.text),
    ),
  );

  Widget _cameraTile(BuildContext context, VoidCallback open) => Align(
    alignment: AlignmentDirectional.topStart,
    child: Padding(
      padding: const EdgeInsets.all(1),
      child: _Pressable(
        key: const ValueKey('mpx-denied-camera-tile'),
        label: labels.camera,
        onTap: open,
        fill: tokens.cameraSlotBackground,
        pressed: tokens.pressed,
        press: press,
        child: SizedBox.square(
          dimension: 120,
          child: Center(
            child: Text(
              labels.camera,
              // Over the camera's fill, which is dark in a light host too.
              style: tokens.text.copyWith(color: tokens.badgeForeground),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A filled button of the picker's own states, with [press] feedback over the
/// fill.
class _Pressable extends StatelessWidget {
  const _Pressable({
    required this.label,
    required this.onTap,
    required this.fill,
    required this.pressed,
    required this.child,
    this.radius = BorderRadius.zero,
    this.press,
    super.key,
  });

  final String label;
  final VoidCallback onTap;
  final Color fill;
  final Color pressed;
  final BorderRadius radius;
  final MpxPressBuilder? press;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    onTap: onTap,
    child: ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(color: fill, borderRadius: radius),
        child: (press ?? MpxPress.highlight)(
          context,
          MpxPress(onTap: onTap, color: pressed, radius: radius, child: child),
        ),
      ),
    ),
  );
}

class _Spinner extends StatefulWidget {
  const _Spinner(this.color);

  final Color color;

  @override
  State<_Spinner> createState() => _SpinnerState();
}

class _SpinnerState extends State<_Spinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(
    key: const ValueKey('mpx-picker-loading'),
    turns: _turn,
    child: CustomPaint(
      size: const Size.square(28),
      painter: _Arc(widget.color),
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
