/// The stored form of an edit recipe, and of the export settings and the
/// motion beside it: what a host keeps with a draft and what preparation is handed, read back
/// after a restart.
///
/// The form is a JSON-safe map ([EditRecipeCodec], [ExportSettingsCodec],
/// [EditMotionCodec]); [EditRecipeBytesCodec] is the same map as UTF-8 JSON, for a host that
/// stores a recipe without looking into it.
///
/// ## Envelope
///
/// | Key | Value |
/// |---|---|
/// | `v` | the envelope's version |
/// | `source` | `width`, `height` in pixels; `durationUs` when known |
/// | `geometry`, `adjust`, `paint`, `entities`, `cutout`, `video` | a part's map with its own `v`; left out when the part is absent |
///
/// ## Parts
///
/// | Part | Keys |
/// |---|---|
/// | `geometry` | `x`, `y`, `width`, `height`, `angle`, `quarterTurns`, `mirrored`; `ratio` as `[width, height]` |
/// | `adjust` | `values` by tool name; `tints` by range name, each `color`, `intensity`; `blur`: `shape`, `centerX`, `centerY`, `size`, `falloff`, `angle`, `intensity`; `curves` by channel name, each five levels |
/// | `paint` | `items`, each with its `type` (below) |
/// | `entities` | `items`, each `type`, `id`, `x`, `y`, `scale`, `angle`, `mirrored` and its own keys (below) |
/// | `cutout` | `baseMask`; `strokes`, each `mode`, `size`, `points`; `outline` |
/// | `video` | `trim`: `startUs`, `endUs`; `muted`; `cover`: `frameUs` or `image`; `avatarStartUs` |
///
/// | Item `type` | Keys |
/// |---|---|
/// | `stroke` | `brush`, `color`, `size`, `points` |
/// | `figure` | `kind`, box, `color`, `thickness`, `filled`, `rounding` |
/// | `bubble` | box, `tailX`, `tailY`, `color`, `thickness`, `filled`, `rounding` |
/// | `arrow` | `tailX`, `tailY`, `tipX`, `tipY`, `bend`, `headLength`, `color`, `thickness` |
/// | `text` | `text`, `pictures` (each `start`, `end`, `content`), `style`, `color`, `typeface`, `align`, `size`, `maxWidth` |
/// | `host` | `content`, `hint`, `width`, `height`, `animated` |
/// | `photo` | `asset`, `width`, `height` |
///
/// A box is `x`, `y`, `radiusX`, `radiusY`, `angle`.
///
/// ## Encoding
///
/// Every number is an integer, so nothing is lost or spelled in two ways:
///
/// - a length in source pixels, in 1/64 of a pixel;
/// - an angle, in 1/4096 of a degree;
/// - a fraction or a scale, in 1/100000;
/// - a time, in microseconds (keys ending in `Us`);
/// - a colour, as `0xAARRGGBB`.
///
/// `points` is one flat list, three integers a point: x, y and the width
/// factor in 1/256, each as the step from the point before (the first from
/// zero). Steps are short where coordinates are long, which halves a long
/// drawing.
///
/// Enums are stored by name. An absent value's key is left out, and keys come
/// in a fixed order, so equal recipes encode to equal bytes: a digest of them
/// can key a cache.
///
/// ## Decoding
///
/// All or nothing: a recipe that does not read in full is not applied in
/// part. A missing required key, an unknown key or name, a value of the wrong
/// type or outside its range each fail with a [FormatException] whose message
/// names the field by its path (`paint.items[3].points`) and never holds the
/// user's content. A version newer than this code fails with its subtype,
/// [RecipeVersionException].
///
/// Whether the files a recipe names still exist is not the codec's to know:
/// `RestoredRecipe.read` asks that too, and answers with a value instead of
/// an exception.
///
/// ## Versioning
///
/// The envelope and each part carry a version of their own, all 1 today. A
/// change an older reader would misread raises the version of the part it is
/// in; a later reader keeps reading the earlier forms.
library;

import 'dart:convert';

import 'package:mpx_core/src/edit/adjust_part.dart';
import 'package:mpx_core/src/edit/cutout_part.dart';
import 'package:mpx_core/src/edit/edit_color.dart';
import 'package:mpx_core/src/edit/edit_grid.dart';
import 'package:mpx_core/src/edit/edit_motion.dart';
import 'package:mpx_core/src/edit/edit_recipe.dart';
import 'package:mpx_core/src/edit/entities_part.dart';
import 'package:mpx_core/src/edit/export_settings.dart';
import 'package:mpx_core/src/edit/geometry_part.dart';
import 'package:mpx_core/src/edit/paint_part.dart';
import 'package:mpx_core/src/edit/recipe_keys.dart';
import 'package:mpx_core/src/edit/source_space.dart';
import 'package:mpx_core/src/edit/stroke_path.dart';
import 'package:mpx_core/src/edit/video_part.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/preparation/compression_preset.dart';

/// An [EditRecipe] to and from its stored map (see the library docs).
final class EditRecipeCodec extends Codec<EditRecipe, Map<String, Object?>> {
  /// The codec.
  const EditRecipeCodec();

  /// The envelope version every map written carries.
  static const int version = _version;

  @override
  Converter<EditRecipe, Map<String, Object?>> get encoder =>
      const _RecipeEncoder();

  @override
  Converter<Map<String, Object?>, EditRecipe> get decoder =>
      const _RecipeDecoder();
}

/// An [EditRecipe] to and from bytes: [EditRecipeCodec]'s map as UTF-8 JSON.
final class EditRecipeBytesCodec extends Codec<EditRecipe, List<int>> {
  /// The codec.
  const EditRecipeBytesCodec();

  @override
  Converter<EditRecipe, List<int>> get encoder => const _BytesEncoder();

  @override
  Converter<List<int>, EditRecipe> get decoder => const _BytesDecoder();
}

/// An [ExportSettings] to and from its stored map: `v`, `videoStep` (a
/// [CompressionPreset] by name, left out when none was chosen), `photoHd`,
/// `cornerRadius` (a fraction, left out when none was chosen).
/// It fails as [EditRecipeCodec] does.
final class ExportSettingsCodec
    extends Codec<ExportSettings, Map<String, Object?>> {
  /// The codec.
  const ExportSettingsCodec();

  /// The version every map written carries.
  static const int version = _version;

  @override
  Converter<ExportSettings, Map<String, Object?>> get encoder =>
      const _SettingsEncoder();

  @override
  Converter<Map<String, Object?>, ExportSettings> get decoder =>
      const _SettingsDecoder();
}

/// An [EditMotion] to and from its stored map. It fails as [EditRecipeCodec]
/// does, and writes numbers as that does.
///
/// | Value | Keys |
/// |---|---|
/// | [EditMotion] | `v`; `overlays`, the lowest first; `above`, a file name, and `picture`, each left out when absent |
/// | [MovingOverlay] | `loop` (a file name), `periodUs`, `frameRate`, `x`, `y`, `width`, `height`, `angle`, `mirrored` |
/// | [MotionPicture] | `file` (a file name), `width`, `height` in pixels, `durationUs`, `frameRate` |
final class EditMotionCodec extends Codec<EditMotion, Map<String, Object?>> {
  /// The codec.
  const EditMotionCodec();

  /// The version every map written carries.
  static const int version = _version;

  @override
  Converter<EditMotion, Map<String, Object?>> get encoder =>
      const _MotionEncoder();

  @override
  Converter<Map<String, Object?>, EditMotion> get decoder =>
      const _MotionDecoder();
}

/// The input was written by a newer version than this code reads.
///
/// Apart from other format errors because nothing is damaged: the app went
/// back a version.
final class RecipeVersionException extends FormatException {
  /// Creates the exception for [version] found under [field].
  const RecipeVersionException(this.field, this.version)
    : super('Newer version $version under "$field"');

  /// The path of the version's key.
  final String field;

  /// The version found.
  final int version;
}

/// The version of the envelope, of each part, of the settings and of the
/// motion. They start
/// together and are raised apart: the first that differs gets a constant of
/// its own.
const int _version = 1;

/// Keys of the stored maps, shared by both directions.
abstract final class _Key {
  static const String version = 'v';
  static const String type = 'type';

  // The envelope.
  static const String source = 'source';
  static const String durationUs = 'durationUs';
  static const String geometry = 'geometry';
  static const String adjust = 'adjust';
  static const String paint = 'paint';
  static const String entities = 'entities';
  static const String cutout = 'cutout';
  static const String video = 'video';

  // Shared by several values.
  static const String x = 'x';
  static const String y = 'y';
  static const String width = 'width';
  static const String height = 'height';
  static const String angle = 'angle';
  static const String mirrored = 'mirrored';
  static const String color = 'color';
  static const String size = 'size';
  static const String intensity = 'intensity';
  static const String items = 'items';
  static const String points = 'points';
  static const String content = 'content';

  // Geometry.
  static const String quarterTurns = 'quarterTurns';
  static const String ratio = 'ratio';

  // Adjust.
  static const String values = 'values';
  static const String tints = 'tints';
  static const String blur = 'blur';
  static const String shape = 'shape';
  static const String centerX = 'centerX';
  static const String centerY = 'centerY';
  static const String falloff = 'falloff';
  static const String curves = 'curves';

  // Paint.
  static const String brush = 'brush';
  static const String kind = 'kind';
  static const String radiusX = 'radiusX';
  static const String radiusY = 'radiusY';
  static const String thickness = 'thickness';
  static const String filled = 'filled';
  static const String rounding = 'rounding';
  static const String tailX = 'tailX';
  static const String tailY = 'tailY';
  static const String tipX = 'tipX';
  static const String tipY = 'tipY';
  static const String bend = 'bend';
  static const String headLength = 'headLength';

  // Entities.
  static const String id = 'id';
  static const String scale = 'scale';
  static const String text = 'text';
  static const String pictures = 'pictures';
  static const String start = 'start';
  static const String end = 'end';
  static const String style = 'style';
  static const String typeface = 'typeface';
  static const String align = 'align';
  static const String maxWidth = 'maxWidth';
  static const String hint = 'hint';
  static const String animated = 'animated';
  static const String asset = 'asset';

  // Cutout.
  static const String baseMask = 'baseMask';
  static const String strokes = 'strokes';
  static const String mode = 'mode';
  static const String outline = 'outline';

  // Video.
  static const String trim = 'trim';
  static const String startUs = 'startUs';
  static const String endUs = 'endUs';
  static const String muted = 'muted';
  static const String cover = 'cover';
  static const String frameUs = 'frameUs';
  static const String image = 'image';
  static const String avatarStartUs = 'avatarStartUs';

  // Export settings.
  static const String videoStep = 'videoStep';
  static const String cornerRadius = 'cornerRadius';
  static const String photoHd = 'photoHd';

  // Motion.
  static const String overlays = 'overlays';
  static const String loop = 'loop';
  static const String periodUs = 'periodUs';
  static const String frameRate = 'frameRate';
  static const String above = 'above';
  static const String picture = 'picture';
  static const String file = 'file';
}

/// The `type` names of paint items and entities.
abstract final class _Type {
  static const String stroke = 'stroke';
  static const String figure = 'figure';
  static const String bubble = 'bubble';
  static const String arrow = 'arrow';
  static const String text = 'text';
  static const String host = 'host';
  static const String photo = 'photo';
}

// --- Encoding ----------------------------------------------------------------

final class _RecipeEncoder extends Converter<EditRecipe, Map<String, Object?>> {
  const _RecipeEncoder();

  @override
  Map<String, Object?> convert(EditRecipe input) => {
    _Key.version: _version,
    _Key.source: {
      _Key.width: input.source.size.width,
      _Key.height: input.source.size.height,
      _Key.durationUs: ?input.source.duration?.inMicroseconds,
    },
    if (input.geometry case final part?) _Key.geometry: _geometry(part),
    if (input.adjust case final part?) _Key.adjust: _adjust(part),
    if (input.paint case final part?)
      _Key.paint: {
        _Key.version: _version,
        _Key.items: [for (final item in part.items) _paintItem(item)],
      },
    if (input.entities case final part?)
      _Key.entities: {
        _Key.version: _version,
        _Key.items: [for (final entity in part.entities) _entity(entity)],
      },
    if (input.cutout case final part?) _Key.cutout: _cutout(part),
    if (input.video case final part?) _Key.video: _video(part),
  };

  static Map<String, Object?> _geometry(GeometryPart part) => {
    _Key.version: _version,
    ..._point(part.center),
    ..._size(part.size),
    _Key.angle: _angle(part.angle),
    _Key.quarterTurns: part.quarterTurns,
    _Key.mirrored: part.mirrored,
    if (part.ratio case EditRatio(:final width, :final height))
      _Key.ratio: [width, height],
  };

  static Map<String, Object?> _adjust(AdjustPart part) => {
    _Key.version: _version,
    if (part.values.isNotEmpty)
      _Key.values: {
        for (final MapEntry(:key, :value) in part.values.entries)
          key.name: _fraction(value),
      },
    if (part.tints.isNotEmpty)
      _Key.tints: {
        for (final MapEntry(:key, :value) in part.tints.entries)
          key.name: {
            _Key.color: value.color.argb,
            _Key.intensity: _fraction(value.intensity),
          },
      },
    if (part.blur case final blur?)
      _Key.blur: {
        _Key.shape: blur.shape.name,
        _Key.centerX: _fraction(blur.centerX),
        _Key.centerY: _fraction(blur.centerY),
        _Key.size: _fraction(blur.size),
        _Key.falloff: _fraction(blur.falloff),
        _Key.angle: _angle(blur.angle),
        _Key.intensity: _fraction(blur.intensity),
      },
    if (!part.curves.isIdentity)
      _Key.curves: {
        for (final channel in CurveChannel.values)
          if (part.curves.of(channel) case final curve when !curve.isIdentity)
            channel.name: [for (final level in curve.levels) _fraction(level)],
      },
  };

  static Map<String, Object?> _paintItem(PaintItem item) => switch (item) {
    PaintItem$Stroke() => {
      _Key.type: _Type.stroke,
      _Key.brush: item.brush.name,
      _Key.color: item.color.argb,
      _Key.size: _length(item.size),
      _Key.points: _points(item.path),
    },
    PaintShape$Figure() => {
      _Key.type: _Type.figure,
      _Key.kind: item.kind.name,
      ..._box(item.box),
      _Key.color: item.color.argb,
      _Key.thickness: _length(item.thickness),
      _Key.filled: item.filled,
      _Key.rounding: _length(item.rounding),
    },
    PaintShape$Bubble() => {
      _Key.type: _Type.bubble,
      ..._box(item.box),
      _Key.tailX: _length(item.tail.x),
      _Key.tailY: _length(item.tail.y),
      _Key.color: item.color.argb,
      _Key.thickness: _length(item.thickness),
      _Key.filled: item.filled,
      _Key.rounding: _length(item.rounding),
    },
    PaintShape$Arrow() => {
      _Key.type: _Type.arrow,
      _Key.tailX: _length(item.tail.x),
      _Key.tailY: _length(item.tail.y),
      _Key.tipX: _length(item.tip.x),
      _Key.tipY: _length(item.tip.y),
      _Key.bend: _fraction(item.bend),
      _Key.headLength: _length(item.headLength),
      _Key.color: item.color.argb,
      _Key.thickness: _length(item.thickness),
    },
  };

  static Map<String, Object?> _entity(EditEntity entity) => {
    _Key.type: switch (entity) {
      EditEntity$Text() => _Type.text,
      EditEntity$Host() => _Type.host,
      EditEntity$Photo() => _Type.photo,
    },
    _Key.id: entity.id.value,
    ..._point(entity.placement.center),
    _Key.scale: _fraction(entity.placement.scale),
    _Key.angle: _angle(entity.placement.angle),
    _Key.mirrored: entity.placement.mirrored,
    ...switch (entity) {
      EditEntity$Text() => {
        _Key.text: entity.text,
        if (entity.pictures.isNotEmpty)
          _Key.pictures: [
            for (final picture in entity.pictures)
              {
                _Key.start: picture.start,
                _Key.end: picture.end,
                _Key.content: picture.content.value,
              },
          ],
        _Key.style: entity.style.name,
        _Key.color: entity.color.argb,
        _Key.typeface: entity.typeface.value,
        _Key.align: entity.align.name,
        _Key.size: _fraction(entity.size),
        _Key.maxWidth: _length(entity.maxWidth),
      },
      EditEntity$Host() => {
        _Key.content: entity.content.value,
        _Key.hint: entity.hint.name,
        ..._size(entity.baseSize),
        _Key.animated: entity.animated,
      },
      EditEntity$Photo() => {
        _Key.asset: entity.asset.value,
        ..._size(entity.baseSize),
      },
    },
  };

  static Map<String, Object?> _cutout(CutoutPart part) => {
    _Key.version: _version,
    _Key.baseMask: ?part.baseMask?.value,
    if (part.strokes.isNotEmpty)
      _Key.strokes: [
        for (final stroke in part.strokes)
          {
            _Key.mode: stroke.mode.name,
            _Key.size: _length(stroke.size),
            _Key.points: _points(stroke.path),
          },
      ],
    _Key.outline: _fraction(part.outline),
  };

  static Map<String, Object?> _video(VideoPart part) => {
    _Key.version: _version,
    if (part.trim case VideoTrim(:final start, :final end))
      _Key.trim: {
        _Key.startUs: start.inMicroseconds,
        _Key.endUs: end.inMicroseconds,
      },
    _Key.muted: part.muted,
    _Key.cover: ?switch (part.cover) {
      VideoCover$Frame(:final time) => {_Key.frameUs: time.inMicroseconds},
      VideoCover$Image(:final asset) => {_Key.image: asset.value},
      null => null,
    },
    _Key.avatarStartUs: ?part.avatarStart?.inMicroseconds,
  };

  static Map<String, Object?> _point(SourcePoint point) => {
    _Key.x: _length(point.x),
    _Key.y: _length(point.y),
  };

  static Map<String, Object?> _size(SourceSize size) => {
    _Key.width: _length(size.width),
    _Key.height: _length(size.height),
  };

  static Map<String, Object?> _box(ShapeBox box) => {
    ..._point(box.center),
    _Key.radiusX: _length(box.radiusX),
    _Key.radiusY: _length(box.radiusY),
    _Key.angle: _angle(box.angle),
  };

  static List<int> _points(StrokePath path) {
    final steps = <int>[];
    var (lastX, lastY, lastWidth) = (0, 0, 0);
    for (final point in path.points) {
      final x = EditGrid.lengthUnits(point.x);
      final y = EditGrid.lengthUnits(point.y);
      final width = EditGrid.widthUnits(point.width);
      steps
        ..add(x - lastX)
        ..add(y - lastY)
        ..add(width - lastWidth);
      (lastX, lastY, lastWidth) = (x, y, width);
    }
    return steps;
  }

  static int _length(double length) => EditGrid.lengthUnits(length);

  static int _angle(EditAngle angle) => EditGrid.angleUnits(angle.degrees);

  static int _fraction(double fraction) => EditGrid.fractionUnits(fraction);
}

final class _BytesEncoder extends Converter<EditRecipe, List<int>> {
  const _BytesEncoder();

  @override
  List<int> convert(EditRecipe input) =>
      utf8.encode(jsonEncode(const _RecipeEncoder().convert(input)));
}

final class _SettingsEncoder
    extends Converter<ExportSettings, Map<String, Object?>> {
  const _SettingsEncoder();

  @override
  Map<String, Object?> convert(ExportSettings input) => {
    _Key.version: _version,
    _Key.videoStep: ?input.videoStep?.name,
    _Key.photoHd: input.photoHd,
    _Key.cornerRadius: ?switch (input.cornerRadius) {
      final radius? => EditGrid.fractionUnits(radius),
      null => null,
    },
  };
}

// --- Decoding ----------------------------------------------------------------

final class _RecipeDecoder extends Converter<Map<String, Object?>, EditRecipe> {
  const _RecipeDecoder();

  @override
  EditRecipe convert(Map<String, Object?> input) {
    final read = _Read.versioned(input, '');
    final recipe = EditRecipe(
      source: _source(read.object(_Key.source)),
      geometry: read.part(_Key.geometry, _geometry),
      adjust: read.part(_Key.adjust, _adjust),
      paint: read.part(_Key.paint, _paint),
      entities: read.part(_Key.entities, _entities),
      cutout: read.part(_Key.cutout, _cutout),
      video: read.part(_Key.video, _video),
    );
    read.close();
    return recipe;
  }

  static RecipeSource _source(_Read read) {
    final source = RecipeSource(
      MediaDimensions(
        read.integer(_Key.width, min: 1),
        read.integer(_Key.height, min: 1),
      ),
      duration: read.optionalTime(_Key.durationUs),
    );
    read.close();
    return source;
  }

  static GeometryPart _geometry(_Read read) => GeometryPart(
    center: _point(read),
    size: _size(read),
    angle: read.angle(_Key.angle),
    quarterTurns: read.integer(_Key.quarterTurns, min: 0, max: 3),
    mirrored: read.flag(_Key.mirrored),
    ratio: switch (read.optionalIntegers(_Key.ratio)) {
      null => null,
      [final width, final height] when width > 0 && height > 0 => EditRatio(
        width,
        height,
      ),
      _ => throw read.error(_Key.ratio, 'Expected two positive integers'),
    },
  );

  static AdjustPart _adjust(_Read read) => AdjustPart(
    values: switch (read.optionalObject(_Key.values)) {
      final values? => values.byNames(
        AdjustTool.values,
        (tool) =>
            values.optionalFraction(tool.name, min: tool.min, max: tool.max),
      ),
      null => const {},
    },
    tints: switch (read.optionalObject(_Key.tints)) {
      final tints? => tints.byNames(
        AdjustTintRange.values,
        (range) => switch (tints.optionalObject(range.name)) {
          final tint? => _tint(tint),
          null => null,
        },
      ),
      null => const {},
    },
    blur: switch (read.optionalObject(_Key.blur)) {
      final blur? => _blur(blur),
      null => null,
    },
    curves: switch (read.optionalObject(_Key.curves)) {
      final curves? => _curves(curves),
      null => null,
    },
  );

  static AdjustTint _tint(_Read read) {
    final tint = AdjustTint(
      read.color(_Key.color),
      intensity: read.fraction(_Key.intensity, max: 1),
    );
    read.close();
    return tint;
  }

  static RegionalBlur _blur(_Read read) {
    final falloff = read.fraction(_Key.falloff, min: RegionalBlur.minFalloff);
    final blur = RegionalBlur(
      shape: read.byName(RegionalBlurShape.values, _Key.shape),
      centerX: read.fraction(_Key.centerX, max: 1),
      centerY: read.fraction(_Key.centerY, max: 1),
      size: read.fraction(_Key.size, min: falloff + RegionalBlur.minEdge),
      falloff: falloff,
      angle: read.angle(_Key.angle),
      intensity: read.fraction(_Key.intensity, max: 1),
    );
    read.close();
    return blur;
  }

  static ToneCurves _curves(_Read read) {
    final curves = read.byNames(
      CurveChannel.values,
      (channel) => switch (read.optionalIntegers(channel.name)) {
        null => null,
        final levels
            when levels.length == ToneLevel.values.length &&
                levels.every(
                  (level) => level >= 0 && level <= EditGrid.fractionUnits(1),
                ) =>
          ToneCurve([for (final level in levels) EditGrid.fractionOf(level)]),
        _ => throw read.error(channel.name, 'Expected five levels in range'),
      },
    );
    return ToneCurves(
      all: curves[CurveChannel.all] ?? ToneCurve.linear,
      red: curves[CurveChannel.red] ?? ToneCurve.linear,
      green: curves[CurveChannel.green] ?? ToneCurve.linear,
      blue: curves[CurveChannel.blue] ?? ToneCurve.linear,
    );
  }

  static PaintPart _paint(_Read read) =>
      PaintPart(read.objects(_Key.items, _paintItem));

  static PaintItem _paintItem(_Read read) => switch (read.string(_Key.type)) {
    _Type.stroke => PaintItem.stroke(
      brush: read.byName(PaintBrush.values, _Key.brush),
      color: read.color(_Key.color),
      size: read.length(_Key.size, min: 1),
      path: _path(read),
    ),
    _Type.figure => PaintItem.figure(
      kind: read.byName(FigureKind.values, _Key.kind),
      box: _box(read),
      color: read.color(_Key.color),
      thickness: read.length(_Key.thickness, min: 0),
      filled: read.flag(_Key.filled),
      rounding: read.length(_Key.rounding, min: 0),
    ),
    _Type.bubble => PaintItem.bubble(
      box: _box(read),
      tail: SourcePoint(read.length(_Key.tailX), read.length(_Key.tailY)),
      color: read.color(_Key.color),
      thickness: read.length(_Key.thickness, min: 0),
      filled: read.flag(_Key.filled),
      rounding: read.length(_Key.rounding, min: 0),
    ),
    _Type.arrow => PaintItem.arrow(
      tail: SourcePoint(read.length(_Key.tailX), read.length(_Key.tailY)),
      tip: SourcePoint(read.length(_Key.tipX), read.length(_Key.tipY)),
      bend: read.fraction(
        _Key.bend,
        min: -PaintShape$Arrow.maxBend,
        max: PaintShape$Arrow.maxBend,
      ),
      headLength: read.length(_Key.headLength, min: 0),
      color: read.color(_Key.color),
      thickness: read.length(_Key.thickness, min: 0),
    ),
    _ => throw read.error(_Key.type, 'Unknown name'),
  };

  static EntitiesPart _entities(_Read read) {
    final ids = <EntityId>{};
    return EntitiesPart(
      read.objects(_Key.items, (item) {
        final entity = _entity(item);
        if (!ids.add(entity.id)) throw item.error(_Key.id, 'Repeated id');
        return entity;
      }),
    );
  }

  static EditEntity _entity(_Read read) {
    final id = EntityId(read.name(_Key.id));
    final placement = EntityPlacement(
      center: _point(read),
      scale: read.positiveFraction(_Key.scale),
      angle: read.angle(_Key.angle),
      mirrored: read.flag(_Key.mirrored),
    );
    switch (read.string(_Key.type)) {
      case _Type.text:
        final text = read.string(_Key.text);
        return EditEntity.text(
          id: id,
          placement: placement,
          text: text,
          pictures: _pictures(read, text),
          style: read.byName(EntityTextStyle.values, _Key.style),
          color: read.color(_Key.color),
          typeface: TypefaceKey(read.name(_Key.typeface)),
          align: read.byName(EntityTextAlign.values, _Key.align),
          size: read.positiveFraction(_Key.size),
          maxWidth: read.length(_Key.maxWidth, min: _pixel),
        );
      case _Type.host:
        return EditEntity.host(
          id: id,
          placement: placement,
          content: HostContentKey(read.name(_Key.content)),
          hint: read.byName(HostContentHint.values, _Key.hint),
          baseSize: _size(read),
          animated: read.flag(_Key.animated),
        );
      case _Type.photo:
        return EditEntity.photo(
          id: id,
          placement: placement,
          asset: read.asset(_Key.asset),
          baseSize: _size(read),
        );
      default:
        throw read.error(_Key.type, 'Unknown name');
    }
  }

  static List<InlinePicture> _pictures(_Read read, String text) {
    if (!read.has(_Key.pictures)) return const [];
    // The text the pictures before have used: they are stored in order.
    var free = 0;
    return read.objects(_Key.pictures, (picture) {
      final start = picture.integer(_Key.start, min: 0);
      final end = picture.integer(_Key.end, min: 0);
      if (start < free || end <= start || end > text.length) {
        throw picture.error(_Key.end, 'Expected a free range of the text');
      }
      free = end;
      return InlinePicture(
        start: start,
        end: end,
        content: HostContentKey(picture.name(_Key.content)),
      );
    });
  }

  static CutoutPart _cutout(_Read read) => CutoutPart(
    baseMask: read.has(_Key.baseMask) ? read.asset(_Key.baseMask) : null,
    strokes: read.has(_Key.strokes)
        ? read.objects(
            _Key.strokes,
            (stroke) => MaskStroke(
              mode: stroke.byName(MaskMode.values, _Key.mode),
              size: stroke.length(_Key.size, min: 1),
              path: _path(stroke),
            ),
          )
        : const [],
    outline: read.fraction(_Key.outline, max: 1),
  );

  static VideoPart _video(_Read read) => VideoPart(
    trim: switch (read.optionalObject(_Key.trim)) {
      final trim? => _trim(trim),
      null => null,
    },
    muted: read.flag(_Key.muted),
    cover: switch (read.optionalObject(_Key.cover)) {
      final cover? => _cover(cover),
      null => null,
    },
    avatarStart: read.optionalTime(_Key.avatarStartUs),
  );

  static VideoTrim _trim(_Read read) {
    final start = read.time(_Key.startUs);
    final end = read.time(_Key.endUs);
    if (end <= start) throw read.error(_Key.endUs, 'Expected after the start');
    read.close();
    return VideoTrim(start, end);
  }

  static VideoCover _cover(_Read read) {
    final cover = read.has(_Key.image)
        ? VideoCover.image(read.asset(_Key.image))
        : VideoCover.frame(read.time(_Key.frameUs));
    read.close();
    return cover;
  }

  static SourcePoint _point(_Read read) =>
      SourcePoint(read.length(_Key.x), read.length(_Key.y));

  static SourceSize _size(_Read read) => SourceSize(
    read.length(_Key.width, min: _pixel),
    read.length(_Key.height, min: _pixel),
  );

  static ShapeBox _box(_Read read) => ShapeBox(
    center: _point(read),
    radiusX: read.length(_Key.radiusX, min: _pixel),
    radiusY: read.length(_Key.radiusY, min: _pixel),
    angle: read.angle(_Key.angle),
  );

  static StrokePath _path(_Read read) {
    final steps = read.integers(_Key.points);
    if (steps.isEmpty || steps.length % 3 != 0) {
      throw read.error(_Key.points, 'Expected three integers a point');
    }
    final points = <StrokePoint>[];
    var (x, y, width) = (0, 0, 0);
    for (var i = 0; i < steps.length; i += 3) {
      x += steps[i];
      y += steps[i + 1];
      width += steps[i + 2];
      if (width < 0) throw read.error(_Key.points, 'Negative width');
      points.add(
        StrokePoint(
          EditGrid.lengthOf(x),
          EditGrid.lengthOf(y),
          width: EditGrid.widthOf(width),
        ),
      );
    }
    return StrokePath(points);
  }

  /// One pixel in length units, the least side of a size.
  static final int _pixel = EditGrid.lengthUnits(1);
}

final class _BytesDecoder extends Converter<List<int>, EditRecipe> {
  const _BytesDecoder();

  @override
  EditRecipe convert(List<int> input) =>
      switch (jsonDecode(utf8.decode(input))) {
        final Map<String, Object?> map => const _RecipeDecoder().convert(map),
        _ => throw const FormatException('Expected a JSON object'),
      };
}

final class _SettingsDecoder
    extends Converter<Map<String, Object?>, ExportSettings> {
  const _SettingsDecoder();

  @override
  ExportSettings convert(Map<String, Object?> input) {
    final read = _Read.versioned(input, '');
    final settings = ExportSettings(
      videoStep: read.has(_Key.videoStep)
          ? read.byName(CompressionPreset.values, _Key.videoStep)
          : null,
      photoHd: read.flag(_Key.photoHd),
      cornerRadius: read.optionalFraction(_Key.cornerRadius, min: 0, max: 0.5),
    );
    read.close();
    return settings;
  }
}

final class _MotionEncoder extends Converter<EditMotion, Map<String, Object?>> {
  const _MotionEncoder();

  @override
  Map<String, Object?> convert(EditMotion input) => {
    _Key.version: _version,
    _Key.overlays: [
      for (final overlay in input.overlays)
        {
          _Key.loop: overlay.loop.value,
          _Key.periodUs: overlay.period.inMicroseconds,
          _Key.frameRate: overlay.frameRate,
          ..._RecipeEncoder._point(overlay.center),
          ..._RecipeEncoder._size(overlay.size),
          _Key.angle: _RecipeEncoder._angle(overlay.angle),
          _Key.mirrored: overlay.mirrored,
        },
    ],
    _Key.above: ?input.above?.value,
    if (input.picture case final picture?)
      _Key.picture: {
        _Key.file: picture.file.value,
        _Key.width: picture.size.width,
        _Key.height: picture.size.height,
        _Key.durationUs: picture.duration.inMicroseconds,
        _Key.frameRate: picture.frameRate,
      },
  };
}

final class _MotionDecoder extends Converter<Map<String, Object?>, EditMotion> {
  const _MotionDecoder();

  @override
  EditMotion convert(Map<String, Object?> input) {
    final read = _Read.versioned(input, '');
    final overlays = read.objects(_Key.overlays, _overlay);
    if (overlays.isEmpty) throw read.error(_Key.overlays, 'Empty list');
    final above = read.has(_Key.above) ? read.asset(_Key.above) : null;
    MotionPicture? picture;
    if (read.optionalObject(_Key.picture) case final object?) {
      picture = _picture(object);
      object.close();
    }
    read.close();
    return EditMotion(overlays: overlays, above: above, picture: picture);
  }

  static MovingOverlay _overlay(_Read read) => MovingOverlay(
    loop: read.asset(_Key.loop),
    period: _span(read, _Key.periodUs),
    frameRate: read.integer(_Key.frameRate, min: 1),
    center: _RecipeDecoder._point(read),
    size: _RecipeDecoder._size(read),
    angle: read.angle(_Key.angle),
    mirrored: read.flag(_Key.mirrored),
  );

  static MotionPicture _picture(_Read read) => MotionPicture(
    file: read.asset(_Key.file),
    size: MediaDimensions(
      read.integer(_Key.width, min: 1),
      read.integer(_Key.height, min: 1),
    ),
    duration: _span(read, _Key.durationUs),
    frameRate: read.integer(_Key.frameRate, min: 1),
  );

  static Duration _span(_Read read, String key) =>
      Duration(microseconds: read.integer(key, min: 1));
}

/// Typed reads of one stored object at [_path]. Every failure is a
/// [FormatException] naming the field's full path.
///
/// It remembers the keys asked for, so [close] can refuse one nobody reads:
/// an unknown key is an edit this code would silently leave out.
final class _Read {
  _Read(this._map, this._path);

  /// The object with its version checked.
  factory _Read.versioned(Map<String, Object?> map, String path) {
    final read = _Read(map, path);
    final found = read.integer(_Key.version, min: 1);
    if (found > _version) {
      throw RecipeVersionException(read._pathOf(_Key.version), found);
    }
    return read;
  }

  final Map<String, Object?> _map;
  final String _path;
  final Set<String> _asked = {};

  String _pathOf(String key) => _path.isEmpty ? key : '$_path.$key';

  /// The error of [key]. The message holds no value: a value can be the
  /// user's text.
  FormatException error(String key, String problem) =>
      FormatException('$problem under "${_pathOf(key)}"');

  /// Refuses keys that were not asked for.
  void close() {
    for (final key in _map.keys) {
      if (!_asked.contains(key)) throw error(key, 'Unknown field');
    }
  }

  bool has(String key) {
    _asked.add(key);
    return _map[key] != null;
  }

  T _typed<T extends Object>(String key, String expected) {
    _asked.add(key);
    return switch (_map[key]) {
      final T value => value,
      null => throw error(key, 'Missing value'),
      _ => throw error(key, 'Expected $expected'),
    };
  }

  // --- Scalars ---------------------------------------------------------------

  String string(String key) => _typed<String>(key, 'a string');

  /// A string that is not empty.
  String name(String key) => switch (string(key)) {
    '' => throw error(key, 'Empty name'),
    final name => name,
  };

  bool flag(String key) => _typed<bool>(key, 'a flag');

  int integer(String key, {int? min, int? max}) {
    final value = _typed<int>(key, 'an integer');
    if ((min != null && value < min) || (max != null && value > max)) {
      throw error(key, 'Value out of range');
    }
    return value;
  }

  EditColor color(String key) =>
      EditColor(integer(key, min: 0, max: 0xFFFFFFFF));

  /// A length in source pixels; [min] is in units.
  double length(String key, {int? min}) =>
      EditGrid.lengthOf(integer(key, min: min));

  EditAngle angle(String key) =>
      EditAngle.degrees(EditGrid.angleOf(integer(key)));

  double fraction(String key, {double min = 0, double? max}) =>
      EditGrid.fractionOf(
        integer(
          key,
          min: EditGrid.fractionUnits(min),
          max: switch (max) {
            final max? => EditGrid.fractionUnits(max),
            null => null,
          },
        ),
      );

  double? optionalFraction(String key, {required double min, double? max}) =>
      has(key) ? fraction(key, min: min, max: max) : null;

  double positiveFraction(String key) =>
      fraction(key, min: EditGrid.minFraction);

  Duration time(String key) => Duration(microseconds: integer(key, min: 0));

  Duration? optionalTime(String key) => has(key) ? time(key) : null;

  RecipeAssetId asset(String key) => switch (string(key)) {
    final value when RecipeAssetId.isValid(value) => RecipeAssetId(value),
    _ => throw error(key, 'Expected a file name'),
  };

  T byName<T extends Enum>(List<T> values, String key) {
    final name = string(key);
    for (final value in values) {
      if (value.name == name) return value;
    }
    throw error(key, 'Unknown name');
  }

  // --- Nested ----------------------------------------------------------------

  _Read object(String key) =>
      _Read(_typed<Map<String, Object?>>(key, 'an object'), _pathOf(key));

  _Read? optionalObject(String key) => has(key) ? object(key) : null;

  /// The part under [key], its version checked and every key read.
  T? part<T extends Object>(String key, T Function(_Read read) decode) {
    if (!has(key)) return null;
    final read = _Read.versioned(
      _typed<Map<String, Object?>>(key, 'an object'),
      _pathOf(key),
    );
    final part = decode(read);
    read.close();
    return part;
  }

  /// This object as a map keyed by [names]; a key that is none is refused.
  Map<K, V> byNames<K extends Enum, V extends Object>(
    List<K> names,
    V? Function(K name) decode,
  ) {
    final map = {for (final name in names) name: ?decode(name)};
    close();
    return map;
  }

  List<int> integers(String key) => [
    for (final value in _typed<List<Object?>>(key, 'a list'))
      switch (value) {
        final int value => value,
        _ => throw error(key, 'Expected integers'),
      },
  ];

  List<int>? optionalIntegers(String key) => has(key) ? integers(key) : null;

  /// The objects of the list under [key], every key of each read.
  List<T> objects<T>(String key, T Function(_Read read) decode) {
    final list = _typed<List<Object?>>(key, 'a list');
    return [
      for (final (index, value) in list.indexed)
        switch (value) {
          final Map<String, Object?> map => _decoded(
            _Read(map, '${_pathOf(key)}[$index]'),
            decode,
          ),
          _ => throw error('$key[$index]', 'Expected an object'),
        },
    ];
  }

  static T _decoded<T>(_Read read, T Function(_Read read) decode) {
    final value = decode(read);
    read.close();
    return value;
  }
}
