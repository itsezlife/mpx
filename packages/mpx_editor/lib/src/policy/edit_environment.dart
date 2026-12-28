import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

/// Where the editor runs, as far as its behaviour depends on it.
enum EditPlatform {
  /// Android.
  android,

  /// iOS.
  iOS,

  /// macOS: a desktop that shares its video code with [iOS].
  macOS,

  /// Windows and Linux.
  desktop,

  /// A browser, on any system.
  web;

  /// The place [platform] is, or [web] in a browser: there [platform] is only
  /// the system the browser runs on.
  static EditPlatform from(TargetPlatform platform, {bool web = kIsWeb}) => web
      ? EditPlatform.web
      : switch (platform) {
          TargetPlatform.android || TargetPlatform.fuchsia => android,
          TargetPlatform.iOS => iOS,
          TargetPlatform.macOS => macOS,
          TargetPlatform.windows || TargetPlatform.linux => desktop,
        };
}

/// How wide the editor's window is now. It chooses the layout on every
/// platform, so a narrowed desktop window gets the phone's.
enum EditWidthClass {
  /// The controls lie under the picture.
  narrow,

  /// The controls stand in a column beside the picture.
  wide;

  /// The widest a [narrow] window is, in logical pixels, inclusive.
  static const double narrowMaxWidth = 800;

  /// The class of a window [width] logical pixels wide.
  static EditWidthClass fromWidth(double width) =>
      width <= narrowMaxWidth ? narrow : wide;
}

/// What the user points with now.
enum EditInputClass {
  /// A finger or a pen: no hover.
  touch,

  /// A mouse or a trackpad.
  pointer;

  /// The class a system starts at, before the first pointer event. In a
  /// browser [platform] is the system it runs on.
  static EditInputClass forPlatform(TargetPlatform platform) =>
      switch (platform) {
        TargetPlatform.android ||
        TargetPlatform.iOS ||
        TargetPlatform.fuchsia => touch,
        TargetPlatform.macOS ||
        TargetPlatform.windows ||
        TargetPlatform.linux => pointer,
      };

  /// The class of a device of [kind], or null for a kind that says nothing.
  static EditInputClass? fromKind(PointerDeviceKind kind) => switch (kind) {
    PointerDeviceKind.touch ||
    PointerDeviceKind.stylus ||
    PointerDeviceKind.invertedStylus => touch,
    PointerDeviceKind.mouse || PointerDeviceKind.trackpad => pointer,
    PointerDeviceKind.unknown => null,
  };
}

/// Everything the editor's policy presets are chosen by: the platform, the
/// window's width class and the input class.
///
/// The last two are live, so a preset is a function of this value and not of
/// the platform alone. The shell reads one from the widget tree
/// (`EditPolicyScope`); an engine used alone is given one.
@immutable
final class EditEnvironment {
  /// Creates the environment.
  const EditEnvironment({
    required this.platform,
    required this.width,
    required this.input,
  });

  /// The environment to start from where nothing tells the live one: the
  /// platform the code runs on, a [EditWidthClass.narrow] window.
  factory EditEnvironment.forPlatform() => EditEnvironment(
    platform: EditPlatform.from(defaultTargetPlatform),
    width: EditWidthClass.narrow,
    input: EditInputClass.forPlatform(defaultTargetPlatform),
  );

  /// Whether the keyboard is an Apple system's, where Cmd is what Ctrl is
  /// elsewhere; in a browser that of the system under it.
  static bool get hasAppleKeys => switch (defaultTargetPlatform) {
    TargetPlatform.macOS || TargetPlatform.iOS => true,
    _ => false,
  };

  /// The platform.
  final EditPlatform platform;

  /// The width class of the window.
  final EditWidthClass width;

  /// What the user points with.
  final EditInputClass input;

  /// This environment once a pointer of [kind] touched the picture; null when
  /// that changes nothing.
  EditEnvironment? pointedWith(PointerDeviceKind kind) =>
      switch (EditInputClass.fromKind(kind)) {
        final next? when next != input => EditEnvironment(
          platform: platform,
          width: width,
          input: next,
        ),
        _ => null,
      };

  @override
  bool operator ==(Object other) =>
      other is EditEnvironment &&
      other.platform == platform &&
      other.width == width &&
      other.input == input;

  @override
  int get hashCode => Object.hash(platform, width, input);

  @override
  String toString() =>
      'EditEnvironment(${platform.name}, ${width.name}, ${input.name})';
}
