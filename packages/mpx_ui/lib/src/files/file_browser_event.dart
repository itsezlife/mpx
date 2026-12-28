import 'package:flutter/foundation.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/files/file_browser_level.dart';
import 'package:mpx_ui/src/files/file_pick.dart';

/// What a file browser tells its host.
@immutable
sealed class FileBrowserEvent {
  const FileBrowserEvent();

  /// The user is done: the host finishes with [picks]. Told once; a host
  /// that does not finish after all says so with
  /// `FileBrowserController.resumePicking`. The picks are not in the
  /// selection.
  const factory FileBrowserEvent.delivered(List<FilePick> picks) =
      FileBrowserEvent$Delivered;

  /// [pick] was not picked, for [reason]; told once per attempt.
  const factory FileBrowserEvent.refused(FilePick pick, FileRefusal reason) =
      FileBrowserEvent$Refused;

  /// Taps began to mark files, or stopped: the selection got its first pick
  /// or lost its last.
  const factory FileBrowserEvent.selectingChanged({required bool selecting}) =
      FileBrowserEvent$SelectingChanged;

  /// [level] could not be listed, for [failure], and the browser went back
  /// from it: one level, or to the root when the whole root is gone.
  const factory FileBrowserEvent.levelLost(
    FileBrowserLevel$Folder level,
    FileSourceException failure,
  ) = FileBrowserEvent$LevelLost;

  /// The system file picker of [root] did not open.
  const factory FileBrowserEvent.systemPickFailed(FileRoot root) =
      FileBrowserEvent$SystemPickFailed;
}

/// [FileBrowserEvent.delivered].
final class FileBrowserEvent$Delivered extends FileBrowserEvent {
  /// Creates the event.
  const FileBrowserEvent$Delivered(this.picks);

  /// The picks; never empty. More than one only from the system picker.
  final List<FilePick> picks;
}

/// [FileBrowserEvent.refused].
final class FileBrowserEvent$Refused extends FileBrowserEvent {
  /// Creates the event.
  const FileBrowserEvent$Refused(this.pick, this.reason);

  /// What was refused.
  final FilePick pick;

  /// Why.
  final FileRefusal reason;
}

/// [FileBrowserEvent.selectingChanged].
final class FileBrowserEvent$SelectingChanged extends FileBrowserEvent {
  /// Creates the event.
  const FileBrowserEvent$SelectingChanged({required this.selecting});

  /// Whether taps mark files now.
  final bool selecting;
}

/// [FileBrowserEvent.levelLost].
final class FileBrowserEvent$LevelLost extends FileBrowserEvent {
  /// Creates the event.
  const FileBrowserEvent$LevelLost(this.level, this.failure);

  /// The level that was shown.
  final FileBrowserLevel$Folder level;

  /// Why it is not any more.
  final FileSourceException failure;
}

/// [FileBrowserEvent.systemPickFailed].
final class FileBrowserEvent$SystemPickFailed extends FileBrowserEvent {
  /// Creates the event.
  const FileBrowserEvent$SystemPickFailed(this.root);

  /// The root tapped.
  final FileRoot root;
}
