/// Which modules this version of the package can run.
abstract final class TinyasrWebBuild {
  /// The version of the library in them.
  static const int version = 10;

  /// The hash of the sources they are built from (`native/`), which each
  /// module knows of itself. A test holds it to what is there.
  static const String sources =
      'f65b3b3f148a4c6df03121925596b25be774c86f517b183d93a7a11f3e06e577';

  /// The hashes of the two scripts under `lib/assets`, by which a browser knows
  /// one it has kept from a new one.
  static const String worker =
      'ac6fe152a5a179feab755a0c72b2d5048a8747729c4fed9e5c5b163c0788f014';

  /// See [worker].
  static const String thread =
      '5747e0795b4669c7a6baf55c5f801d6dd9c9dbbc82940786b4fd69d283adf9e6';
}
