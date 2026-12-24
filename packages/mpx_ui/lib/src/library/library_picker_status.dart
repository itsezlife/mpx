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
/// | [LibraryPickerUndetermined] | the system's prompt for access is up | the whole picker |
/// | [LibraryPickerDenied] | library access is denied | the whole picker |
/// | [LibraryPickerRestricted] | access is restricted by the system | the whole picker |
/// | [LibraryPickerLoading] | the albums are being read | the whole picker |
/// | [LibraryPickerFailed] | the albums could not be read | the whole picker |
/// | [LibraryPickerEmpty] | the album shown holds nothing, no captures either, or there is no album | the grid's area, under the header |
///
/// No grid holds the picker's scroll controller in any of them, so what the
/// host builds may scroll on it.
sealed class LibraryPickerStatus {
  const LibraryPickerStatus({required this.access});

  /// No media may be picked here.
  const factory LibraryPickerStatus.notAllowed({
    required LibraryAccess access,
  }) = LibraryPickerNotAllowed;

  /// The access is being asked for.
  const factory LibraryPickerStatus.undetermined() = LibraryPickerUndetermined;

  /// No access.
  const factory LibraryPickerStatus.denied({
    required Future<void> Function() ask,
    VoidCallback? onCamera,
  }) = LibraryPickerDenied;

  /// No access, and none the user may grant here.
  const factory LibraryPickerStatus.restricted({
    required Future<void> Function() ask,
  }) = LibraryPickerRestricted;

  /// The albums are being read.
  const factory LibraryPickerStatus.loading({required LibraryAccess access}) =
      LibraryPickerLoading;

  /// The albums could not be read.
  const factory LibraryPickerStatus.failed({
    required LibraryAccess access,
    required Object error,
    required Future<void> Function() retry,
  }) = LibraryPickerFailed;

  /// Nothing to pick.
  const factory LibraryPickerStatus.empty({
    required LibraryAccess access,
    LibraryAlbum? album,
    Widget? banners,
  }) = LibraryPickerEmpty;

  /// The library access at the time.
  final LibraryAccess access;
}

/// The host lets no media be picked here (`LibraryPicker.mediaAllowed`
/// false).
final class LibraryPickerNotAllowed extends LibraryPickerStatus {
  /// Creates the status.
  const LibraryPickerNotAllowed({required super.access});
}

/// The access was never decided: the picker asked for it as it showed, and
/// the user has not answered.
final class LibraryPickerUndetermined extends LibraryPickerStatus {
  /// Creates the status.
  const LibraryPickerUndetermined()
    : super(access: LibraryAccess.notDetermined);
}

/// Library access is denied.
final class LibraryPickerDenied extends LibraryPickerStatus {
  /// Creates the status.
  const LibraryPickerDenied({required this.ask, this.onCamera})
    : super(access: LibraryAccess.denied);

  /// Asks for access the platform's way (`LibraryGridPolicy.accessStep`):
  /// `$Android` shows the system prompt while the system still does and
  /// opens the app's settings once it does not; `$IOS` opens the settings.
  /// Completes once that is done; dropped while another request is up.
  final Future<void> Function() ask;

  /// Opens the host's camera (`LibraryPicker.onCamera`), a burst of calls
  /// once; null without one, and where the camera is denied too and the
  /// system would not ask for it again.
  final VoidCallback? onCamera;
}

/// Library access is restricted by the system; no prompt changes it.
final class LibraryPickerRestricted extends LibraryPickerStatus {
  /// Creates the status.
  const LibraryPickerRestricted({required this.ask})
    : super(access: LibraryAccess.restricted);

  /// Does what the platform offers (`LibraryGridPolicy.accessStep`): `$IOS`
  /// opens the settings, `$Android` has nothing. Completes once that is done;
  /// dropped while another request is up.
  final Future<void> Function() ask;
}

/// The albums are being read for the first time.
final class LibraryPickerLoading extends LibraryPickerStatus {
  /// Creates the status.
  const LibraryPickerLoading({required super.access});
}

/// The albums could not be read, and none are held from before.
final class LibraryPickerFailed extends LibraryPickerStatus {
  /// Creates the status.
  const LibraryPickerFailed({
    required super.access,
    required this.error,
    required this.retry,
  });

  /// What the read failed with.
  final Object error;

  /// Reads the albums again: the status is [LibraryPickerLoading] until it is
  /// known how that went. Completes then.
  final Future<void> Function() retry;
}

/// The album shown holds nothing, and there are no captures; or the library
/// has no album.
///
/// It replaces the grid's area only: the header (the album switcher) stays
/// above it, so another album can be chosen.
final class LibraryPickerEmpty extends LibraryPickerStatus {
  /// Creates the status.
  const LibraryPickerEmpty({required super.access, this.album, this.banners});

  /// The empty album; null for a library without albums.
  final LibraryAlbum? album;

  /// The banners that would stand over the grid's items
  /// (`LibraryPickerBanner`), for the host to put first in what it scrolls;
  /// null without any.
  final Widget? banners;
}
