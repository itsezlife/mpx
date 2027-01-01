/// The one test entrypoint of the package: every suite, in one process.
library;

import 'package:flutter_test/flutter_test.dart';

import 'clip/clip_speech_models_test.dart' as clip_speech_models_test;
import 'clip/clip_words_test.dart' as clip_words_test;
import 'clip/device_clip_recogniser_test.dart' as device_clip_recogniser_test;
import 'device/device_speech_test.dart' as device_speech_test;
import 'engine/speech_engine_policy_test.dart' as speech_engine_policy_test;
import 'engine/speech_engine_test.dart' as speech_engine_test;
import 'engine/speech_processor_test.dart' as speech_processor_test;
import 'language/language_watch_test.dart' as language_watch_test;
import 'language/speech_candidates_test.dart' as speech_candidates_test;
import 'language/speech_language_rules_test.dart' as speech_language_rules_test;
import 'language/speech_router_test.dart' as speech_router_test;
import 'live/device_record_recogniser_test.dart'
    as device_record_recogniser_test;
import 'live/heard_sound_test.dart' as heard_sound_test;
import 'live/live_speech_models_test.dart' as live_speech_models_test;
import 'live/live_speech_policy_test.dart' as live_speech_policy_test;
import 'models/repository_model_source_test.dart'
    as repository_model_source_test;
import 'models/speech_fetch_policy_test.dart' as speech_fetch_policy_test;
import 'models/speech_model_catalogue_test.dart' as speech_model_catalogue_test;
import 'models/speech_model_codec_test.dart' as speech_model_codec_test;
import 'models/speech_model_storage_test.dart' as speech_model_storage_test;
import 'models/speech_model_store_test.dart' as speech_model_store_test;
import 'sound/speech_meter_test.dart' as speech_meter_test;
import 'sound/speech_resampler_test.dart' as speech_resampler_test;

void main() {
  group('clip_speech_models_test', clip_speech_models_test.main);
  group('clip_words_test', clip_words_test.main);
  group('device_clip_recogniser_test', device_clip_recogniser_test.main);
  group('device_speech_test', device_speech_test.main);
  group('speech_engine_policy_test', speech_engine_policy_test.main);
  group('speech_engine_test', speech_engine_test.main);
  group('speech_processor_test', speech_processor_test.main);
  group('language_watch_test', language_watch_test.main);
  group('speech_candidates_test', speech_candidates_test.main);
  group('speech_language_rules_test', speech_language_rules_test.main);
  group('speech_router_test', speech_router_test.main);
  group('device_record_recogniser_test', device_record_recogniser_test.main);
  group('heard_sound_test', heard_sound_test.main);
  group('live_speech_models_test', live_speech_models_test.main);
  group('live_speech_policy_test', live_speech_policy_test.main);
  group('repository_model_source_test', repository_model_source_test.main);
  group('speech_fetch_policy_test', speech_fetch_policy_test.main);
  group('speech_model_catalogue_test', speech_model_catalogue_test.main);
  group('speech_model_codec_test', speech_model_codec_test.main);
  group('speech_model_storage_test', speech_model_storage_test.main);
  group('speech_model_store_test', speech_model_store_test.main);
  group('speech_meter_test', speech_meter_test.main);
  group('speech_resampler_test', speech_resampler_test.main);
}
