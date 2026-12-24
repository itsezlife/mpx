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
