import 'package:flutter/foundation.dart';
import 'package:mpx_capture/src/round/round_preview_pictures.dart';
import 'package:mpx_core/mpx_core.dart';

/// [RoundPreviewPictures] without a player: a test shows a frame with
/// [FakeRoundPreviewPicture.show].
final class FakeRoundPreviewPictures implements RoundPreviewPictures {
  /// Every picture opened, oldest first.
  final List<FakeRoundPreviewPicture> opened = [];

  /// The latest picture.
  FakeRoundPreviewPicture get last => opened.last;

  @override
  FakeRoundPreviewPicture open(RecordedTake take) {
    final picture = FakeRoundPreviewPicture._(take);
    opened.add(picture);
    return picture;
  }
}

/// A picture of [FakeRoundPreviewPictures].
final class FakeRoundPreviewPicture implements RoundPreviewPicture {
  FakeRoundPreviewPicture._(this.take);

  /// Whose picture it is.
  final RecordedTake take;

  final ValueNotifier<RecordPicture?> _picture = ValueNotifier(null);

  /// Whether it was given up.
  bool isClosed = false;

  @override
  ValueListenable<RecordPicture?> get picture => _picture;

  /// Gives it [picture]. Ignored once closed.
  void show(RecordPicture? picture) {
    if (!isClosed) _picture.value = picture;
  }

  @override
  void close() => isClosed = true;
}
