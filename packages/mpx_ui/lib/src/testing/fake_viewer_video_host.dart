import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/viewer/gallery_source.dart';
import 'package:mpx_ui/src/viewer/viewer_video_host.dart';

/// A [ViewerVideoHost] whose answers are set by a test: the same for every
/// item, and none of them the host's until it is told so.
final class FakeViewerVideoHost extends ChangeNotifier
    implements ViewerVideoHost {
  bool _usesEffects = false;
  bool _leads = false;
  bool _hasTimeline = false;
  bool _hidesPlay = false;
  bool _isHeldPlaying = false;
  WidgetBuilder? _picture;

  /// Whether [back] takes it.
  bool takesBack = false;

  /// How often [back] was asked.
  int backs = 0;

  /// Changes the answers that are given, and tells it.
  void answer({
    bool? usesEffects,
    bool? leads,
    bool? hasTimeline,
    bool? hidesPlay,
    bool? isHeldPlaying,
  }) {
    _usesEffects = usesEffects ?? _usesEffects;
    _leads = leads ?? _leads;
    _hasTimeline = hasTimeline ?? _hasTimeline;
    _hidesPlay = hidesPlay ?? _hidesPlay;
    _isHeldPlaying = isHeldPlaying ?? _isHeldPlaying;
    notifyListeners();
  }

  /// Shows [picture] over the video; null for the player's own.
  void showPicture(WidgetBuilder? picture) {
    _picture = picture;
    notifyListeners();
  }

  @override
  Listenable get changes => this;

  @override
  bool usesEffects(GalleryItem item) => _usesEffects;

  @override
  bool leads(GalleryItem item) => _leads;

  @override
  bool hasTimeline(GalleryItem item) => _hasTimeline;

  @override
  bool hidesPlay(GalleryItem item) => _hidesPlay;

  @override
  bool isHeldPlaying(GalleryItem item) => _isHeldPlaying;

  @override
  Widget? buildPicture(BuildContext context, GalleryItem item) =>
      _picture?.call(context);

  @override
  bool back() {
    backs++;
    return takesBack;
  }
}
