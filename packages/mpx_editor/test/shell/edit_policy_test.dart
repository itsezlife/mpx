import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart' show TypefaceKey;
import 'package:mpx_editor/mpx_editor.dart';

EditPolicy _on(
  EditPlatform platform, {
  EditWidthClass width = EditWidthClass.narrow,
  EditInputClass input = EditInputClass.touch,
}) => EditPolicy.forEnvironment(
  EditEnvironment(platform: platform, width: width, input: input),
);

void main() {
  test('undo and the discard prompts, per platform', () {
    const painted = {
      EditTool.brush,
      EditTool.shapes,
      EditTool.text,
      EditTool.stickers,
    };
    const coloured = {EditTool.adjust, EditTool.blur, EditTool.curves};

    for (final (platform, undo, onCancel, onClose) in [
      (
        EditPlatform.android,
        EditUndoScope.paint,
        {...coloured, ...painted},
        false,
      ),
      (EditPlatform.iOS, EditUndoScope.paint, <EditTool>{}, true),
      (EditPlatform.macOS, EditUndoScope.paint, <EditTool>{}, false),
      (EditPlatform.desktop, EditUndoScope.paint, <EditTool>{}, false),
      (EditPlatform.web, EditUndoScope.everywhere, <EditTool>{}, true),
    ]) {
      final policy = _on(platform);

      expect(policy.undo, undo, reason: platform.name);
      expect(policy.asksOnToolCancel, onCancel, reason: platform.name);
      expect(policy.asksOnClose, onClose, reason: platform.name);
    }
  });

  test('a browser keeps its own behaviour at any width and input', () {
    for (final width in EditWidthClass.values) {
      for (final input in EditInputClass.values) {
        final policy = _on(EditPlatform.web, width: width, input: input);

        expect(policy.environment.width, width);
        expect(policy.environment.input, input);
        expect(policy.undo, EditUndoScope.everywhere);
        expect(
          policy.toolsFor(EditScenario.attach, EditSourceKind.photo),
          contains(EditTool.adjust),
          reason: 'the desktop leaves it off',
        );
      }
    }
  });

  test('macOS behaves as a desktop and keeps its own reach', () {
    final policy = _on(EditPlatform.macOS);

    expect(
      policy,
      EditPolicy.$Desktop.copyWith(environment: policy.environment),
    );
    expect(policy.environment.platform, EditPlatform.macOS);
  });

  test('a host turns tools on and off', () {
    final policy = _on(EditPlatform.desktop).copyWith(
      turnedOn: {EditTool.wheel, EditTool.trim},
      turnedOff: {EditTool.stickers},
    );
    final tools = policy.toolsFor(EditScenario.attach, EditSourceKind.photo);

    expect(tools, contains(EditTool.wheel));
    expect(tools, isNot(contains(EditTool.trim)));
    expect(tools, isNot(contains(EditTool.stickers)));
  });

  test('texts are written in the typefaces of the host', () {
    const typefaces = EntityTypefaces({
      TypefaceKey('hand'): EntityTypeface(families: ['Own']),
    });
    for (final platform in EditPlatform.values) {
      final policy = _on(platform);
      expect(policy.session.entities, isNull, reason: platform.name);

      final preset = EntitiesPolicy.forEnvironment(policy.environment);
      final own = policy.copyWith(
        entities: () => preset.copyWith(typefaces: typefaces),
      );
      expect(own, isNot(policy));
      expect(own.session.entities?.typefaces, typefaces);
      expect(own.session.entities?.menu, preset.menu);
      expect(own.copyWith(entities: () => null), policy);
    }
  });

  test('the video tools behave as the platform does, or as the host says', () {
    for (final (platform, preset) in [
      (EditPlatform.android, VideoEditPolicy.$Android),
      (EditPlatform.iOS, VideoEditPolicy.$IOS),
      (EditPlatform.macOS, VideoEditPolicy.$Desktop),
    ]) {
      final policy = _on(platform);
      expect(policy.session.videoHere, preset, reason: platform.name);

      final own = policy.copyWith(video: () => preset.copyWith(playSlop: 7));
      expect(own, isNot(policy));
      expect(own.session.videoHere?.playSlop, 7);
      expect(own.copyWith(video: () => null), policy);
    }
  });
}
