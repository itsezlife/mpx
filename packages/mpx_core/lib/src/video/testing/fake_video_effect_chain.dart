import 'package:flutter/foundation.dart';
import 'package:mpx_core/src/edit/adjust_part.dart';
import 'package:mpx_core/src/edit/adjust_support.dart';
import 'package:mpx_core/src/video/video_effect_chain.dart';

/// A [VideoEffectChain] that draws nothing and remembers what it was given.
final class FakeVideoEffectChain implements VideoEffectChain {
  /// Creates a chain that supports [support].
  FakeVideoEffectChain({this.support = AdjustSupport.perPixel});

  @override
  final AdjustSupport support;

  final ValueNotifier<AdjustPart?> _adjust = ValueNotifier(null);
  bool _released = false;

  @override
  ValueListenable<AdjustPart?> get adjust => _adjust;

  /// How many times [setAdjust] was called.
  int get calls => _calls;
  int _calls = 0;

  @override
  void setAdjust(AdjustPart? adjust) {
    if (_released) return;
    _calls++;
    final drawn = adjust == null ? null : support.of(adjust);
    _adjust.value = drawn == null || drawn.isIdentity ? null : drawn;
  }

  /// Releases the chain, as its player would; it is silent from then on.
  void release() => _released = true;
}
