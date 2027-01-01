import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:tinyasr/src/library/tinyasr_arguments.dart';

/// What the kernel rates each core at.
List<int> get $capacities {
  final capacities = <int>[];
  if (!$canHold) return capacities;
  while (true) {
    final file = File(
      '/sys/devices/system/cpu/cpu${capacities.length}/cpu_capacity',
    );
    try {
      capacities.add(int.parse(file.readAsStringSync().trim()));
      // No such core or no such file, which is how the list ends; one that may
      // not be read or says something else ends it as well.
    } on FileSystemException {
      return capacities;
    } on FormatException {
      return capacities;
    }
  }
}

/// Only these systems have the two calls.
final bool $canHold = Platform.isAndroid || Platform.isLinux;

/// A set of cores as the kernel takes it: a bit for each. 1024 of them, what C
/// libraries use.
const _maskSize = (TinyasrArguments.maxCore + 1) ~/ 8;

typedef _Affinity = int Function(int thread, int size, Pointer<Uint8> mask);

_Affinity _affinity(String name) => DynamicLibrary.process()
    .lookupFunction<Int Function(Int, Size, Pointer<Uint8>), _Affinity>(name);

// 0 is the calling thread.
final _Affinity _get = _affinity('sched_getaffinity');
final _Affinity _set = _affinity('sched_setaffinity');

/// The cores of the calling thread's mask.
Set<int> get $allowed {
  if (!$canHold) return const {};
  return using((arena) {
    final mask = arena<Uint8>(_maskSize);
    if (_get(0, _maskSize, mask) < 0) return const {};
    return {
      for (var core = 0; core < _maskSize * 8; core++)
        if (mask[core >> 3] & (1 << (core & 7)) != 0) core,
    };
  });
}

/// Sets the calling thread's mask for the length of [body].
///
/// The thread is one of a pool that other isolates run on too, so it is given
/// back as it was.
T $holding<T>(Set<int> cores, T Function() body) {
  if (!$canHold) return body();
  return using((arena) {
    final before = arena<Uint8>(_maskSize);
    final held = arena<Uint8>(_maskSize);
    TinyasrArguments.cores(cores);
    for (final core in cores) {
      held[core >> 3] |= 1 << (core & 7);
    }
    final isHeld =
        _get(0, _maskSize, before) >= 0 && _set(0, _maskSize, held) == 0;
    try {
      return body();
    } finally {
      if (isHeld) _set(0, _maskSize, before);
    }
  });
}
