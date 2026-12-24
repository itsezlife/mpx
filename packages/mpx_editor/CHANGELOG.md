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
- Painting without its toolbar: `PaintController` with strokes, an eraser and
  shapes, its `PaintPolicy` presets, and the paint in the render. A recipe with
  the blur brush is refused for now.
- Texts, host content and photos over the picture: `EntitiesController`, its
  `EntitiesPolicy` presets, and the `EntitiesScene` a canvas draws. The render
  draws them; host content comes through `RenderContent.entityPicture`. Every
  text is plain letters for now, and a picture inside a text is refused.
