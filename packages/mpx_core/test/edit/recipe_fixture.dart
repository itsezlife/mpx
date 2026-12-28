import 'package:mpx_core/mpx_core.dart';

/// A recipe that uses every field of every part.
abstract final class RecipeFixture {
  static const EditColor red = EditColor(0xFFFF0000);

  static EditRecipe full() => EditRecipe(
    source: const RecipeSource(
      MediaDimensions(1920, 1080),
      duration: Duration(milliseconds: 9876),
    ),
    geometry: GeometryPart(
      center: SourcePoint(900.25, 500.5),
      size: SourceSize(800, 600),
      angle: EditAngle.degrees(-12.3),
      quarterTurns: 3,
      mirrored: true,
      ratio: EditRatio(4, 3),
    ),
    adjust: AdjustPart(
      values: {for (final tool in AdjustTool.values) tool: 0.07},
      tints: {
        for (final range in AdjustTintRange.values)
          range: AdjustTint(red, intensity: 0.5),
      },
      blur: RegionalBlur(
        shape: RegionalBlurShape.linear,
        centerX: 0.4,
        centerY: 0.6,
        size: 0.35,
        falloff: 0.15,
        angle: EditAngle.degrees(90),
        intensity: 0.5,
      ),
      curves: ToneCurves(
        red: ToneCurve(const [0.1, 0.2, 0.5, 0.8, 0.9]),
        blue: ToneCurve(const [0, 0.25, 0.6, 0.75, 1]),
      ),
    ),
    paint: PaintPart([
      for (final brush in PaintBrush.values)
        PaintItem.stroke(
          brush: brush,
          color: const EditColor(0x8000FF00),
          size: 14.5,
          path: StrokePath([
            StrokePoint(-3.5, 10.25, width: 0.6),
            StrokePoint(20, 15.75, width: 0.85),
            StrokePoint(18, 40),
          ]),
        ),
      for (final kind in FigureKind.values)
        PaintItem.figure(
          kind: kind,
          box: _box(),
          rounding: 32,
          color: red,
          thickness: 6,
          filled: kind == FigureKind.star,
        ),
      PaintItem.bubble(
        box: _box(),
        tail: SourcePoint(300, 420),
        rounding: 32,
        color: red,
        thickness: 6,
        filled: true,
      ),
      PaintItem.arrow(
        tail: SourcePoint(10, 10),
        tip: SourcePoint(200, 300),
        bend: -0.2,
        headLength: 40,
        color: red,
        thickness: 6,
      ),
    ]),
    entities: EntitiesPart([
      EditEntity.text(
        id: const EntityId('t'),
        placement: EntityPlacement(
          center: SourcePoint(400, 300),
          scale: 1.25,
          angle: EditAngle.degrees(33),
          mirrored: true,
        ),
        text: 'Привет 🙂 x',
        pictures: [
          InlinePicture(
            start: 10,
            end: 11,
            content: const HostContentKey('emoji:1'),
          ),
        ],
        style: EntityTextStyle.semi,
        color: red,
        typeface: const TypefaceKey('mono'),
        align: EntityTextAlign.end,
        size: 1 / 9,
        maxWidth: 1900,
      ),
      EditEntity.host(
        id: const EntityId('h'),
        placement: EntityPlacement(center: SourcePoint(40, 30)),
        content: const HostContentKey('sticker:7'),
        hint: HostContentHint.sticker,
        baseSize: SourceSize(720, 720),
        animated: true,
      ),
      EditEntity.photo(
        id: const EntityId('p'),
        placement: EntityPlacement(center: SourcePoint(4, 3)),
        asset: RecipeAssetId('photo.jpg'),
        baseSize: SourceSize(640, 480),
      ),
    ]),
    cutout: CutoutPart(
      baseMask: RecipeAssetId('mask.png'),
      strokes: [
        for (final mode in MaskMode.values)
          MaskStroke(
            mode: mode,
            size: 30,
            path: StrokePath([StrokePoint(1, 2), StrokePoint(3, 4)]),
          ),
      ],
      outline: 0.25,
    ),
    video: VideoPart(
      trim: VideoTrim(
        const Duration(milliseconds: 1500),
        const Duration(microseconds: 7000001),
      ),
      muted: true,
      cover: VideoCover.image(RecipeAssetId('cover.jpg')),
      avatarStart: const Duration(seconds: 2),
    ),
  );

  static ShapeBox _box() => ShapeBox(
    center: SourcePoint(200, 210),
    radiusX: 80,
    radiusY: 60.5,
    angle: EditAngle.degrees(-170),
  );

  /// A motion that uses every field, over a video.
  static EditMotion motion({MotionPicture? picture}) => EditMotion(
    overlays: [
      MovingOverlay(
        loop: RecipeAssetId('duck.mpxf'),
        period: const Duration(milliseconds: 2017),
        frameRate: 30,
        center: SourcePoint(40.5, 30),
        size: SourceSize(120, 90.25),
        angle: EditAngle.degrees(-12.5),
        mirrored: true,
      ),
      MovingOverlay(
        loop: RecipeAssetId('cat.mpxf'),
        period: const Duration(seconds: 3),
        frameRate: 24,
        center: SourcePoint(400, 300),
        size: SourceSize(200, 200),
      ),
    ],
    above: RecipeAssetId('above.png'),
    picture: picture,
  );

  /// The frames of a photo with something moving over it.
  static MotionPicture picture() => MotionPicture(
    file: RecipeAssetId('picture.png'),
    size: const MediaDimensions(854, 480),
    duration: const Duration(seconds: 3),
  );
}
