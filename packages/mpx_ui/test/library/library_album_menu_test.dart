import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/mpx_ui.dart';

import 'library_picker_test.dart' show stateLabels;

final class _Shown implements PresentedMenu {
  _Shown(this.menu);

  final LibraryAlbumMenu menu;
  final Completer<void> _closed = Completer<void>();
  final List<Offset> tracked = [];
  int releases = 0;

  bool get isUp => !_closed.isCompleted;

  @override
  Future<void> get closed => _closed.future;

  @override
  void close() {
    if (!_closed.isCompleted) _closed.complete();
  }

  @override
  void track(Offset global) => tracked.add(global);

  @override
  void release() => releases++;

  @override
  void cancel() {}
}

const _all = LibraryAlbum(
  id: LibraryAlbumId('all'),
  kind: LibraryAlbumKind.allMedia,
  title: 'All',
  count: 12,
);
const _camera = LibraryAlbum(
  id: LibraryAlbumId('camera'),
  kind: LibraryAlbumKind.camera,
  title: 'Camera',
  count: 4,
);

void main() {
  late List<_Shown> shown;
  late List<LibraryAlbum> chosen;

  setUp(() {
    shown = [];
    chosen = [];
  });

  Future<void> pump(
    WidgetTester tester, {
    LibraryGridPolicy policy = LibraryGridPolicy.$Android,
  }) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Navigator(
        onGenerateRoute: (_) => PageRouteBuilder<void>(
          pageBuilder: (context, _, _) => Align(
            alignment: Alignment.topLeft,
            child: LibraryAlbumSwitcher(
              albums: const [_all, _camera],
              selected: _all,
              onSelected: chosen.add,
              labels: stateLabels,
              policy: policy,
              presentMenu: (context, menu) {
                final menuShown = _Shown(menu);
                shown.add(menuShown);
                return menuShown;
              },
            ),
          ),
        ),
      ),
    ),
  );

  final switcher = find.byKey(const ValueKey('mpx-album-switcher'));

  testWidgets('a tap hands the host the albums, the one shown and the '
      'switcher', (tester) async {
    await pump(tester);
    await tester.tap(switcher);
    await tester.pump();

    final menu = shown.single.menu;
    expect(menu.albums, [_all, _camera]);
    expect(menu.selected, _all);
    expect(menu.held, isFalse);
    expect(menu.anchor, tester.getRect(switcher));
    expect(menu.labels.titleOf(_camera), 'Camera');
    // The package's own list is not pushed.
    expect(find.byKey(const ValueKey('mpx-album-camera')), findsNothing);

    menu
      ..onSelected(_all)
      ..onSelected(_camera);
    expect(chosen, [_camera], reason: 'the album shown is no switch');
  });

  testWidgets('a burst of taps never has two lists up', (tester) async {
    await pump(tester);
    for (var i = 0; i < 4; i++) {
      await tester.tap(switcher);
      await tester.pump(const Duration(milliseconds: 20));
      expect(shown.where((menu) => menu.isUp).length, lessThanOrEqualTo(1));
    }
    expect(shown, hasLength(2));
  });

  testWidgets(r'$IOS: the arrow stands in a 24 box 1 after the title, and the '
      'title is dimmed while its list is up', (tester) async {
    await pump(tester, policy: LibraryGridPolicy.$IOS);
    final arrow = tester.getRect(find.byKey(const ValueKey('mpx-album-arrow')));
    expect(arrow.size, const Size.square(24));
    expect(arrow.left - tester.getRect(find.text('All media')).right, 1);
    double dim() => tester
        .widget<Opacity>(
          find.descendant(of: switcher, matching: find.byType(Opacity)).first,
        )
        .opacity;
    expect(dim(), 1);
    await tester.tap(switcher);
    await tester.pump();
    expect(dim(), 0.5);
    shown.single.close();
    await tester.pump();
    await tester.pump();
    expect(dim(), 1);
  });

  testWidgets('a press dragged down out of it opens the list held', (
    tester,
  ) async {
    await pump(tester);
    final rect = tester.getRect(switcher);
    final press = await tester.startGesture(rect.center);
    await press.moveTo(rect.bottomCenter + const Offset(0, 30));
    await tester.pump();
    await press.up();
    await tester.pump();

    expect(shown.single.menu.held, isTrue);
    expect(shown.single.tracked, isNotEmpty);
    expect(shown.single.releases, 1);
    expect(shown, hasLength(1));
  });
}
