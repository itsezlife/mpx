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
- The crop: `CropController` with its `CropPolicy` and `CropMotion` presets,
  and `CropView`, which shows it and takes the gestures.
- `EditCanvas` shows the result, zooms it, and gives the gestures to the active
  tool, which meets `CanvasTool`.
- An example app with the crop on its own.
- Texts, host content and photos over the picture: `EntitiesController`, its
  `EntitiesPolicy` presets, and the `EntitiesScene` a canvas draws. The render
  draws them; host content comes through `RenderContent.entityPicture`. Every
  text is plain letters for now, and a picture inside a text is refused.
