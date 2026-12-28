import 'package:flutter/widgets.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_ui/src/files/file_row_style.dart';
import 'package:mpx_ui/src/text/mpx_text_root.dart';

/// The colour family of a file badge, by the file's extension.
///
/// | Family | Extensions |
/// | --- | --- |
/// | [blue] | doc, docx, txt, psd |
/// | [green] | xls, xlsx, csv |
/// | [red] | pdf, ppt, pptx, key |
/// | [yellow] | zip, rar, ai, mp3, mov, avi |
///
/// Any other extension takes a family by its first character, so files of
/// one type always look alike; a name without an extension by its own first
/// character.
enum FileBadgeFamily {
  /// Text documents.
  blue,

  /// Tables.
  green,

  /// Fixed pages and presentations.
  red,

  /// Archives and media.
  yellow;

  /// The family of the file [name]; [blue] for an empty one.
  static FileBadgeFamily ofName(String name) {
    final extension = _extensionOf(name);
    return switch (extension) {
      'doc' || 'docx' || 'txt' || 'psd' => blue,
      'xls' || 'xlsx' || 'csv' => green,
      'pdf' || 'ppt' || 'pptx' || 'key' => red,
      'zip' || 'rar' || 'ai' || 'mp3' || 'mov' || 'avi' => yellow,
      '' when name.isEmpty => blue,
      '' => _byFirst(name.toLowerCase()),
      _ => _byFirst(extension),
    };
  }

  static FileBadgeFamily _byFirst(String text) =>
      values[text.codeUnitAt(0) % values.length];

  static final RegExp _space = RegExp(r'\s');

  // What follows the last dot, in lower case; empty when there is none, the
  // dot starts or ends the name, or a space follows it (a dot in a
  // sentence, not before an extension).
  static String _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    final extension = name.substring(dot + 1).toLowerCase();
    return extension.contains(_space) ? '' : extension;
  }
}

/// The picture that stands for a file: its [thumbnail] when it has one,
/// otherwise a tile in the colour of its extension's family
/// ([FileBadgeFamily]) with the extension on it.
///
/// The thumbnail comes through the asset cache (`AssetView`), so a badge
/// with one needs an `AssetCacheProvider` above it. The tile shows until the
/// thumbnail does, and stays when it never comes.
///
/// It says nothing to a screen reader: the file's name, beside it, holds the
/// extension.
class FileBadge extends StatelessWidget {
  /// The badge of the file [name].
  const FileBadge({
    required this.name,
    required this.extent,
    this.thumbnail,
    this.radius = 4,
    this.labelStyle = const TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.bold,
    ),
    this.tokens = const FileRowTokens(),
    super.key,
  });

  /// The file's name, with its extension.
  final String name;

  /// The badge's side.
  final double extent;

  /// The picture of the file, or null for none.
  final MediaKey? thumbnail;

  /// The badge's corners.
  final double radius;

  /// The extension's type.
  final TextStyle labelStyle;

  /// Colours.
  final FileRowTokens tokens;

  /// The extension of the file [name] as a badge shows it: in lower case,
  /// four characters at most; empty when the name has none.
  static String labelOf(String name) =>
      FileBadgeFamily._extensionOf(name).characters.take(4).string;

  // The space the label keeps from the tile's sides.
  static const double _labelInset = 5;

  @override
  Widget build(BuildContext context) {
    final tile = _tile(context);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: extent,
        child: switch (thumbnail) {
          null => tile,
          final thumbnail => AssetView(
            content: thumbnail,
            preset: AssetPresets.square(
              extent: extent,
              devicePixelRatio:
                  MediaQuery.maybeDevicePixelRatioOf(context) ?? 1,
              profile: AssetProfile(fit: AssetFit.cover, cornerRadius: radius),
            ),
            skin: AssetViewSkin(
              // The tile goes as the picture comes, so it does not show
              // through a picture with transparent parts.
              reveal: (context, state, picture) => Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedOpacity(
                    opacity: state.stage == AssetStage.none ? 1 : 0,
                    duration: _tileFade,
                    child: tile,
                  ),
                  picture,
                ],
              ),
            ),
          ),
        },
      ),
    );
  }

  static const Duration _tileFade = Duration(milliseconds: 150);

  Widget _tile(BuildContext context) => DecoratedBox(
    key: const ValueKey('mpx-file-tile'),
    decoration: BoxDecoration(
      color: tokens.badgeOf(FileBadgeFamily.ofName(name)),
      borderRadius: BorderRadius.circular(radius),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: _labelInset),
      child: Center(
        // Four wide letters are wider than the tile leaves; the tile's size
        // is fixed, so the text scale does not reach its label.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            labelOf(name),
            style: MpxTextRoot.styleOf(
              context,
            ).merge(labelStyle).copyWith(color: tokens.badgeForeground),
            maxLines: 1,
            textScaler: TextScaler.noScaling,
          ),
        ),
      ),
    ),
  );
}
