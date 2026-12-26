/// What a haptic says. A closed set: a platform has a figure for each, and a
/// host maps its own moments onto them.
enum HapticKind {
  /// A choice moved by one step.
  selection,

  /// A light touch.
  light,

  /// A plain touch.
  medium,

  /// A heavy touch.
  heavy,

  /// A soft, rounded touch.
  soft,

  /// A short, hard touch.
  rigid,

  /// Something was done.
  success,

  /// Something needs attention.
  warning,

  /// Something failed or is not allowed.
  error,

  /// Something arrived.
  notification,

  /// A press was held long enough.
  longPress,
}
