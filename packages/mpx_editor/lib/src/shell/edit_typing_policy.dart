import 'package:flutter/foundation.dart';

/// What the user does to be done with the text that is typed.
enum EditTypingEvent {
  /// The button that clears it.
  clear,

  /// The button that is done with it.
  done,

  /// The system's back. An on-screen keyboard and the host's panel in its
  /// place are closed by one before.
  back,
}

/// What becomes of the text then. One left empty goes either way.
enum EditTypingAnswer {
  /// It stays as it was typed.
  keeps,

  /// It says again what it did before; a new one goes.
  drops,

  /// It goes.
  removes,
}

/// What each way out of a text that is typed does.
///
/// | | [$Phone] | [$Desktop], a browser |
/// | --- | --- | --- |
/// | [EditTypingEvent.clear] | removes | removes |
/// | [EditTypingEvent.done] | keeps | keeps |
/// | [EditTypingEvent.back] | keeps | drops |
///
/// Everywhere a tap beside the text keeps it, the Escape key drops what was
/// typed, and a keyboard that the system closes ends nothing.
@immutable
final class EditTypingPolicy {
  /// Creates a policy; an event that [answers] does not name has [$Phone]'s.
  const EditTypingPolicy(this.answers);

  /// Android's and iOS's behaviour.
  static const EditTypingPolicy $Phone = EditTypingPolicy({
    EditTypingEvent.clear: EditTypingAnswer.removes,
    EditTypingEvent.done: EditTypingAnswer.keeps,
    EditTypingEvent.back: EditTypingAnswer.keeps,
  });

  /// The behaviour of a desktop and of a browser.
  static const EditTypingPolicy $Desktop = EditTypingPolicy({
    EditTypingEvent.back: EditTypingAnswer.drops,
  });

  /// The answers.
  final Map<EditTypingEvent, EditTypingAnswer> answers;

  /// What [event] does.
  EditTypingAnswer of(EditTypingEvent event) =>
      answers[event] ?? $Phone.answers[event]!;

  @override
  bool operator ==(Object other) =>
      other is EditTypingPolicy &&
      EditTypingEvent.values.every((event) => other.of(event) == of(event));

  @override
  int get hashCode => Object.hashAll(EditTypingEvent.values.map(of));
}
