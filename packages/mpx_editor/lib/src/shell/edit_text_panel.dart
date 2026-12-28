import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_editor/src/entities/entities.dart';

/// The host's panel for the text that is typed: its emoji. It is in the place
/// of the on-screen keyboard where there is one, and may float where there is
/// none.
///
/// The surface opens and closes it (`EditSurfaceController.toggleTextPanel`),
/// lies it under its popups and lifts its controls by its [extent]. The panel
/// puts pictures in with `EntitiesController.insert` and takes characters away
/// with `deleteBack`; its host makes it and disposes it, after the surface.
abstract interface class EditTextPanel {
  /// Whether it is open, or on its way there. False as soon as it is closed.
  ValueListenable<bool> get isOpen;

  /// How much of the surface's bottom it takes at the moment, in logical
  /// pixels: 0 for one that floats.
  ///
  /// The surface keeps clear of this or of the keyboard, whichever is higher.
  /// So for a way without a jump it is there in full before the keyboard goes,
  /// and until the keyboard is back.
  ValueListenable<double> get extent;

  /// Opens it for the text under edit in [text]. One that needs the keyboard's
  /// place puts that away with [EntitiesController.hideKeyboard]; the text
  /// keeps its caret.
  ///
  /// [anchor] is the button that was pressed, on the screen; null when it was
  /// no button.
  void open(EntitiesController text, {Rect? anchor});

  /// Closes it. With [toKeyboard] the keyboard is coming in its place, and it
  /// keeps the [extent] until that is there; the surface has asked for it.
  /// Without, nothing takes its place.
  void close({required bool toKeyboard});

  /// Builds it, as large as the surface: it places itself, and lets through
  /// what is beside it. Built all the time, also while it is closed.
  Widget build(BuildContext context);
}
