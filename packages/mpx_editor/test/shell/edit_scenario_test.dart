import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

void main() {
  test('only a wallpaper keeps a photo from becoming a video', () {
    for (final (scenario, photoMoves) in [
      (EditScenario.attach, true),
      (EditScenario.replace, true),
      (EditScenario.avatar, true),
      (EditScenario.wallpaper, false),
    ]) {
      final policy = EditPolicy.forEnvironment(
        const EditEnvironment(
          platform: EditPlatform.android,
          width: EditWidthClass.narrow,
          input: EditInputClass.touch,
        ),
      );
      expect(
        policy.briefFor(scenario, EditSourceKind.photo).photoMoves,
        photoMoves,
        reason: scenario.name,
      );
    }
  });

  test('avatarCropOnly is what a host could write itself', () {
    // Written out on purpose: only what the package exports.
    // ignore: use_named_constants
    const mine = EditScenario(
      name: 'avatarCropOnly',
      tools: EditToolTable.everywhere({
        EditSourceKind.photo: EditToolRow(
          on: {EditTool.frame, EditTool.turn, EditTool.mirror},
        ),
      }),
      frame: CropFrame.locked(ratio: 1, shape: CropShape.ellipse()),
      output: OutputSpec(maxSide: 800),
      alwaysResult: true,
    );

    expect(mine, EditScenario.avatarCropOnly);
  });

  test('scenarios are equal by value', () {
    final copy = EditScenario.sticker.copyWith();

    expect(copy, isNot(same(EditScenario.sticker)));
    expect(copy, EditScenario.sticker);
    expect(copy.hashCode, EditScenario.sticker.hashCode);
  });

  test('a host sets the ratio, shape and size of its own crop', () {
    final banner = EditScenario.avatarCropOnly.copyWith(
      name: 'banner',
      frame: const CropFrame.locked(ratio: 3),
      output: const OutputSpec(maxSide: 1500),
    );

    expect(banner.frame.ratio, 3);
    expect(banner.frame.shape, const CropShape.rect());
    expect(banner.output.maxSide, 1500);
    expect(banner.tools, EditScenario.avatarCropOnly.tools);
    expect(banner, isNot(EditScenario.avatarCropOnly));
  });

  test('frames: free for attach, replace and wallpaper, else 1:1', () {
    for (final scenario in [
      EditScenario.attach,
      EditScenario.replace,
      EditScenario.wallpaper,
    ]) {
      expect(scenario.frame.isLocked, isFalse, reason: scenario.name);
    }
    expect(
      EditScenario.avatar.frame,
      const CropFrame.locked(ratio: 1, shape: CropShape.ellipse()),
    );
    expect(
      EditScenario.sticker.frame,
      const CropFrame.locked(ratio: 1, shape: CropShape.roundedRect(0.125)),
    );
  });

  test('a message photo is 1280, or 2560 in high quality', () {
    for (final scenario in [EditScenario.attach, EditScenario.replace]) {
      expect(scenario.outputFor(const ExportSettings()).maxSide, 1280);
      expect(
        scenario.outputFor(const ExportSettings(photoHd: true)).maxSide,
        2560,
      );
    }
  });

  test('without a high quality output the choice changes nothing', () {
    expect(
      EditScenario.avatar.outputFor(const ExportSettings(photoHd: true)),
      EditScenario.avatar.output,
    );
  });

  test('an avatar is at most 800 and its frame is only a hint', () {
    expect(EditScenario.avatar.output.maxSide, 800);
    expect(EditScenario.avatar.output.clip, isNull);
    expect(
      EditScenario.avatar.limits.maxDuration,
      const Duration(milliseconds: 9600),
    );
    expect(EditScenario.avatar.limits.alwaysMuted, isTrue);
  });

  test('a sticker is exactly 512, transparent and cut round', () {
    final output = EditScenario.sticker.output;
    final limits = EditScenario.sticker.limits;

    expect(output.maxSide, 512);
    expect(output.upscale, isTrue);
    expect(output.alpha, isTrue);
    expect(output.clip, const OutputClip.roundedRect(0.125));
    expect(limits.minDuration, const Duration(milliseconds: 800));
    expect(limits.maxDuration, const Duration(seconds: 3));
    expect(limits.maxBytes, 261120);
    expect(
      EditPolicy.$Android
          .briefFor(EditScenario.sticker, EditSourceKind.photo)
          .maxBytes,
      261120,
      reason: 'the still is held to it, too',
    );
  });

  test('what a video is held to, per scenario and platform', () {
    const host = 50 * 1024 * 1024;
    for (final (scenario, policy, hasCover, hasAvatarStart, isMuted) in [
      (EditScenario.attach, EditPolicy.$Android, true, false, false),
      (EditScenario.attach, EditPolicy.$IOS, true, false, false),
      (EditScenario.replace, EditPolicy.$Android, true, false, false),
      // Its play handle chooses the still: no cover beside it.
      (EditScenario.avatar, EditPolicy.$Android, false, true, true),
      (EditScenario.avatar, EditPolicy.$IOS, false, true, true),
    ]) {
      final reason = '${scenario.name} ${policy.environment.platform.name}';
      final limits = scenario.limits;
      final own = policy.briefFor(scenario, EditSourceKind.video).videoLimits;
      final bounded = policy
          .briefFor(
            scenario.copyWith(limits: limits.copyWith(uploadLimit: host)),
            EditSourceKind.video,
          )
          .videoLimits;

      expect(own.uploadLimit, isNull, reason: reason);
      expect(bounded.uploadLimit, host, reason: reason);
      expect(own.maxDuration, limits.maxDuration, reason: reason);
      expect(own.hasCover, hasCover, reason: reason);
      expect(own.hasAvatarStart, hasAvatarStart, reason: reason);
      expect(own.alwaysMuted, isMuted, reason: reason);
    }
    expect(
      EditPolicy.$Android
          .briefFor(EditScenario.sticker, EditSourceKind.photo)
          .videoLimits
          .uploadLimit,
      isNull,
      reason: "a still's bytes are not the host's upload limit",
    );
  });

  test('only message media may end without a result', () {
    expect(
      {
        for (final scenario in [
          EditScenario.attach,
          EditScenario.replace,
          EditScenario.avatar,
          EditScenario.avatarCropOnly,
          EditScenario.sticker,
          EditScenario.wallpaper,
        ])
          if (!scenario.alwaysResult) scenario.name,
      },
      {'attach', 'replace'},
    );
  });
}
