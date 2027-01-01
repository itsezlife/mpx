/// The one test entrypoint of the package: every suite, in one process.
library;

import 'package:flutter_test/flutter_test.dart';

import 'models/repository_model_source_test.dart'
    as repository_model_source_test;
import 'models/speech_fetch_policy_test.dart' as speech_fetch_policy_test;
import 'models/speech_model_catalogue_test.dart' as speech_model_catalogue_test;
import 'models/speech_model_codec_test.dart' as speech_model_codec_test;
import 'models/speech_model_storage_test.dart' as speech_model_storage_test;
import 'models/speech_model_store_test.dart' as speech_model_store_test;

void main() {
  group('repository_model_source_test', repository_model_source_test.main);
  group('speech_fetch_policy_test', speech_fetch_policy_test.main);
  group('speech_model_catalogue_test', speech_model_catalogue_test.main);
  group('speech_model_codec_test', speech_model_codec_test.main);
  group('speech_model_storage_test', speech_model_storage_test.main);
  group('speech_model_store_test', speech_model_store_test.main);
}
