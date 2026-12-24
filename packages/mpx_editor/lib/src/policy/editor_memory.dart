/// Where the editor keeps the few choices it opens with again, such as the
/// last video quality: a seam over the host's own key-value store.
///
/// Keys are short and stable, and start with the tool that wrote them; a host
/// that shares its store with others puts its own prefix before them. What is
/// kept is a preference, never content of the user's.
///
/// `EditorMemoryContract` (in `testing.dart`) holds every implementation to
/// this.
abstract interface class EditorMemory {
  /// The value written last under [key], or null.
  Future<String?> read(String key);

  /// Keeps [value] under [key] in place of what was there.
  Future<void> write(String key, String value);
}
