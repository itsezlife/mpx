# Changelog

## Unreleased

- Scenarios (`EditScenario`), the tool table and its limits per platform
  (`EditToolTable`, `EditReach`), behaviour presets (`EditPolicy`,
  `EditPolicyScope`), and the look's `EditorTokens`, `EditorLabels` and
  `EditorMotion`.
- `EditRender.still` makes a file from a source and an `EditRecipe` without a
  widget; `EditPreview` draws the same picture while the recipe changes. The
  geometry is drawn; a recipe with another edit fails with
  `EditRenderFailed.unsupportedEdit` until its tool is there.
- The crop without its view: `CropController`, its `CropPolicy` and
  `CropMotion` presets, and the `CropScene` a canvas draws.
- The video tools without their view: `VideoEditController` trims, mutes,
  picks a quality step, a cover and the still of an avatar on a
  `VideoSurface`, with the frames of its timeline (`VideoStrip`) and
  `VideoCoverPicker`. It tells the size of the result before sending and why
  finishing is refused. `VideoEditPolicy` has presets for Android and iOS;
  `VideoLadder` holds the quality steps.
- `EditorMemory` is where a host keeps the choices the editor opens with
  again, first the last video quality. `testing.dart` has a fake and a
  contract suite.
