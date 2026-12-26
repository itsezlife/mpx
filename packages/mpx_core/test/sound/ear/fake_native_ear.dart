import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The native side of the sensors on a phone, as their channel sees it.
final class FakeNativeEar {
  FakeNativeEar({this.near = true, this.motion = true}) {
    _messenger.setMockMethodCallHandler(channel, _answer);
  }

  final bool near;
  final bool motion;
  final MethodChannel channel = const MethodChannel('test.mpx.ear');
  int? open;
  Map<Object?, Object?> sensed = const {};
  bool isNear = false;

  /// What the system refuses with after it did the rest.
  PlatformException? refusal;
  int _time = 1000000;

  bool get readsNear => sensed['near'] == true;
  int? get motionEvery => sensed['motionEvery'] as int?;
  bool get isReading => readsNear || motionEvery != null;
  bool get isScreenOff => sensed['turnsScreenOff'] == true;

  TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Future<Object?> _answer(MethodCall call) async {
    final arguments = call.arguments as Map<Object?, Object?>;
    final ear = arguments['ear'] as int?;
    switch (call.method) {
      case 'open':
        open = ear;
        sensed = const {};
        return {'near': near, 'motion': motion};
      case 'sense' when ear == open:
        final wasNear = readsNear;
        sensed = arguments;
        if (readsNear && !wasNear) await tellDistance();
        if (refusal case final refusal?) throw refusal;
      case 'close' when ear == open:
        open = null;
        sensed = const {};
    }
    return null;
  }

  Future<void> tellDistance() =>
      tell('distance', isNear ? [0, 8] : [8, 8], when: readsNear);

  Future<void> tell(String kind, List<num> values, {bool when = true}) async {
    if (!when) return;
    _time += 1000;
    await _messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        MethodCall('read', {
          'ear': open,
          'kind': kind,
          'at': _time,
          'values': Float64List.fromList([
            for (final value in values) value.toDouble(),
          ]),
        }),
      ),
      (_) {},
    );
  }

  Future<void> setNear({required bool near}) {
    isNear = near;
    return tellDistance();
  }

  Future<void> move() async {
    await tell('gravity', [0, 0, 9.8], when: motionEvery != null);
    await tell('movement', [0, 0, 1], when: motionEvery != null);
  }

  void close() => _messenger.setMockMethodCallHandler(channel, null);
}
