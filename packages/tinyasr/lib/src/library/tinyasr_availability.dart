/// Whether this build of the app has the library.
sealed class TinyasrAvailability {
  const TinyasrAvailability();
}

/// The library is there.
final class TinyasrAvailable extends TinyasrAvailability {
  /// Creates the answer of a library of [version].
  const TinyasrAvailable({required this.version, this.oneThreadBecause});

  /// The library's own number: which model files it reads. It says nothing of
  /// the C API, whose signatures changed under one number.
  final int version;

  /// Why it works on one thread whatever is asked for, for a log; null when it
  /// may have more. Only a page has a reason.
  final String? oneThreadBecause;

  @override
  String toString() =>
      'TinyasrAvailable(version: $version'
      '${oneThreadBecause == null ? '' : ', one thread: $oneThreadBecause'})';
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
