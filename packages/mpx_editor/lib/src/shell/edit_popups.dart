import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Builds a popup over the whole surface; it places itself. [close] ends it
/// with an answer, or with none.
typedef EditPopupBuilder<T> =
    Widget Function(BuildContext context, void Function([T? answer]) close);

/// What dropping an edit would lose.
enum EditDiscardReason {
  /// What was done in the tool the user leaves.
  tool,

  /// The whole edit.
  edit,
}

/// What is up over the surface, one at a time: a prompt, a menu, a sheet.
///
/// They lie on the surface's own host, over its bars and its notices, inside
/// its text root. While one is up nothing under it is touched, focused or
/// commanded, and the keyboard is closed; it is not given back. Only what goes
/// on with typing, a text's colour, leaves the keyboard as it is.
final class EditPopups implements ValueListenable<EditPopup?> {
  final ValueNotifier<EditPopup?> _popup = ValueNotifier(null);
  bool _isDisposed = false;

  /// The one that is up.
  @override
  EditPopup? get value => _popup.value;

  /// Shows what [builder] builds until it closes itself, or the user taps
  /// beside it or goes back ([isDismissible]). Completes with its answer; null
  /// without one, and at once when another one is up.
  ///
  /// [barrier] lies under it and over the surface. [keepsKeyboard] leaves
  /// what is typed into its focus, for a popup that changes the text.
  Future<T?> show<T extends Object>(
    EditPopupBuilder<T> builder, {
    bool isDismissible = true,
    bool keepsKeyboard = false,
    Color barrier = const Color(0x00000000),
  }) => _open(
    (finish) => EditPopup$Built._(
      (context) => builder(context, ([answer]) => finish(answer)),
      close: () => finish(null),
      isDismissible: isDismissible,
      keepsKeyboard: keepsKeyboard,
      barrier: barrier,
    ),
  );

  /// Asks in the skin's words whether to drop what [reason] says. False when
  /// the user stays, and when another popup is up.
  Future<bool> askDiscard(EditDiscardReason reason) async =>
      await _open<bool>(
        (finish) => EditPopup$Discard._(
          reason,
          answer: ({required proceeds}) => finish(proceeds),
          close: () => finish(null),
        ),
      ) ??
      false;

  Future<T?> _open<T extends Object>(
    EditPopup Function(void Function(T? answer) finish) make,
  ) {
    if (_isDisposed || value != null) return Future.value();
    final answered = Completer<T?>();
    late final EditPopup popup;
    popup = make((answer) {
      if (answered.isCompleted) return;
      if (!_isDisposed && identical(value, popup)) _popup.value = null;
      answered.complete(answer);
    });
    _popup.value = popup;
    return answered.future;
  }

  /// Takes the popup away without an answer. Returns whether one was up.
  bool close() {
    final popup = value;
    popup?.close();
    return popup != null;
  }

  @override
  void addListener(VoidCallback listener) => _popup.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => _popup.removeListener(listener);

  /// Closes what is up, and shows nothing more.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    final popup = value;
    _popup.dispose();
    // After the last word to listeners: whoever waits gets no answer.
    popup?.close();
  }
}

/// One popup.
sealed class EditPopup {
  const EditPopup({
    required this.close,
    required this.isDismissible,
    this.keepsKeyboard = false,
  });

  /// Takes it away without an answer.
  final VoidCallback close;

  /// Whether a tap beside it takes it away.
  final bool isDismissible;

  /// Whether what has the focus under it keeps it.
  final bool keepsKeyboard;
}

/// What [EditPopups.show] put up.
final class EditPopup$Built extends EditPopup {
  const EditPopup$Built._(
    this.builder, {
    required super.close,
    required super.isDismissible,
    required super.keepsKeyboard,
    required this.barrier,
  });

  /// Builds it.
  final WidgetBuilder builder;

  /// What lies under it.
  final Color barrier;
}

/// The question whether to drop changes; the skin has its look.
final class EditPopup$Discard extends EditPopup {
  const EditPopup$Discard._(
    this.reason, {
    required this.answer,
    required super.close,
  }) : super(isDismissible: true);

  /// What would be lost.
  final EditDiscardReason reason;

  /// Answers it. The first answer counts.
  final void Function({required bool proceeds}) answer;
}
