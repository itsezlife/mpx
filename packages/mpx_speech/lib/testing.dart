/// Fakes and contract suites for the seams of `mpx_speech`.
///
/// Opt-in: production entry points never export these, and production code
/// never imports them.
library;

export 'src/testing/fake_speech_engine.dart';
export 'src/testing/fake_speech_model_source.dart';
export 'src/testing/fake_speech_model_storage.dart';
export 'src/testing/speech_model_storage_contract.dart';
