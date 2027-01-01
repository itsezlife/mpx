import 'package:test/test.dart';

import 'binding/tinyasr_symbols_test.dart' as tinyasr_symbols_test;
import 'library/tinyasr_cpu_test.dart' as tinyasr_cpu_test;
import 'library/tinyasr_library_test.dart' as tinyasr_library_test;
import 'library/tinyasr_models_test.dart' as tinyasr_models_test;
import 'library/tinylid_model_test.dart' as tinylid_model_test;
import 'native/android_ndk_test.dart' as android_ndk_test;
import 'native/artifact_check_test.dart' as artifact_check_test;
import 'native/assemble_manifest_test.dart' as assemble_manifest_test;
import 'native/build_environment_test.dart' as build_environment_test;
import 'native/delivery_plan_test.dart' as delivery_plan_test;
import 'native/export_check_test.dart' as export_check_test;
import 'native/hook_build_test.dart' as hook_build_test;
import 'native/manifest_entry_test.dart' as manifest_entry_test;
import 'native/prebuilt_download_test.dart' as prebuilt_download_test;
import 'native/prebuilt_manifest_test.dart' as prebuilt_manifest_test;
import 'native/rebuild_inputs_test.dart' as rebuild_inputs_test;
import 'native/source_hash_test.dart' as source_hash_test;
import 'native/tinyasr_target_test.dart' as tinyasr_target_test;
import 'native/verify_artifact_test.dart' as verify_artifact_test;
import 'native/web_build_test.dart' as web_build_test;
import 'native/web_threads_command_test.dart' as web_threads_command_test;
import 'recognizer/fake_tinyasr_test.dart' as fake_tinyasr_test;
import 'recognizer/tinyasr_recognizer_test.dart' as tinyasr_recognizer_test;

void main() {
  group('binding/tinyasr_symbols_test.dart', tinyasr_symbols_test.main);
  group('library/tinyasr_cpu_test.dart', tinyasr_cpu_test.main);
  group('library/tinyasr_library_test.dart', tinyasr_library_test.main);
  group('library/tinyasr_models_test.dart', tinyasr_models_test.main);
  group('library/tinylid_model_test.dart', tinylid_model_test.main);
  group('native/android_ndk_test.dart', android_ndk_test.main);
  group('native/artifact_check_test.dart', artifact_check_test.main);
  group('native/assemble_manifest_test.dart', assemble_manifest_test.main);
  group('native/build_environment_test.dart', build_environment_test.main);
  group('native/delivery_plan_test.dart', delivery_plan_test.main);
  group('native/export_check_test.dart', export_check_test.main);
  group('native/hook_build_test.dart', hook_build_test.main);
  group('native/manifest_entry_test.dart', manifest_entry_test.main);
  group('native/prebuilt_download_test.dart', prebuilt_download_test.main);
  group('native/prebuilt_manifest_test.dart', prebuilt_manifest_test.main);
  group('native/rebuild_inputs_test.dart', rebuild_inputs_test.main);
  group('native/source_hash_test.dart', source_hash_test.main);
  group('native/tinyasr_target_test.dart', tinyasr_target_test.main);
  group('native/verify_artifact_test.dart', verify_artifact_test.main);
  group('native/web_build_test.dart', web_build_test.main);
  group('native/web_threads_command_test.dart', web_threads_command_test.main);
  group('recognizer/fake_tinyasr_test.dart', fake_tinyasr_test.main);
  group(
    'recognizer/tinyasr_recognizer_test.dart',
    tinyasr_recognizer_test.main,
  );
}
