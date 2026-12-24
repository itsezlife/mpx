import 'package:flutter/widgets.dart';

/// Says how much of an edit surface below is there while it opens and closes,
/// where its backdrop comes otherwise than the rest: the surface fades the
/// picture and the bars, and `EditSkin.buildBackdrop` does the backdrop.
///
/// For the `EditSkin.buildOpening` of a skin with a backdrop that reads what
/// is behind it, which a fade around both would keep from it.
class EditOpening extends InheritedWidget {
  /// Gives [share] to the surface in [child].
  const EditOpening({required this.share, required super.child, super.key});

  /// 0 for gone, 1 for there.
  final Animation<double> share;

  /// The share at [context]; null where the surface comes and goes as a
  /// whole.
  static Animation<double>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EditOpening>()?.share;

  @override
  bool updateShouldNotify(EditOpening oldWidget) => oldWidget.share != share;
}
