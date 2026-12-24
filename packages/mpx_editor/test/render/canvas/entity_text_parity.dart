import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/src/entities/entity_text_painter.dart';

/// One text as a user could leave it, and where they edit it.
final class ParityCase {
  ParityCase({
    required this.name,
    required this.text,
    this.pictures = const [],
    this.source = const MediaDimensions(4000, 3000),
    this.style = EntityTextStyle.filled,
    this.typeface = 'default',
    this.align = EntityTextAlign.center,
    this.size = 1 / 9,
    this.maxWidth,
    this.shown = 0.1,
    this.scale = 1,
    this.degrees = 0,
    this.settings = const MediaQueryData(),
    this.locale = const Locale('en'),
  });

  final String name;
  final String text;
  final List<InlinePicture> pictures;
  final MediaDimensions source;
  final EntityTextStyle style;
  final String typeface;
  final EntityTextAlign align;
  final double size;
  final double? maxWidth;

  /// Logical pixels for a source pixel.
  final double shown;
  final double scale;
  final double degrees;
  final MediaQueryData settings;
  final Locale locale;

  EditEntity$Text get entity => EditEntity$Text(
    id: const EntityId('text'),
    placement: EntityPlacement(
      center: SourcePoint(source.width / 2, source.height / 2),
      scale: scale,
      angle: EditAngle.degrees(degrees),
    ),
    text: text,
    pictures: pictures,
    style: style,
    color: const EditColor(0xFFFFFFFF),
    typeface: TypefaceKey(typeface),
    align: align,
    size: size,
    maxWidth: maxWidth ?? source.width - 20,
  );

  @override
  String toString() =>
      '$name, ${style.name}, $typeface, ${align.name}, '
      '${source.width}x${source.height}, size ${size.toStringAsFixed(4)}, '
      'shown at $shown x $scale, $locale';
}

/// Holds the field over a text to what the render draws.
abstract final class EntityTextParity {
  /// Texts that break in different ways.
  static const Map<String, String> texts = {
    'latin': 'The quick brown fox jumps over the lazy dog, then WAVES To',
    'kerned': 'AVATAR Type. Wavy Yolk fi ffl To LTA VAVA Ty. We, You: "AT"',
    'one word': 'Donaudampfschifffahrtsgesellschaftskapitänsmützenabzeichen',
    'spaces': '  two   three    many      more        spaces at the end    ',
    'lines': 'first\n\nthird, a longer one than the others\nlast\n',
    'emoji':
        'Sun 🌞 family 👨‍👩‍👧‍👦 flags 🇺🇦🇯🇵 trip 🏖️ 👍🏽 yes ❤️‍🔥 ok',
    'only emoji': '😀😃😄😁😆😅🤣😂🙂🙃😉😊😇🥰😍🤩😘',
    'arabic': 'مرحبا بكم في مدينتنا الجميلة، نتمنى لكم إقامة طيبة',
    'hebrew': 'שלום לכולם, איזה יום יפה היום בחוף הים 123 abc לכם',
    'mixed': 'Hello שלום 42 مرحبا world, and על כן on it goes',
    'japanese': '吾輩は猫である。名前はまだ無い。どこで生れたか頓と見当がつかぬ。',
    'thai': 'สวัสดีครับวันนี้อากาศดีมากเราไปเที่ยวทะเลกันเถอะ',
    'hindi': 'नमस्ते दुनिया, आज का दिन बहुत सुंदर है और हम खुश हैं',
    'hyphens':
        'well-known soft\u00ADhy\u00ADphen\u00ADated, a/b/c and '
        'https://example.com/a-long/path?with=query',
  };

  /// What a user may have set the device's text to.
  static final List<MediaQueryData> settings = [
    const MediaQueryData(),
    const MediaQueryData(textScaler: TextScaler.linear(2)),
    const MediaQueryData(textScaler: TextScaler.linear(0.8)),
    const MediaQueryData(boldText: true),
    const MediaQueryData().applyTextStyleOverrides(
      lineHeightScaleFactorOverride: 1.7,
      letterSpacingOverride: 8,
      wordSpacingOverride: 20,
      paragraphSpacingOverride: 30,
    ),
  ];

  /// [count] cases drawn from everything a case has, always the same for a
  /// [seed].
  static Iterable<ParityCase> cases({
    required int count,
    required List<String> typefaces,
    int seed = 14,
  }) sync* {
    final random = math.Random(seed);
    T any<T>(List<T> of) => of[random.nextInt(of.length)];
    final names = [...texts.keys];
    for (var i = 0; i < count; i++) {
      final name = names[i % names.length];
      final width = 300 + random.nextInt(5700);
      final source = MediaDimensions(width, 300 + random.nextInt(5700));
      yield ParityCase(
        name: name,
        text: texts[name]!,
        source: source,
        style: any(EntityTextStyle.values),
        typeface: any(typefaces),
        align: any(EntityTextAlign.values),
        size: (0.5 + 1.5 * random.nextDouble()) / 9,
        maxWidth: random.nextBool()
            ? null
            : width * (0.3 + 0.7 * random.nextDouble()),
        shown: (320 + random.nextDouble() * 1000) / width,
        scale: any([1, 1, 0.1, 0.37, 2.6, 13]),
        degrees: any([0, 0, 90, -33.3]),
        settings: any(settings),
        locale: any(const [Locale('en'), Locale('ar'), Locale('ja')]),
      );
    }
  }

  static final Matrix4 _identity = Matrix4.identity();

  /// Shows [of] in the field over a canvas; returns its entities.
  static Future<EntitiesController> show(
    WidgetTester tester,
    ParityCase of, {
    EntityTypefaces typefaces = EntityTypefaces.system,
    RenderContent content = const RenderContent(),
    Key? boundary,
  }) async {
    final entities = EntitiesController(
      source: of.source,
      part: EntitiesPart([of.entity]),
      policy: EntitiesPolicy.$Android.copyWith(typefaces: typefaces),
    );
    final size = Size(of.source.width * of.shown, of.source.height * of.shown);
    final pictures = HostPictures(content, maxSide: 512);
    addTearDown(pictures.dispose);
    entities
      ..viewChanged(
        CanvasView(
          size: size,
          area: Offset.zero & size,
          result: Offset.zero & size,
          matrix: Float64List.fromList(_identity.storage)
            ..[0] = of.shown
            ..[5] = of.shown,
        ),
      )
      ..startEdit(const EntityId('text'));
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        debugShowCheckedModeBanner: false,
        home: Localizations(
          locale: of.locale,
          delegates: const [
            DefaultMaterialLocalizations.delegate,
            DefaultWidgetsLocalizations.delegate,
          ],
          child: MediaQuery(
            data: of.settings,
            child: OverflowBox(
              minWidth: 0,
              minHeight: 0,
              maxWidth: double.infinity,
              maxHeight: double.infinity,
              child: RepaintBoundary(
                key: boundary,
                child: SizedBox.fromSize(
                  size: size,
                  child: EntityTextField(
                    controller: entities,
                    pictures: pictures,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return entities;
  }

  /// What is not the same in the field that is shown and in the render's
  /// layout of [of]; null when all is: every line's end and the place of
  /// every letter, to the last digit.
  static String? difference(
    WidgetTester tester,
    ParityCase of, {
    EntityTypefaces typefaces = EntityTypefaces.system,
  }) {
    final painter = EntityTextPainter(
      of.entity,
      source: of.source,
      typefaces: typefaces,
    );
    try {
      final field = tester
          .state<EditableTextState>(find.byType(EditableText))
          .renderEditable;
      final text = painter.format.inline.text;
      if (field.plainText != text) return 'says "${field.plainText}"';
      // Seen in the letters' places only with fonts that differ by language.
      if (field.locale != painter.letters.locale) {
        return 'is in ${field.locale}, drawn in ${painter.letters.locale}';
      }
      for (var i = 0; i < text.length; i++) {
        final at = TextPosition(offset: i);
        final line = field.getLineAtOffset(at);
        final drawn = painter.letters.getLineBoundary(at);
        if (line.start != drawn.start || line.end != drawn.end) {
          return 'the line at $i is $line, drawn $drawn';
        }
        final letter = TextSelection(baseOffset: i, extentOffset: i + 1);
        final boxes = field.getBoxesForSelection(letter);
        final drawnBoxes = painter.letters.getBoxesForSelection(
          letter,
          boxHeightStyle: field.selectionHeightStyle,
          boxWidthStyle: field.selectionWidthStyle,
        );
        if ('$boxes' != '$drawnBoxes') {
          return 'the letter $i is at $boxes, drawn at $drawnBoxes';
        }
      }
      if (field.preferredLineHeight != painter.letters.preferredLineHeight) {
        return 'the caret is ${field.preferredLineHeight} high';
      }
      return null;
    } finally {
      painter.dispose();
    }
  }

  /// The share of the pixels that differ by more than [tolerance] between a
  /// still of [of] whose longer side is [side] and what the field shows, drawn
  /// as large; and the share the text takes.
  static Future<({double different, double inked})> pixels(
    WidgetTester tester,
    ParityCase of, {
    int side = 2560,
    int tolerance = 64,
    EntityTypefaces typefaces = EntityTypefaces.system,
    RenderContent? content,
    EditEntity$Text? drawn,
  }) async {
    final host = content ?? RenderContent(typefaces: typefaces);
    const boundary = ValueKey('field');
    final entities = await show(
      tester,
      of,
      typefaces: typefaces,
      content: host,
      boundary: boundary,
    );
    // Without a caret, and with the pictures inside it.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(seconds: 1));
    final shown = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(boundary),
    );
    final result = await tester.runAsync(() async {
      final factor = side / math.max(of.source.width, of.source.height);
      final image = await shown.toImage(pixelRatio: factor / of.shown);
      final field = await PixelImage.read(image);
      image.dispose();
      final source = await _black(of.source);
      final still = await EditRender.still(
        source: EditSource.image(source),
        recipe: EditRecipe(
          source: RecipeSource(of.source),
          entities: EntitiesPart([drawn ?? of.entity]),
        ),
        output: OutputSpec(maxSide: side),
        encoder: FakePixelEncoder(),
        content: host,
      );
      source.dispose();
      return _compare(field, FakePixelEncoder.decode(still.bytes!), tolerance);
    });
    await tester.pumpWidget(const SizedBox.shrink());
    entities.dispose();
    return result!;
  }

  static Future<ui.Image> _black(MediaDimensions size) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(const Color(0xFF000000), BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(size.width, size.height);
    picture.dispose();
    return image;
  }

  // The field lies over nothing, and the still over black.
  static ({double different, double inked}) _compare(
    PixelImage field,
    PixelImage still,
    int tolerance,
  ) {
    expect(field.size, still.size);
    var different = 0;
    var inked = 0;
    for (var i = 0; i < still.rgba.length; i += 4) {
      var most = 0;
      var ink = 0;
      for (var channel = i; channel < i + 3; channel++) {
        final over = field.rgba[channel] * field.rgba[i + 3] ~/ 255;
        most = math.max(most, (over - still.rgba[channel]).abs());
        ink = math.max(ink, still.rgba[channel]);
      }
      if (most > tolerance) different++;
      if (ink > tolerance) inked++;
    }
    final all = still.size.width * still.size.height;
    return (different: different / all, inked: inked / all);
  }
}
