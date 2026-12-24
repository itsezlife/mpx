/// Fakes, contract suites and checks for `mpx_editor`.
///
/// Opt-in: production entry points never export these, and production code
/// never imports them.
library;

export 'src/testing/edit_files_contract.dart';
export 'src/testing/editor_memory_contract.dart';
export 'src/testing/editor_text_check.dart';
export 'src/testing/fake_cutout_picture.dart';
export 'src/testing/fake_edit_files.dart';
export 'src/testing/fake_edit_text_panel.dart';
export 'src/testing/fake_editor_memory.dart';
export 'src/testing/fake_moving_content.dart';
