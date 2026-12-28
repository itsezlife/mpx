import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The native side of iOS and macOS as its channel shows it: files are open
/// by a number, and a play is answered when it is over.
final class FakeAppleSide {
  FakeAppleSide() {
    _messenger.setMockMethodCallHandler(channel, _answer);
  }

  static const MethodChannel channel = MethodChannel('dev.mpx.cues');

  static TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// Every call in the order it came.
  final List<MethodCall> calls = [];

  /// The files that are open.
  final Map<int, Uint8List> files = {};

  /// What sounds, by the voice's number.
  final Map<int, Completer<bool>> sounding = {};

  /// The volume of each play.
  final List<double> volumes = [];

  /// What the next files wait for before they are open.
  Future<void>? opens;
  int _last = 0;

  Iterable<Object?> argumentsOf(String method) => [
    for (final call in calls)
      if (call.method == method) call.arguments,
  ];

  /// Lets what sounds come to its end.
  void finish() {
    for (final voice in [...sounding.values]) {
      voice.complete(true);
    }
    sounding.clear();
  }

  Future<Object?> _answer(MethodCall call) async {
    calls.add(call);
    switch (call.method) {
      case 'open':
        final file = call.arguments as Uint8List;
        if (String.fromCharCodes(file.take(4)) != 'RIFF') return null;
        await opens;
        files[++_last] = file;
        return _last;
      case 'close':
        files.remove(call.arguments);
      case 'play':
        final arguments = call.arguments as Map;
        if (!files.containsKey(arguments['sample'])) return false;
        volumes.add(arguments['volume'] as double);
        return (sounding[arguments['voice'] as int] = Completer()).future;
      case 'stop':
        sounding.remove(call.arguments)?.complete(true);
    }
    return null;
  }

  void dispose() => _messenger.setMockMethodCallHandler(channel, null);
}
