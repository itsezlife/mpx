/// Whether this build of the app has the library.
sealed class TinyasrAvailability {
  const TinyasrAvailability();
}

/// The library is there.
final class TinyasrAvailable extends TinyasrAvailability {
  /// Creates the answer of a library of [version].
  const TinyasrAvailable({required this.version});

  /// The library's own number: which model files it reads. It says nothing of
  /// the C API, whose signatures changed under one number.
  final int version;

  @override
  String toString() => 'TinyasrAvailable(version: $version)';
}

/// There is no library, so nothing can be recognised; the app runs on.
final class TinyasrUnavailable extends TinyasrAvailability {
  /// Creates the answer with its [reason].
  const TinyasrUnavailable(this.reason);

  /// Why, for a log.
  final String reason;

  @override
  String toString() => 'TinyasrUnavailable($reason)';
}
