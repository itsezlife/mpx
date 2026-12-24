import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/color/color_labels.dart';
import 'package:mpx_editor/src/color/color_painting.dart';
import 'package:mpx_editor/src/color/color_picker_controller.dart';
import 'package:mpx_editor/src/color/color_space.dart';
import 'package:mpx_editor/src/color/color_tokens.dart';
import 'package:mpx_editor/src/surface/editor_focus.dart';
import 'package:mpx_editor/src/surface/editor_press.dart';
import 'package:mpx_editor/src/surface/editor_sheet.dart';

/// How the user left the picker.
@immutable
sealed class ColorPick {
  const ColorPick();
}

/// With a colour, whichever way the sheet was closed.
final class ColorPick$Color extends ColorPick {
  /// Creates the outcome.
  const ColorPick$Color(this.color);

  /// The colour.
  final EditColor color;

  @override
  bool operator ==(Object other) =>
      other is ColorPick$Color && other.color == color;

  @override
  int get hashCode => color.hashCode;
}

/// To take one from the picture: the host shows an `Eyedropper` now.
final class ColorPick$Eyedropper extends ColorPick {
  /// Creates the outcome.
  const ColorPick$Eyedropper();
}

/// With the colour there was before: what was tried is given back.
final class ColorPick$Cancelled extends ColorPick {
  /// Creates the outcome.
  const ColorPick$Cancelled();
}

/// The full picker on the editor's sheet: a table, a map of all hues, and
/// sliders with numbers, one opacity under all three.
class ColorPickerSheet extends StatelessWidget {
  /// Creates the content of the sheet; [show] opens it.
  const ColorPickerSheet({
    required this.controller,
    required this.onDone,
    this.onEyedropper,
    this.onCancel,
    this.accent,
    this.tokens = const ColorTokens(),
    this.labels = const ColorLabels(),
    super.key,
  });

  /// Opens the picker on [color] and returns how the user left it; null when
  /// it did not open, over another sheet.
  ///
  /// [onChanged] hears every colour on the way. [hasEyedropper] is false
  /// where there is no still picture to take a colour from, a video.
  ///
  /// With [canCancel] there is a button to cancel, and any way out but the
  /// button that is done is [ColorPick$Cancelled]; the buttons are words then,
  /// done in the [accent]. Without it the last colour is taken whichever way
  /// the sheet is closed.
  static Future<ColorPick?> show(
    BuildContext context, {
    required EditColor color,
    ValueChanged<EditColor>? onChanged,
    bool hasEyedropper = true,
    bool canCancel = false,
    Color? accent,
    ColorPickerTab tab = ColorPickerTab.grid,
    ColorTokens tokens = const ColorTokens(),
    ColorLabels labels = const ColorLabels(),
  }) async {
    final controller = ColorPickerController(color, tab: tab);
    var last = color;
    void changed() {
      if (controller.value.color == last) return;
      last = controller.value.color;
      onChanged?.call(last);
    }

    controller.addListener(changed);
    var isShown = false;
    final pick = await EditorSheet.show<ColorPick>(
      context,
      barrierLabel: labels.close,
      tokens: tokens.sheet,
      builder: (context) {
        isShown = true;
        void leave(ColorPick pick) {
          // Once: a second tap would close what is behind the sheet.
          if (ModalRoute.of(context)?.isCurrent ?? false) {
            Navigator.of(context).pop(pick);
          }
        }

        return ColorPickerSheet(
          controller: controller,
          tokens: tokens,
          labels: labels,
          onDone: () => leave(ColorPick$Color(controller.value.color)),
          onEyedropper: hasEyedropper
              ? () => leave(const ColorPick$Eyedropper())
              : null,
          onCancel: canCancel ? () => leave(const ColorPick$Cancelled()) : null,
          accent: accent,
        );
      },
    );
    controller.removeListener(changed);
    return switch (pick) {
      _ when !isShown => null,
      null when canCancel => const ColorPick$Cancelled(),
      null => ColorPick$Color(controller.value.color),
      _ => pick,
    };
  }

  /// What is picked.
  final ColorPickerController controller;

  /// Called for the button that closes.
  final VoidCallback onDone;

  /// Called for the button that goes to the picture; null for no button.
  final VoidCallback? onEyedropper;

  /// Called for the button that gives the colour back; null for no button, and
  /// then the one that is done is a sign, not a word.
  final VoidCallback? onCancel;

  /// The colour of the word that is done; the look's `foreground` when null.
  final Color? accent;

  /// The look.
  final ColorTokens tokens;

  /// The words.
  final ColorLabels labels;

  // A pick closes the keyboard of the digits.
  void _letGo() => EditorFocus.letGo();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller,
    builder: (context, state, _) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: ColorGrid.columns / ColorGrid.rows,
            child: switch (state.tab) {
              ColorPickerTab.grid => _Field(
                label: labels.grid,
                value: labels.nameOf(state.color),
                painter: _GridPainter(state.color, tokens),
                onPicked: (place) {
                  _letGo();
                  controller.pickGrid(place);
                },
              ),
              ColorPickerTab.spectrum => _Field(
                label: labels.spectrum,
                value: labels.nameOf(state.color),
                painter: _SpectrumPainter(state, tokens),
                onPicked: (place) {
                  _letGo();
                  controller.pickSpectrum(place);
                },
              ),
              ColorPickerTab.sliders => _Sliders(
                controller: controller,
                state: state,
                tokens: tokens,
                labels: labels,
              ),
            },
          ),
          const SizedBox(height: 14),
          Text(
            labels.opacity,
            style: tokens.label.copyWith(color: tokens.dimmed),
          ),
          Row(
            children: [
              Expanded(
                child: _Track(
                  label: labels.opacity,
                  value: state.color.alpha / 255,
                  from: state.color.withAlpha(0),
                  to: state.color.opaque,
                  tokens: tokens,
                  onChanged: controller.setOpacity,
                ),
              ),
              SizedBox(
                width: 60,
                child: Text(
                  '${(state.color.alpha / 2.55).round()}%',
                  textAlign: TextAlign.end,
                  style: tokens.number.copyWith(color: tokens.foreground),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              SizedBox.square(
                dimension: 44,
                child: onEyedropper == null
                    ? null
                    : EditorPress(
                        label: labels.eyedropper,
                        onPressed: onEyedropper,
                        child: Icon(
                          Icons.colorize_rounded,
                          color: tokens.foreground,
                        ),
                      ),
              ),
              Expanded(
                child: _Tabs(
                  tab: state.tab,
                  tokens: tokens,
                  labels: labels,
                  onPicked: (tab) {
                    _letGo();
                    controller.setTab(tab);
                  },
                ),
              ),
              SizedBox.square(
                dimension: 44,
                child: onCancel != null
                    ? null
                    : EditorPress(
                        label: labels.done,
                        onPressed: onDone,
                        child: Icon(
                          Icons.check_rounded,
                          color: tokens.foreground,
                        ),
                      ),
              ),
            ],
          ),
          if (onCancel case final onCancel?) ...[
            const SizedBox(height: 4),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: 8,
              children: [
                _Word(labels.cancel, tokens: tokens, onPressed: onCancel),
                _Word(
                  labels.done,
                  tokens: tokens,
                  color: accent,
                  onPressed: onDone,
                ),
              ],
            ),
          ],
        ],
      ),
    ),
  );
}

class _Word extends StatelessWidget {
  const _Word(
    this.label, {
    required this.tokens,
    required this.onPressed,
    this.color,
  });

  final String label;
  final ColorTokens tokens;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: const BorderRadius.all(Radius.circular(8)),
    child: EditorPress(
      label: label,
      shape: const EditorPressShape.row(),
      onPressed: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Text(
          label,
          style: DefaultTextStyle.of(context).style
              .merge(tokens.button)
              .copyWith(color: color ?? tokens.foreground),
        ),
      ),
    ),
  );
}

class _Tabs extends StatelessWidget {
  const _Tabs({
    required this.tab,
    required this.tokens,
    required this.labels,
    required this.onPicked,
  });

  final ColorPickerTab tab;
  final ColorTokens tokens;
  final ColorLabels labels;
  final ValueChanged<ColorPickerTab> onPicked;

  @override
  Widget build(BuildContext context) => Container(
    // A finger's reach, about a bar of 32.
    height: 44,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          left: -2,
          right: -2,
          top: 6,
          bottom: 6,
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: ShapeDecoration(
              color: tokens.tabs,
              shape: const StadiumBorder(),
            ),
            child: AnimatedAlign(
              alignment: AlignmentDirectional(
                tab.index / (ColorPickerTab.values.length - 1) * 2 - 1,
                0,
              ),
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: FractionallySizedBox(
                widthFactor: 1 / ColorPickerTab.values.length,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: tokens.tab,
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
            ),
          ),
        ),
        Row(
          children: [
            for (final other in ColorPickerTab.values)
              Expanded(
                child: EditorPress(
                  label: _nameOf(other),
                  isSelected: other == tab,
                  shape: const EditorPressShape.word(),
                  onPressed: () => onPicked(other),
                  child: Center(
                    child: Text(
                      _nameOf(other),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tokens.label.copyWith(color: tokens.foreground),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );

  String _nameOf(ColorPickerTab tab) => switch (tab) {
    ColorPickerTab.grid => labels.grid,
    ColorPickerTab.spectrum => labels.spectrum,
    ColorPickerTab.sliders => labels.sliders,
  };
}

/// A place colours are taken from by touching it and moving over it.
class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.value,
    required this.painter,
    required this.onPicked,
  });

  final String label;
  final String value;
  final CustomPainter painter;

  /// Called with places 0 to 1 across and down.
  final ValueChanged<Offset> onPicked;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    value: value,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        void pick(Offset at) =>
            onPicked(Offset(at.dx / size.width, at.dy / size.height));
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapUp: (details) => pick(details.localPosition),
          onPanDown: (details) => pick(details.localPosition),
          onPanUpdate: (details) => pick(details.localPosition),
          child: CustomPaint(size: size, painter: painter),
        );
      },
    ),
  );
}

class _GridPainter extends CustomPainter {
  _GridPainter(this.color, this.tokens);

  static const Radius _radius = Radius.circular(10);
  static const double _markWidth = 3;

  final EditColor color;
  final ColorTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = Size(
      size.width / ColorGrid.columns,
      size.height / ColorGrid.rows,
    );
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(Offset.zero & size, _radius));
    final fill = Paint()..isAntiAlias = false;
    for (var row = 0; row < ColorGrid.rows; row++) {
      for (var column = 0; column < ColorGrid.columns; column++) {
        canvas.drawRect(
          _rect(cell, row, column),
          fill..color = Color(ColorGrid.colorAt(row, column).argb),
        );
      }
    }
    canvas.restore();
    final chosen = ColorGrid.cellOf(color);
    if (chosen == null) return;
    final (:row, :column) = chosen;
    Radius corner({required bool isOuter}) =>
        isOuter ? _radius : const Radius.circular(1);
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        _rect(cell, row, column).deflate(_markWidth / 2),
        topLeft: corner(isOuter: row == 0 && column == 0),
        topRight: corner(isOuter: row == 0 && column == ColorGrid.columns - 1),
        bottomLeft: corner(isOuter: row == ColorGrid.rows - 1 && column == 0),
        bottomRight: corner(
          isOuter: row == ColorGrid.rows - 1 && column == ColorGrid.columns - 1,
        ),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _markWidth
        ..color = ColorPainting.markOver(color.opaque, tokens),
    );
  }

  static Rect _rect(Size cell, int row, int column) =>
      Offset(column * cell.width, row * cell.height) & cell;

  @override
  bool shouldRepaint(_GridPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.tokens != tokens;
}

class _SpectrumPainter extends CustomPainter {
  _SpectrumPainter(this.state, this.tokens);

  final ColorPickerState state;
  final ColorTokens tokens;

  static const Color _white = Color(0xFFFFFFFF);
  static const Color _black = Color(0xFF000000);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    void draw(Gradient gradient) =>
        canvas.drawRect(rect, Paint()..shader = gradient.createShader(rect));
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(rect, const Radius.circular(10)));
    draw(
      const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFFFF0000),
          Color(0xFFFFFF00),
          Color(0xFF00FF00),
          Color(0xFF00FFFF),
          Color(0xFF0000FF),
          Color(0xFFFF00FF),
          Color(0xFFFF0000),
        ],
      ),
    );
    draw(
      LinearGradient(
        colors: [
          _white,
          _white.withValues(alpha: 0),
          _black.withValues(alpha: 0),
          _black,
        ],
        stops: const [0, ColorSpectrum.fade, 1 - ColorSpectrum.fade, 1],
      ),
    );
    canvas.restore();
    final spot = state.spot;
    _Knob.paint(
      canvas,
      Offset(spot.dx * size.width, spot.dy * size.height),
      state.color.opaque,
    );
  }

  @override
  bool shouldRepaint(_SpectrumPainter oldDelegate) =>
      oldDelegate.state != state || oldDelegate.tokens != tokens;
}

/// A disc of a colour in a white ring with a shadow.
abstract final class _Knob {
  static const double radius = 13;

  static void paint(Canvas canvas, Offset center, EditColor color) => canvas
    ..drawShadow(
      Path()..addOval(Rect.fromCircle(center: center, radius: radius)),
      const Color(0xFF000000),
      2,
      false,
    )
    ..drawCircle(center, radius, Paint()..color = const Color(0xFFFFFFFF))
    ..drawCircle(center, radius - 3, Paint()..color = Color(color.argb));
}

/// A slider over the colours it goes through.
class _Track extends StatelessWidget {
  const _Track({
    required this.label,
    required this.value,
    required this.from,
    required this.to,
    required this.tokens,
    required this.onChanged,
  });

  final String label;

  /// 0 to 1.
  final double value;
  final EditColor from;
  final EditColor to;
  final ColorTokens tokens;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    String percent(double value) => '${(value * 100).round()}%';
    final up = math.min<double>(1, value + 0.05);
    final down = math.max<double>(0, value - 0.05);
    return Semantics(
      slider: true,
      label: label,
      value: percent(value),
      increasedValue: percent(up),
      decreasedValue: percent(down),
      onIncrease: () => onChanged(up),
      onDecrease: () => onChanged(down),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final isRtl = Directionality.of(context) == TextDirection.rtl;
          void slide(double dx) {
            final part = ((dx - _Knob.radius) / (width - _Knob.radius * 2))
                .clamp(0.0, 1.0);
            onChanged(isRtl ? 1 - part : part);
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapUp: (details) => slide(details.localPosition.dx),
            onHorizontalDragDown: (details) => slide(details.localPosition.dx),
            onHorizontalDragUpdate: (details) =>
                slide(details.localPosition.dx),
            child: CustomPaint(
              size: Size(width, 40),
              painter: _TrackPainter(
                value: isRtl ? 1 - value : value,
                from: isRtl ? to : from,
                to: isRtl ? from : to,
                tokens: tokens,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TrackPainter extends CustomPainter {
  _TrackPainter({
    required this.value,
    required this.from,
    required this.to,
    required this.tokens,
  });

  static const double _height = 12;

  final double value;
  final EditColor from;
  final EditColor to;
  final ColorTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final bar = Rect.fromLTWH(
      0,
      (size.height - _height) / 2,
      size.width,
      _height,
    );
    canvas
      ..save()
      ..clipRRect(
        RRect.fromRectAndRadius(bar, const Radius.circular(_height / 2)),
      );
    if (from.alpha < 255 || to.alpha < 255) {
      ColorPainting.checker(canvas, bar, tokens, side: _height / 2);
    }
    canvas
      ..drawRect(
        bar,
        Paint()
          ..shader = LinearGradient(
            colors: [Color(from.argb), Color(to.argb)],
          ).createShader(bar.deflate(_Knob.radius)),
      )
      ..restore();
    _Knob.paint(
      canvas,
      Offset(
        _Knob.radius + value * (size.width - _Knob.radius * 2),
        size.height / 2,
      ),
      EditColor(
        Color.lerp(Color(from.argb), Color(to.argb), value)!.toARGB32(),
      ).opaque,
    );
  }

  @override
  bool shouldRepaint(_TrackPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.from != from ||
      oldDelegate.to != to ||
      oldDelegate.tokens != tokens;
}

class _Sliders extends StatelessWidget {
  const _Sliders({
    required this.controller,
    required this.state,
    required this.tokens,
    required this.labels,
  });

  final ColorPickerController controller;
  final ColorPickerState state;
  final ColorTokens tokens;
  final ColorLabels labels;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final channel in ColorChannel.values) _channel(channel),
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Flexible(
            child: Text(
              labels.hex,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tokens.label.copyWith(color: tokens.dimmed),
            ),
          ),
          const SizedBox(width: 8),
          _Entry(
            label: labels.hex,
            text: state.hex,
            width: 100,
            tokens: tokens,
            formatters: [
              FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')),
              LengthLimitingTextInputFormatter(8),
            ],
            onChanged: controller.setHex,
          ),
        ],
      ),
    ],
  );

  Widget _channel(ColorChannel channel) {
    final color = state.color.opaque;
    final level = channel.of(color);
    final name = switch (channel) {
      ColorChannel.red => labels.red,
      ColorChannel.green => labels.green,
      ColorChannel.blue => labels.blue,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(name, style: tokens.label.copyWith(color: tokens.dimmed)),
        Row(
          children: [
            Expanded(
              child: _Track(
                label: name,
                value: level / 255,
                from: channel.set(color, 0),
                to: channel.set(color, 255),
                tokens: tokens,
                onChanged: (value) =>
                    controller.setChannel(channel, (value * 255).round()),
              ),
            ),
            const SizedBox(width: 12),
            _Entry(
              label: name,
              text: '$level',
              width: 60,
              tokens: tokens,
              keyboard: TextInputType.number,
              formatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(3),
              ],
              onChanged: (text) {
                final level = int.tryParse(text);
                if (level != null) controller.setChannel(channel, level);
              },
            ),
          ],
        ),
      ],
    );
  }
}

/// A field for a number or digits. While it is typed in it keeps what was
/// typed; else it shows [text].
class _Entry extends StatefulWidget {
  const _Entry({
    required this.label,
    required this.text,
    required this.width,
    required this.tokens,
    required this.formatters,
    required this.onChanged,
    this.keyboard,
  });

  final String label;
  final String text;
  final double width;
  final ColorTokens tokens;
  final List<TextInputFormatter> formatters;
  final ValueChanged<String> onChanged;
  final TextInputType? keyboard;

  @override
  State<_Entry> createState() => _EntryState();
}

class _EntryState extends State<_Entry> {
  late final TextEditingController _text = TextEditingController(
    text: widget.text,
  );
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_show);
  }

  @override
  void didUpdateWidget(_Entry oldWidget) {
    super.didUpdateWidget(oldWidget);
    // After the build: the field listens to its text.
    WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _show() {
    if (!mounted || _focus.hasFocus || _text.text == widget.text) return;
    _text.text = widget.text;
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    // Above and below the field, for a finger.
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onTap: _focus.requestFocus,
    child: Container(
      width: widget.width,
      height: 44,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Semantics(
        label: widget.label,
        child: TextField(
          controller: _text,
          focusNode: _focus,
          onChanged: widget.onChanged,
          keyboardType: widget.keyboard,
          inputFormatters: widget.formatters,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.done,
          autocorrect: false,
          enableSuggestions: false,
          maxLines: 1,
          textAlign: TextAlign.center,
          textAlignVertical: TextAlignVertical.center,
          cursorColor: widget.tokens.foreground,
          style: DefaultTextStyle.of(context).style
              .merge(widget.tokens.number)
              .copyWith(color: widget.tokens.foreground),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: widget.tokens.field,
            contentPadding: const EdgeInsets.symmetric(vertical: 9),
            border: const OutlineInputBorder(
              borderSide: BorderSide.none,
              borderRadius: BorderRadius.all(Radius.circular(8)),
            ),
          ),
        ),
      ),
    ),
  );
}
