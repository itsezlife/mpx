import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/files/file_browser_skin.dart';
import 'package:mpx_ui/src/files/file_browser_style.dart';
import 'package:mpx_ui/src/text/mpx_text_root.dart';

/// A section's header.
@immutable
final class FileSectionTitle {
  /// Creates the header.
  const FileSectionTitle(this.text, this.style, {this.isResults = false});

  /// The title.
  final String text;

  /// The measures.
  final FileSectionHeaderStyle style;

  /// Whether it heads remote results.
  final bool isResults;
}

/// Rows on a card, built as they are scrolled to, under a header.
class FileSectionSliver extends StatelessWidget {
  /// Creates a section of [count] rows.
  const FileSectionSliver({
    required this.count,
    required this.row,
    required this.extentOf,
    required this.style,
    required this.tokens,
    this.title,
    this.dividerStart,
    super.key,
  });

  /// How many rows.
  final int count;

  /// Builds a row.
  final Widget Function(BuildContext context, int index) row;

  /// A row's height at the usual text scale. The rows above the view are
  /// placed by it without being built, so a list opens far down at once; a
  /// larger text scale grows the rows, and they are measured.
  final double Function(int index) extentOf;

  /// Where the line under the row starts; null for none. The last row of
  /// the card never has one.
  final double? Function(int index)? dividerStart;

  /// The header, or null for none.
  final FileSectionTitle? title;

  /// The measures.
  final FileSectionStyle style;

  /// The colours.
  final FileBrowserTokens tokens;

  @override
  Widget build(BuildContext context) {
    final (inCard, above) = switch (title) {
      final title? when title.style.inCard => (title, null),
      final title => (null, title),
    };
    final leading = inCard == null ? 0 : 1;
    final total = count + leading;
    final measured = MediaQuery.textScalerOf(context).scale(1) > 1;
    Widget item(BuildContext context, int index) =>
        _cornered(index, total, switch (inCard) {
          final title? when index == 0 => _Header(
            title,
            style: style,
            tokens: tokens,
          ),
          _ => _lined(context, index - leading),
        });
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: above == null
              ? SizedBox(height: style.gap)
              : Padding(
                  padding: EdgeInsets.only(top: above.style.gap),
                  child: _Header(above, style: style, tokens: tokens),
                ),
        ),
        SliverLayoutBuilder(
          builder: (context, constraints) => SliverPadding(
            padding: EdgeInsets.symmetric(
              horizontal: style.insetIn(constraints.crossAxisExtent),
            ),
            sliver: DecoratedSliver(
              decoration: BoxDecoration(
                color: tokens.card,
                borderRadius: BorderRadius.circular(style.radius),
              ),
              sliver: measured
                  ? SliverList.builder(itemCount: total, itemBuilder: item)
                  : SliverVariedExtentList.builder(
                      itemCount: total,
                      itemBuilder: item,
                      itemExtentBuilder: (index, _) => switch (inCard) {
                        _ when index >= total => null,
                        final title? when index == 0 => title.style.height,
                        _ => extentOf(index - leading),
                      },
                    ),
            ),
          ),
        ),
      ],
    );
  }

  // The card's corners cut what the first and the last row draw (a press).
  Widget _cornered(int index, int total, Widget child) {
    if (index > 0 && index < total - 1) return child;
    final corner = Radius.circular(style.radius);
    return ClipRRect(
      borderRadius: BorderRadius.vertical(
        top: index == 0 ? corner : Radius.zero,
        bottom: index == total - 1 ? corner : Radius.zero,
      ),
      child: child,
    );
  }

  Widget _lined(BuildContext context, int index) {
    final child = row(context, index);
    final start = index == count - 1 ? null : dividerStart?.call(index);
    if (start == null) return child;
    return Stack(
      children: [
        child,
        PositionedDirectional(
          key: const ValueKey('mpx-file-divider'),
          start: start,
          end: style.dividerEnd,
          bottom: 0,
          height: 1 / (MediaQuery.maybeDevicePixelRatioOf(context) ?? 1),
          child: IgnorePointer(child: ColoredBox(color: tokens.divider)),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.title, {required this.style, required this.tokens});

  final FileSectionTitle title;
  final FileSectionStyle style;
  final FileBrowserTokens tokens;

  @override
  Widget build(BuildContext context) {
    final FileSectionTitle(:text, style: header, :isResults) = title;
    final body = Semantics(
      container: true,
      header: true,
      label: text,
      child: ExcludeSemantics(
        child: MpxTextRoot.wrap(
          context,
          Container(
            constraints: BoxConstraints(minHeight: header.height),
            color: isResults ? tokens.resultsHeaderFill : null,
            padding: EdgeInsetsDirectional.only(
              start: header.start,
              end: header.start,
              top: header.top,
            ),
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              header.upperCase ? text.toUpperCase() : text,
              style: header.textStyle.copyWith(
                color: isResults ? tokens.resultsHeader : tokens.sectionHeader,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );
    if (!header.alignsWithCard) return body;
    return LayoutBuilder(
      builder: (context, constraints) => Padding(
        padding: EdgeInsets.symmetric(
          horizontal: style.insetIn(constraints.maxWidth),
        ),
        child: body,
      ),
    );
  }
}
