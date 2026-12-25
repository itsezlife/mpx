/// A recipe could not be drawn whole.
///
/// Nothing is left out silently: a part that cannot be drawn fails the render.
final class EditRenderFailed implements Exception {
  /// Creates the failure.
  const EditRenderFailed(this.code, {this.detail, this.cause});

  /// The [code] of a source that is no picture the platform can read.
  static const String unreadableSource = 'unreadableSource';

  /// The [code] of a file the recipe names that is not there.
  static const String missingAsset = 'missingAsset';

  /// The [code] of host content the host gave no picture for.
  static const String missingContent = 'missingContent';

  /// The [code] of a picture the engine could not draw or read back.
  static const String notDrawn = 'notDrawn';

  /// The [code] of a still, or of the frames of what moves, that is over its
  /// limit of bytes at the least detail and the smallest size worth sending.
  static const String tooLarge = 'tooLarge';

  /// The [code] of a file that could not be written.
  static const String notWritten = 'notWritten';

  /// The [code] of a render its caller gave up.
  static const String cancelled = 'cancelled';

  /// Runs [write], whose failure becomes a [notWritten].
  static Future<T> writing<T>(Future<T> Function() write) async {
    try {
      return await write();
    } on Object catch (error, stackTrace) {
      Error.throwWithStackTrace(
        EditRenderFailed(notWritten, cause: error),
        stackTrace,
      );
    }
  }

  /// A short, stable reason free of user content: one of the constants here,
  /// or a drawing step's own.
  final String code;

  /// Which step it was, free of user content; null when the code says it all.
  final String? detail;

  /// The underlying error, for logs; may carry user content.
  final Object? cause;

  @override
  String toString() =>
      'EditRenderFailed($code${detail == null ? '' : ': $detail'})';
}
