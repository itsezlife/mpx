import 'package:mpx_core/src/diagnostics/mpx_event.dart';

/// The operations of `PlatformKeyboardLanguages`, category `keyboard`. None of
/// them carries a language.
enum KeyboardOp implements DiagnosticOp {
  /// The platform did not tell the languages of the keyboards (warning; the
  /// error). What was known stays.
  readFailed;

  @override
  String get category => 'keyboard';
}
