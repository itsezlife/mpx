import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/src/entities/entities.dart';
import 'package:mpx_editor/src/shell/shell.dart';

/// A panel in the keyboard's place that opens and closes at once.
///
/// While the keyboard comes back it keeps its height until [keyboardIsUp].
/// A tap on it puts [content] into the text.
final class FakeEditTextPanel implements EditTextPanel {
  /// Creates the panel, [height] high.
  FakeEditTextPanel({
    this.height = 300,
    this.content = const HostContentKey('emoji'),
  });

  /// Its height while it is open.
  final double height;

  /// What a tap puts in.
  final HostContentKey content;

  final ValueNotifier<bool> _isOpen = ValueNotifier(false);
  final ValueNotifier<double> _extent = ValueNotifier(0);

  /// Every command it got, in order.
  final List<String> calls = [];

  /// The button of the last opening.
  Rect? anchor;

  /// The texts it was last opened for.
  EntitiesController? text;

  @override
  ValueListenable<bool> get isOpen => _isOpen;

  @override
  ValueListenable<double> get extent => _extent;

  @override
  void open(EntitiesController text, {Rect? anchor}) {
    calls.add('open');
    this
      ..text = text
      ..anchor = anchor;
    _extent.value = height;
    _isOpen.value = true;
    text.hideKeyboard();
  }

  @override
  void close({required bool toKeyboard}) {
    calls.add(toKeyboard ? 'to keyboard' : 'close');
    _isOpen.value = false;
    if (!toKeyboard) _extent.value = 0;
  }

  /// The keyboard has taken its place.
  void keyboardIsUp() => _extent.value = 0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _extent,
    builder: (context, _) => Align(
      alignment: Alignment.bottomCenter,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => text?.insert('\u{1F986}', picture: content),
        child: SizedBox(height: _extent.value, width: double.infinity),
      ),
    ),
  );

  /// Lets it go.
  void dispose() {
    _isOpen.dispose();
    _extent.dispose();
  }
}
