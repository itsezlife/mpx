import 'dart:math' as math;

import 'package:mpx_speech/src/engine/speech_processor.dart';
import 'package:web/web.dart' as web;

/// A page is told a number and nothing else.
SpeechProcessor $readSpeechProcessor() => SpeechProcessor(
  cores: math.max(1, web.window.navigator.hardwareConcurrency),
);
