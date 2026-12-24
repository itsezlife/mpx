import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/library/library_grid_policy.dart';

/// Builds a [LibraryPickerBanner] in place of the picker's own; null keeps
/// the picker's own for that banner.
typedef LibraryPickerBannerBuilder =
    Widget? Function(BuildContext context, LibraryPickerBanner banner);

/// A notice over the library picker's items about what they leave out, which
/// scrolls away with them: what a host's `LibraryPicker.bannerBuilder` is
/// given to draw it itself.
///
/// | Banner | When |
/// | --- | --- |
/// | [LibraryPickerBanner$Limited] | the user allowed some items (iOS) |
/// | [LibraryPickerBanner$Partial] | the user allowed some items (Android 14) |
/// | [LibraryPickerBanner$CameraDenied] | camera access is denied and the policy keeps no camera slot |
///
/// The requests it carries run one at a time, a burst of taps as one
/// (`LibraryAccessSession`).
sealed class LibraryPickerBanner {
  const LibraryPickerBanner();

  /// Some items allowed, with a choice of what to do about it.
  const factory LibraryPickerBanner.limited({
    required Future<void> Function() selectMore,
    required Future<void> Function() openSettings,
  }) = LibraryPickerBanner$Limited;

  /// Some items allowed; the system asks again which.
  const factory LibraryPickerBanner.partial({
    required Future<void> Function() selectMore,
  }) = LibraryPickerBanner$Partial;

  /// No camera.
  const factory LibraryPickerBanner.cameraDenied({
    required LibraryAccessStep step,
    required Future<void> Function() ask,
  }) = LibraryPickerBanner$CameraDenied;
}

/// The library's access is limited to items the user chose (iOS).
final class LibraryPickerBanner$Limited extends LibraryPickerBanner {
  /// Creates the banner.
  const LibraryPickerBanner$Limited({
    required this.selectMore,
    required this.openSettings,
  });

  /// Shows the system's choice of items.
  final Future<void> Function() selectMore;

  /// Opens the app's settings, where the whole library is allowed.
  final Future<void> Function() openSettings;
}

/// The library's access is limited to items the user chose (Android 14).
final class LibraryPickerBanner$Partial extends LibraryPickerBanner {
  /// Creates the banner.
  const LibraryPickerBanner$Partial({required this.selectMore});

  /// Shows the system's prompt again: more items, or all of them.
  final Future<void> Function() selectMore;
}

/// Camera access is denied, and the grid has no camera slot to say so.
final class LibraryPickerBanner$CameraDenied extends LibraryPickerBanner {
  /// Creates the banner.
  const LibraryPickerBanner$CameraDenied({
    required this.step,
    required this.ask,
  });

  /// What [ask] does: asks again, or opens the settings.
  final LibraryAccessStep step;

  /// Asks for the camera: with [LibraryAccessStep.prompt] opens the host's
  /// (`LibraryPicker.onCameraTap`), which asks the system again; with
  /// [LibraryAccessStep.settings] opens the app's settings.
  final Future<void> Function() ask;
}
