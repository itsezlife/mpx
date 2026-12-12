import 'package:flutter/widgets.dart';
import 'package:mpx_library/mpx_library.dart';

/// Builds what a [LibraryPickerStatus] shows in place of the picker's own;
/// null keeps the picker's own for that status.
typedef LibraryPickerStatusBuilder =
    Widget? Function(BuildContext context, LibraryPickerStatus status);

/// A state in which the library picker shows no grid: what a host's
/// `LibraryPicker.statusBuilder` is given to draw it itself.
///
/// | Status | When | Replaces |
/// | --- | --- | --- |
/// | [LibraryPickerNotAllowed] | the host lets no media be picked | the whole picker |
/// | [LibraryPickerDenied] | library access is denied | the whole picker |
/// | [LibraryPickerRestricted] | access is restricted by the system | the whole picker |
/// | [LibraryPickerEmpty] | the album shown holds nothing, no captures either | the grid's area, under the header and banners |
sealed class LibraryPickerStatus {
  const LibraryPickerStatus({required this.access});

  /// The library access at the time.
  final LibraryAccess access;
}

/// The host lets no media be picked here (`LibraryPicker.mediaAllowed`
/// false).
final class LibraryPickerNotAllowed extends LibraryPickerStatus {
  /// Creates the status.
  const LibraryPickerNotAllowed({required super.access});
}

/// Library access is denied.
final class LibraryPickerDenied extends LibraryPickerStatus {
  /// Creates the status.
  const LibraryPickerDenied({required this.ask, this.onCamera})
    : super(access: LibraryAccess.denied);

  /// Asks for access the platform's way: `$Android` shows the system
  /// prompt and, while still denied, opens the app's settings; `$IOS` opens
  /// the settings. Completes once that is done.
  final Future<void> Function() ask;

  /// Opens the host's camera (`LibraryPicker.onCamera`); null without one.
  final VoidCallback? onCamera;
}

/// Library access is restricted by the system; the user cannot grant it.
final class LibraryPickerRestricted extends LibraryPickerStatus {
  /// Creates the status.
  const LibraryPickerRestricted() : super(access: LibraryAccess.restricted);
}

/// The album shown holds nothing, and there are no captures.
///
/// It replaces the grid's area only: the header (the album switcher) and
/// any banner stay above it, so another album can be chosen.
final class LibraryPickerEmpty extends LibraryPickerStatus {
  /// Creates the status.
  const LibraryPickerEmpty({required super.access, required this.album});

  /// The empty album.
  final LibraryAlbum album;
}
