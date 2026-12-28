/// The name of a file an edit recipe owns: a cutout mask, a picked cover, a
/// photo laid over the picture.
///
/// It is a plain file name, never a path: the host decides the directory, and
/// may move it between runs. Letters, digits, `_`, `-` and `.`, not starting
/// with a dot, so joining it to a directory cannot lead out of it.
extension type const RecipeAssetId._(String value) {
  /// The asset called [value]; throws an [ArgumentError] when it is not a
  /// plain file name.
  RecipeAssetId(String value)
    : this._(
        isValid(value)
            ? value
            : throw ArgumentError.value(value, 'value', 'Not a file name'),
      );

  static final RegExp _shape = RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9._-]*$');

  /// Whether [value] can name an asset.
  static bool isValid(String value) => _shape.hasMatch(value);
}

/// The host's own name for content it draws in an edit: a sticker, a custom
/// emoji, an image. Opaque here; it must not be empty.
extension type const HostContentKey(String value) {}

/// The identity of one entity inside a recipe, for selection and gestures. It
/// must not be empty.
extension type const EntityId(String value) {}

/// The name of a typeface, resolved to a font family by the editor's policy.
/// It must not be empty.
extension type const TypefaceKey(String value) {}
