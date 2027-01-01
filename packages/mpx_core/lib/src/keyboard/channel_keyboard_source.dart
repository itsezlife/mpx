import 'dart:async';

import 'package:flutter/services.dart';
import 'package:mpx_core/src/diagnostics/keyboard_op.dart';
import 'package:mpx_core/src/diagnostics/mpx_diagnostics.dart';
import 'package:mpx_core/src/diagnostics/mpx_event.dart';
import 'package:mpx_core/src/keyboard/keyboard_report.dart';
import 'package:mpx_core/src/keyboard/keyboard_source.dart';

/// The keyboards of Android, iOS and macOS, over the package's native side. It
/// watches them from the first [read] to [close].
///
/// The source created last is told of changes, and only its [close] ends the
/// watch.
final class ChannelKeyboardSource implements KeyboardSource {
  /// Opens the source.
  ChannelKeyboardSource({MethodChannel channel = platform})
    : _channel = channel {
    _last = this;
    _channel.setMethodCallHandler(_heard);
  }

  /// The channel the platforms answer on.
  static const MethodChannel platform = MethodChannel('dev.mpx.keyboard');

  static ChannelKeyboardSource? _last;

  final MethodChannel _channel;
  void Function()? _onChange;
  bool _isClosed = false;

  @override
  set onChange(void Function()? listener) => _onChange = listener;

  @override
  Future<KeyboardReport?> read() async {
    try {
      return switch (await _channel.invokeMethod<Object?>('read')) {
        {'current': final current, 'all': final List<Object?> all} =>
          KeyboardReport(
            current: _tagOf(current),
            all: [for (final keyboard in all) ?_tagOf(keyboard)],
          ),
        _ => null,
      };
    } on MissingPluginException catch (error, stackTrace) {
      _report(error, stackTrace);
    } on PlatformException catch (error, stackTrace) {
      _report(error, stackTrace);
    }
    return null;
  }

  /// A tag as it is, or what Android says of one way to type: its mode, which
  /// may be a voice, and its language, which older keyboards give as a locale
  /// only.
  static String? _tagOf(Object? keyboard) => switch (keyboard) {
    final String tag => tag,
    {'mode': 'keyboard', 'tag': final String tag} when tag.isNotEmpty => tag,
    {'mode': 'keyboard', 'locale': final String locale} => locale,
    _ => null,
  };

  static void _report(Object error, StackTrace stackTrace) =>
      MpxDiagnostics.current.emit(
        MpxEventLevel.warning,
        KeyboardOp.readFailed,
        error: error,
        stackTrace: stackTrace,
      );

  Future<void> _heard(MethodCall call) async {
    if (call.method == 'changed') _onChange?.call();
  }

  @override
  void close() {
    if (_isClosed) return;
    _isClosed = true;
    _onChange = null;
    if (!identical(_last, this)) return;
    _last = null;
    _channel.setMethodCallHandler(null);
    unawaited(_end());
  }

  Future<void> _end() async {
    try {
      await _channel.invokeMethod<void>('close');
    } on MissingPluginException {
      // Nothing was watched; the first read told of it.
    }
  }
}
