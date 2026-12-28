import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

import '../session/session_driver.dart';

/// Plays a surface over a session, without a widget.
final class SurfaceDriver {
  SurfaceDriver(
    this.session, {
    EditSlots slots = const EditSlots(),
    EditPolicy? policy,
  }) : surface = EditSurfaceController(
         session: session.session,
         slots: slots,
         policy: policy,
       ) {
    addTearDown(surface.dispose);
  }

  /// A surface whose session is open.
  static Future<SurfaceDriver> open({
    EditBrief brief = const EditBrief(tools: SessionDriver.photoTools),
    EditPlatform platform = EditPlatform.android,
    EditSlots slots = const EditSlots(),
    PixelEncoder? encoder,
    EditPolicy? policy,
  }) async {
    final driver = SurfaceDriver(
      SessionDriver(brief: brief, platform: platform, encoder: encoder),
      slots: slots,
      policy: policy,
    );
    await driver.session.session.loaded;
    return driver;
  }

  final SessionDriver session;
  final EditSurfaceController surface;

  /// Lets every movement end.
  void settle() {
    for (var i = 0; !surface.value.isResting; i++) {
      if (i > 100) fail('It never came to rest.');
      surface.advance(const Duration(milliseconds: 20));
    }
  }

  /// Enters [tool] and lets it come.
  void goInto(EditTool tool) {
    expect(surface.enter(tool), isTrue);
    settle();
    expect(surface.value.tool, tool);
  }
}
