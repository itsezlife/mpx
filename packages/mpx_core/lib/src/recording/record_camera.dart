import 'package:flutter/foundation.dart';

/// What the camera under a round video can do and does, for its buttons.
@immutable
final class RecordCamera {
  /// Creates a value; without arguments the camera only records.
  const RecordCamera({
    this.canSwitch = false,
    this.isSwitching = false,
    this.hasFlash = false,
    this.isFlashOn = false,
    this.lightsScreen = false,
    this.canZoom = false,
  });

  /// Whether there may be another camera to change to. A device may turn out
  /// to have one only when it is asked to change.
  final bool canSwitch;

  /// Whether it changes now. No other change and no light is taken meanwhile.
  final bool isSwitching;

  /// Whether there is a light: the camera's own, or the screen.
  final bool hasFlash;

  /// Whether the light is on.
  final bool isFlashOn;

  /// Whether the light is the screen, as a front camera's is: the skin is
  /// bright while [isFlashOn]. The brightness of the display is the host's.
  final bool lightsScreen;

  /// Whether a pinch brings it nearer.
  final bool canZoom;

  /// A copy with the given values replaced.
  RecordCamera copyWith({
    bool? canSwitch,
    bool? isSwitching,
    bool? hasFlash,
    bool? isFlashOn,
    bool? lightsScreen,
    bool? canZoom,
  }) => RecordCamera(
    canSwitch: canSwitch ?? this.canSwitch,
    isSwitching: isSwitching ?? this.isSwitching,
    hasFlash: hasFlash ?? this.hasFlash,
    isFlashOn: isFlashOn ?? this.isFlashOn,
    lightsScreen: lightsScreen ?? this.lightsScreen,
    canZoom: canZoom ?? this.canZoom,
  );

  @override
  bool operator ==(Object other) =>
      other is RecordCamera &&
      other.canSwitch == canSwitch &&
      other.isSwitching == isSwitching &&
      other.hasFlash == hasFlash &&
      other.isFlashOn == isFlashOn &&
      other.lightsScreen == lightsScreen &&
      other.canZoom == canZoom;

  @override
  int get hashCode => Object.hash(
    canSwitch,
    isSwitching,
    hasFlash,
    isFlashOn,
    lightsScreen,
    canZoom,
  );

  @override
  String toString() =>
      'RecordCamera(switches: $canSwitch, switching: $isSwitching, '
      'flash: $hasFlash, on: $isFlashOn, screen: $lightsScreen, zooms: $canZoom)';
}
