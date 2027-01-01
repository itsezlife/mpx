import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The native side of the keyboards, as their channel sees it.
final class FakeNativeKeyboards {
  FakeNativeKeyboards() {
    _messenger.setMockMethodCallHandler(channel, _answer);
  }

  final MethodChannel channel = const MethodChannel('test.mpx.keyboard');

  Object? current;
  List<Object?> all = const [];
  PlatformException? refusal;
  bool isWatched = false;
  int reads = 0;

  TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Future<Object?> _answer(MethodCall call) async {
    switch (call.method) {
      case 'read':
        reads++;
        isWatched = true;
        if (refusal case final refusal?) throw refusal;
        return {'current': current, 'all': all};
      case 'close':
        isWatched = false;
    }
    return null;
  }

  /// The system's keyboards are these from now on.
  Future<void> install(Object? current, List<Object?> all) async {
    this.current = current;
    this.all = all;
    if (isWatched) await tellChange();
  }

  Future<void> tellChange() => _messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(const MethodCall('changed')),
    (_) {},
  );

  void close() => _messenger.setMockMethodCallHandler(channel, null);
}
