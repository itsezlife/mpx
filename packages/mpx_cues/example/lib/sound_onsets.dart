import 'dart:typed_data';

/// Finds where sounds begin in what a microphone heard: a jump in loudness
/// over the ten milliseconds before it and over the room.
final class SoundOnsets {
  const SoundOnsets({required this.rate});

  /// Frames a second, of one channel.
  final int rate;

  static const int _before = 10;
  static const double _jump = 4;
  static const double _overRoom = 16;

  /// Two sounds closer than this, in milliseconds, are one.
  static const int _apart = 20;

  /// The first frame of each sound in [frames], to a millisecond.
  List<int> find(Int16List frames) {
    final length = rate ~/ 1000;
    final loudness = [
      for (var at = 0; at + length <= frames.length; at += length)
        _powerOf(Int16List.sublistView(frames, at, at + length)),
    ];
    if (loudness.length <= _before + 1) return const [];
    final room = ([...loudness]..sort())[loudness.length ~/ 2];
    final onsets = <int>[];
    for (var i = _before + 1; i < loudness.length; i++) {
      if (onsets.isNotEmpty && i - onsets.last < _apart) continue;
      final before = loudness
          .sublist(i - 1 - _before, i - 1)
          .reduce((a, b) => a + b);
      if (loudness[i] > _jump * before / _before &&
          loudness[i] > _overRoom * room) {
        onsets.add(i);
      }
    }
    return [for (final onset in onsets) onset * length];
  }

  static double _powerOf(Int16List frames) {
    var sum = 0.0;
    for (final frame in frames) {
      sum += frame * frame;
    }
    return sum / frames.length + 1;
  }
}
