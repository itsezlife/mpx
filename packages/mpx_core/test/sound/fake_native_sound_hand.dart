import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The native side of the hands on a phone, as their channel sees it.
final class FakeNativeSoundHand {
  FakeNativeSoundHand() {
    _messenger.setMockMethodCallHandler(channel, _answer);
  }

  final MethodChannel channel = const MethodChannel('test.mpx.sound');
  final List<MethodCall> calls = [];
  int refusals = 0;

  /// What every call but the opening is answered with.
  PlatformException? throws;

  /// Whether nothing is answered.
  bool hangs = false;
  int? _open;
  Map<Object?, Object?> _armed = const {};
  final Set<int> paused = {};

  TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Iterable<Map<Object?, Object?>> of(String method) => [
    for (final call in calls)
      if (call.method == method) call.arguments as Map<Object?, Object?>,
  ];

  Future<Object?> _answer(MethodCall call) async {
    calls.add(call);
    if (hangs) return Completer<Object?>().future;
    if (throws case final error?) throw error;
    final arguments = call.arguments as Map<Object?, Object?>;
    final hand = arguments['hand'] as int?;
    switch (call.method) {
      case 'open':
        _open = hand;
      case 'close':
        if (_open == hand) _open = null;
      case 'arm':
        _armed = arguments['pauses']! as Map<Object?, Object?>;
      case 'apply':
        if (refusals > 0) {
          refusals--;
          return false;
        }
        return _open == hand;
    }
    return null;
  }

  Future<void> tell(String name, {bool began = true, int? hand}) async {
    if (hand == null && _open == null) return;
    final outputs = [
      if (began)
        for (final id in _armed[name] as List<Object?>? ?? const []) id! as int,
    ];
    paused.addAll(outputs);
    await _send('event', {
      'hand': hand ?? _open,
      'event': name,
      'began': began,
      'paused': outputs,
    });
  }

  Future<void> say(String method, {required bool on}) =>
      _send(method, {'hand': _open, 'on': on});

  Future<void> fail(String step, String error, String stack) => _send(
    'failed',
    {'hand': _open, 'step': step, 'error': error, 'stack': stack},
  );

  Future<void> _send(String method, Map<String, Object?> arguments) =>
      _messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, arguments)),
        (_) {},
      );

  void close() => _messenger.setMockMethodCallHandler(channel, null);
}
