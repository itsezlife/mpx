import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What the platform says about the memory of the device and how much of it
/// one app is granted, read once: the input of memory-scaled cache budgets
/// (`AssetCacheBudgets.scaled` in `mpx_core`).
///
/// A fixed figure per device, not the memory free now: free memory changes
/// by the second, and a budget that followed it would evict at random. Read
/// it once at start ([read]).
///
/// | Platform | [memoryClassBytes] | [physicalBytes] | [lowRam] |
/// | --- | --- | --- | --- |
/// | Android | The memory class: the heap the system grants one ordinary app | Total memory | The system's low-RAM flag |
/// | iOS, macOS | null (no such class) | Physical memory | false |
/// | Others, the web | null | null | false |
@immutable
final class DeviceMemory {
  /// A reading of [memoryClassBytes], [physicalBytes] and [lowRam].
  const DeviceMemory({
    this.memoryClassBytes,
    this.physicalBytes,
    this.lowRam = false,
  });

  /// A device that told nothing: a platform without the native side.
  static const DeviceMemory unknown = DeviceMemory();

  /// How many times the physical memory of a phone exceeds its memory
  /// class: 8 GiB phones grant an ordinary app 256 MiB. [appBytes] divides
  /// physical memory by it where the platform has no class.
  static const int physicalPerApp = 32;

  /// The memory class in bytes, where the platform has one (Android).
  final int? memoryClassBytes;

  /// The device's physical memory in bytes, where the platform tells.
  final int? physicalBytes;

  /// Whether the platform calls the device short of memory.
  final bool lowRam;

  /// The memory one app is granted: the memory class where the platform
  /// has one, else a [physicalPerApp]th of physical memory, else null.
  int? get appBytes => switch ((memoryClassBytes, physicalBytes)) {
    (final memoryClass?, _) => memoryClass,
    (null, final physical?) => physical ~/ physicalPerApp,
    (null, null) => null,
  };

  static const _channel = MethodChannel('dev.mpx.device_memory');

  /// Reads the device over the `dev.mpx.device_memory` channel; [unknown]
  /// on a platform without the native side. A reading the Dart side cannot
  /// decode throws a [FormatException]: the two sides ship together.
  static Future<DeviceMemory> read() async {
    final Object? reading;
    try {
      reading = await _channel.invokeMethod<Object?>('read');
    } on MissingPluginException {
      return unknown;
    }
    return const DeviceMemoryCodec().decode(switch (reading) {
      final Map<Object?, Object?> map => map,
      _ => throw FormatException('Not a device memory reading', reading),
    });
  }

  @override
  bool operator ==(Object other) =>
      other is DeviceMemory &&
      other.memoryClassBytes == memoryClassBytes &&
      other.physicalBytes == physicalBytes &&
      other.lowRam == lowRam;

  @override
  int get hashCode => Object.hash(memoryClassBytes, physicalBytes, lowRam);

  @override
  String toString() =>
      'DeviceMemory(class: $memoryClassBytes, physical: $physicalBytes, '
      'lowRam: $lowRam)';
}

/// [DeviceMemory] ↔ the map the `dev.mpx.device_memory` channel answers
/// `read` with.
///
/// ## Format
///
/// | Key | Type | Meaning |
/// | --- | --- | --- |
/// | `memoryClass` | int, absent | [DeviceMemory.memoryClassBytes] |
/// | `physical` | int, absent | [DeviceMemory.physicalBytes] |
/// | `lowRam` | bool, absent (false) | [DeviceMemory.lowRam] |
///
/// Sizes are bytes. An absent key is a fact the platform does not tell; a
/// key of another type throws a [FormatException] naming it.
final class DeviceMemoryCodec
    extends Codec<DeviceMemory, Map<Object?, Object?>> {
  /// The device memory ↔ channel map codec.
  const DeviceMemoryCodec();

  @override
  Converter<DeviceMemory, Map<Object?, Object?>> get encoder =>
      const _DeviceMemoryEncoder();

  @override
  Converter<Map<Object?, Object?>, DeviceMemory> get decoder =>
      const _DeviceMemoryDecoder();
}

abstract final class _Key {
  static const String memoryClass = 'memoryClass';
  static const String physical = 'physical';
  static const String lowRam = 'lowRam';
}

final class _DeviceMemoryEncoder
    extends Converter<DeviceMemory, Map<Object?, Object?>> {
  const _DeviceMemoryEncoder();

  @override
  Map<Object?, Object?> convert(DeviceMemory input) => {
    _Key.memoryClass: ?input.memoryClassBytes,
    _Key.physical: ?input.physicalBytes,
    _Key.lowRam: input.lowRam,
  };
}

final class _DeviceMemoryDecoder
    extends Converter<Map<Object?, Object?>, DeviceMemory> {
  const _DeviceMemoryDecoder();

  @override
  DeviceMemory convert(Map<Object?, Object?> input) => DeviceMemory(
    memoryClassBytes: _bytes(input, _Key.memoryClass),
    physicalBytes: _bytes(input, _Key.physical),
    lowRam: switch (input[_Key.lowRam]) {
      null => false,
      final bool lowRam => lowRam,
      final other => throw FormatException(
        'Device memory field "${_Key.lowRam}" is not a bool',
        other,
      ),
    },
  );

  static int? _bytes(Map<Object?, Object?> input, String key) =>
      switch (input[key]) {
        null => null,
        final int bytes when bytes > 0 => bytes,
        final other => throw FormatException(
          'Device memory field "$key" is not a positive int',
          other,
        ),
      };
}
