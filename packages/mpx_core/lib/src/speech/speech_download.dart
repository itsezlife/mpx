import 'package:flutter/foundation.dart';

/// How much of what speech needs has arrived, all its missing files together.
@immutable
final class SpeechDownload {
  /// [received] of [total] bytes.
  const SpeechDownload({required this.received, required this.total});

  /// The bytes that are here.
  final int received;

  /// The bytes there will be.
  final int total;

  /// The part that is here, 0 to 1.
  double get share => total <= 0 ? 0 : (received / total).clamp(0, 1);

  @override
  bool operator ==(Object other) =>
      other is SpeechDownload &&
      other.received == received &&
      other.total == total;

  @override
  int get hashCode => Object.hash(received, total);

  @override
  String toString() => 'SpeechDownload($received of $total)';
}
