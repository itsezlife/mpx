/// Where the next page of a paged file list starts. Opaque to everything but
/// the source that made it: a server's token, an offset.
extension type const FileCursor(String value) {}
