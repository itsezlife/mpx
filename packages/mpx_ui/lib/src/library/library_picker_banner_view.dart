import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mpx_ui/src/library/library_grid_policy.dart';
import 'package:mpx_ui/src/library/library_grid_tokens.dart';
import 'package:mpx_ui/src/library/library_picker_banner.dart';
import 'package:mpx_ui/src/press/mpx_press.dart';
import 'package:mpx_ui/src/text/mpx_text_root.dart';

/// The library picker's own drawing of a [LibraryPickerBanner]: its text and
/// its action in one row, tappable as a whole.
class LibraryPickerBannerView extends StatelessWidget {
  /// Creates the view of [banner].
  const LibraryPickerBannerView({
    required this.banner,
    required this.labels,
    required this.tokens,
    required this.onManage,
    this.press,
    super.key,
  });

  /// The banner drawn.
  final LibraryPickerBanner banner;

  /// The words.
  final LibraryPickerLabels labels;

  /// Colours and text styles.
  final LibraryGridTokens tokens;

  /// Offers what a limited access can become.
  final void Function(BuildContext context, LibraryPickerBanner$Limited banner)
  onManage;

  /// The press feedback; null for the stock highlight.
  final MpxPressBuilder? press;

  @override
  Widget build(BuildContext context) {
    final (key, text, action, onTap) = switch (banner) {
      final LibraryPickerBanner$Limited banner => (
        'mpx-limited-banner',
        labels.limitedText,
        labels.manage,
        () => onManage(context, banner),
      ),
      LibraryPickerBanner$Partial(:final selectMore) => (
        'mpx-partial-banner',
        labels.partialText,
        labels.manage,
        () => unawaited(selectMore()),
      ),
      LibraryPickerBanner$CameraDenied(:final step, :final ask) => (
        'mpx-camera-denied-banner',
        labels.cameraDeniedText,
        step == LibraryAccessStep.prompt
            ? labels.allowAccess
            : labels.openSettings,
        () => unawaited(ask()),
      ),
    };
    return Semantics(
      key: ValueKey(key),
      button: true,
      label: '$text, $action',
      onTap: onTap,
      child: ExcludeSemantics(
        child: ColoredBox(
          color: tokens.bannerFill,
          child: (press ?? MpxPress.highlight)(
            context,
            MpxPress(
              onTap: onTap,
              color: tokens.pressed,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(child: Text(text, style: tokens.secondaryText)),
                    const SizedBox(width: 12),
                    Text(
                      action.toUpperCase(),
                      style: tokens.text.copyWith(color: tokens.accent),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the user chose for a limited access.
enum LibraryManageChoice {
  /// Another choice of items.
  selectMore,

  /// The app's settings.
  changeSettings,
}

/// The picker's own menu over a limited access.
class LibraryManageMenu extends StatelessWidget {
  /// Creates the menu.
  const LibraryManageMenu({
    required this.labels,
    required this.tokens,
    this.press,
    super.key,
  });

  /// The words.
  final LibraryPickerLabels labels;

  /// Colours and text styles.
  final LibraryGridTokens tokens;

  /// The rows' press feedback; null for the stock highlight.
  final MpxPressBuilder? press;

  /// Shows the menu over the screen of [context]; completes with the choice,
  /// null when it was dismissed.
  static Future<LibraryManageChoice?> show(
    BuildContext context, {
    required LibraryPickerLabels labels,
    required LibraryGridTokens tokens,
    MpxPressBuilder? press,
  }) {
    final text = MpxTextRoot.styleOf(context);
    return Navigator.of(context).push<LibraryManageChoice>(
      PageRouteBuilder<LibraryManageChoice>(
        opaque: false,
        pageBuilder: (context, _, _) => MpxTextRoot.over(
          text,
          LibraryManageMenu(labels: labels, tokens: tokens, press: press),
        ),
      ),
    );
  }

  // Once: a second tap of a burst would pop what lies under the menu.
  void _choose(BuildContext context, LibraryManageChoice choice) {
    if (ModalRoute.of(context)?.isCurrent ?? false) {
      Navigator.of(context).pop(choice);
    }
  }

  Widget _row(BuildContext context, LibraryManageChoice choice, String label) =>
      Semantics(
        key: ValueKey('mpx-manage-${choice.index}'),
        button: true,
        label: label,
        onTap: () => _choose(context, choice),
        child: ExcludeSemantics(
          child: (press ?? MpxPress.highlight)(
            context,
            MpxPress(
              onTap: () => _choose(context, choice),
              color: tokens.pressed,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 14,
                ),
                child: Text(label, style: tokens.text),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      ModalBarrier(
        color: const Color(0x55000000),
        // Not while it opens: the second tap of a burst on the banner lands
        // here.
        onDismiss: () {
          final route = ModalRoute.of(context);
          if (route?.animation?.isCompleted ?? false) {
            Navigator.of(context).maybePop();
          }
        },
      ),
      Align(alignment: Alignment.bottomCenter, child: _menu(context)),
    ],
  );

  Widget _menu(BuildContext context) => SafeArea(
    child: Container(
      margin: const EdgeInsets.all(12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: tokens.menuFill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row(context, LibraryManageChoice.selectMore, labels.selectMore),
          _row(
            context,
            LibraryManageChoice.changeSettings,
            labels.changeSettings,
          ),
        ],
      ),
    ),
  );
}
