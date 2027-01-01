import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:mpx_speech/src/engine/speech_processor.dart';
import 'package:tinyasr/tinyasr.dart';

/// Asks the system.
SpeechProcessor $readSpeechProcessor() {
  if (Platform.isIOS || Platform.isMacOS) {
    final cores = _sysctl('hw.physicalcpu') ?? Platform.numberOfProcessors;
    return SpeechProcessor(
      cores: cores,
      // Where all cores are alike there are no levels.
      performanceCores: _sysctl('hw.perflevel0.physicalcpu') ?? cores,
      isSlow: _sysctl('hw.optional.arm.FEAT_DotProd') == 0,
    );
  }
  if (Platform.isAndroid || Platform.isLinux) {
    final (:cores, :isSlow) = CpuInfo$VM.read(_cpuInfo());
    return SpeechProcessor(
      cores: cores ?? Platform.numberOfProcessors,
      capacities: TinyasrCpu.capacities,
      isSlow: isSlow,
    );
  }
  // Windows counts the threads of its cores, of which most have two.
  return SpeechProcessor(cores: math.max(1, Platform.numberOfProcessors ~/ 2));
}

/// The kernel's list of processors.
@visibleForTesting
abstract final class CpuInfo$VM {
  /// How many cores [text] tells of, null when it does not; and whether an ARM
  /// processor lacks the instructions for dot products.
  static ({int? cores, bool isSlow}) read(String text) {
    // Each socket says how many cores it has, in the entry of each thread.
    final sockets = <String, int>{};
    var socket = '0';
    var isArm = false;
    var hasDotProducts = false;
    for (final line in text.split('\n')) {
      final colon = line.indexOf(':');
      if (colon < 0) continue;
      final value = line.substring(colon + 1).trim();
      switch (line.substring(0, colon).trim()) {
        case 'physical id':
          socket = value;
        case 'cpu cores':
          if (int.tryParse(value) case final cores?) sockets[socket] = cores;
        case 'Features':
          isArm = true;
          hasDotProducts |= value.split(' ').contains('asimddp');
      }
    }
    return (
      cores: sockets.isEmpty ? null : sockets.values.reduce((a, b) => a + b),
      isSlow: isArm && !hasDotProducts,
    );
  }
}

String _cpuInfo() {
  try {
    return File('/proc/cpuinfo').readAsStringSync();
  } on FileSystemException {
    return '';
  }
}

/// The number Apple's system keeps under [name]; null when it has none.
int? _sysctl(String name) => using((arena) {
  final call = DynamicLibrary.process()
      .lookupFunction<
        Int Function(
          Pointer<Utf8>,
          Pointer<Void>,
          Pointer<Size>,
          Pointer<Void>,
          Size,
        ),
        int Function(
          Pointer<Utf8>,
          Pointer<Void>,
          Pointer<Size>,
          Pointer<Void>,
          int,
        )
      >('sysctlbyname');
  final value = arena<Int32>();
  final size = arena<Size>()..value = sizeOf<Int32>();
  final error = call(
    name.toNativeUtf8(allocator: arena),
    value.cast(),
    size,
    nullptr,
    0,
  );
  return error == 0 && size.value == sizeOf<Int32>() ? value.value : null;
});
