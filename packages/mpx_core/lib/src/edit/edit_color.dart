/// A colour of an edit recipe: 32 bits, alpha first (`0xAARRGGBB`), sRGB, not
/// premultiplied.
///
/// A number rather than the UI toolkit's colour, so a recipe can be read
/// where there is no UI and stored without loss.
extension type const EditColor(int argb) {
  /// This colour without transparency.
  EditColor get opaque => EditColor(argb | 0xFF000000);
}
