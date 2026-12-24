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
- The colour tools without their view: `AdjustController` and its
  `AdjustPolicy` presets. `EditPreview` and `EditRender.still` draw exposure,
  contrast, saturation, warmth, fade, highlights, shadows, vignette, grain and
  tints in one shader; curves, blur, sharpen, enhance and skin are still
  refused.
- Needs Flutter 3.41 or later.
