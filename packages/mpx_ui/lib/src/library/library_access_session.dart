import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/library/library_grid_policy.dart';
import 'package:mpx_ui/src/press/request_guard.dart';

/// What a picker's controls ask the system for about its library: the prompt,
/// the choice of items, the settings, by [LibraryGridPolicy.accessStep] and
/// one request at a time.
///
/// A second request while one is up, or within [RequestGuard.window] of it,
/// is dropped, so a burst of taps on a state's button, a banner and its menu
/// asks once. Its owner disposes it.
final class LibraryAccessSession {
  /// Creates the session over [library].
  LibraryAccessSession(this.library, {required this.policy});

  /// The library asked about.
  final MediaLibrary library;

  /// Which step an ask takes.
  final LibraryGridPolicy policy;

  final RequestGuard _guard = RequestGuard();
  bool _began = false;
  bool _beginning = false;

  /// Asks for an access never asked for, once in the session: what showing
  /// the picker does.
  Future<void> begin() async {
    if (_began || library.access.value != LibraryAccess.notDetermined) return;
    _began = true;
    _beginning = true;
    try {
      await library.requestAccess();
    } finally {
      _beginning = false;
    }
  }

  /// Does what the platform offers toward more access: shows the prompt or
  /// opens the settings. A prompt that did not show, because the system no
  /// longer shows it, is followed by the settings; one the user answered is
  /// not.
  Future<void> ask() => _run(() async {
    switch (policy.accessStep(library.access.value)) {
      case LibraryAccessStep.none:
        return;
      case LibraryAccessStep.settings:
        return library.openSettings();
      case LibraryAccessStep.prompt:
        final before = library.canPrompt;
        final access = await library.requestAccess();
        final step = policy.accessStepAfterPrompt(
          access,
          prompted: before || library.canPrompt,
        );
        if (step == LibraryAccessStep.settings) await library.openSettings();
    }
  });

  /// Shows the system's choice of the items the app may see.
  Future<void> selectMore() => _run(library.manageSelected);

  /// Opens the app's settings.
  Future<void> openSettings() => _run(library.openSettings);

  Future<void> _run(Future<void> Function() request) async {
    if (_beginning) return;
    await _guard.run(request);
  }

  /// Ends the session.
  void dispose() => _guard.dispose();
}
