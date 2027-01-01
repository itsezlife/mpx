/// Which modules this version of the package can run.
abstract final class TinyasrWebBuild {
  /// The version of the library in them.
  static const int version = 10;

  /// The hash of the sources they are built from (`native/`), which each
  /// module knows of itself. A test holds it to what is there.
  static const String sources =
      '564c6a6fa0d5f89686e43cf254e187c454aea63f26f732dd51091fb6e59e5788';

  /// The hashes of the two scripts under `lib/assets`, by which a browser knows
  /// one it has kept from a new one.
  static const String worker =
      'ecadf52e5bac656a5e37a4b95ca0bd765a8cfd07d04a1f1f709ae3f27adc75eb';

  /// See [worker].
  static const String thread =
      '5747e0795b4669c7a6baf55c5f801d6dd9c9dbbc82940786b4fd69d283adf9e6';
}
