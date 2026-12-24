import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_ui/src/files/file_browser_selection.dart';
import 'package:mpx_ui/src/files/file_pick.dart';

/// What a [FileBrowserSelection] contract run needs.
final class FileBrowserSelectionHarness {
  /// Creates a harness.
  const FileBrowserSelectionHarness({
    required this.selection,
    required this.picks,
    required this.refused,
  }) : assert(picks.length >= 2, 'The order takes two picks to see.');

  /// The selection under test, empty.
  final FileBrowserSelection selection;

  /// Two or more distinct picks it takes, all at once.
  final List<FilePick> picks;

  /// A pick it refuses, and why.
  final (FilePick, FileRefusal) refused;
}

/// The contract every [FileBrowserSelection] meets; see its documentation.
abstract final class FileBrowserSelectionContract {
  /// Runs it as a test group. [create] builds a fresh harness for each test;
  /// it may register tear-downs.
  static void run(FileBrowserSelectionHarness Function() create) {
    group('FileBrowserSelection contract', () {
      test('picks join in order and leave, each change told', () {
        final FileBrowserSelectionHarness(:selection, :picks) = create();
        var told = 0;
        selection.addListener(() => told++);
        expect(selection.isEmpty, isTrue);
        for (final (index, pick) in picks.indexed) {
          expect(selection.refusalOf(pick), isNull);
          expect(selection.orderOf(pick), isNull);
          expect(selection.toggle(pick), isA<FileToggle$Selected>());
          expect(selection.contains(pick), isTrue);
          expect(selection.orderOf(pick), index + 1);
        }
        expect(selection.picks, picks);
        expect(selection.isEmpty, isFalse);
        expect(told, picks.length);

        expect(selection.toggle(picks.first), isA<FileToggle$Deselected>());
        expect(selection.contains(picks.first), isFalse);
        expect(selection.picks, picks.skip(1));
        expect(selection.orderOf(picks.first), isNull);
        expect(
          [for (final pick in picks.skip(1)) selection.orderOf(pick)],
          [for (var place = 1; place < picks.length; place++) place],
          reason: 'the ones after it move up',
        );
        expect(told, picks.length + 1);
      });

      test('a refused pick changes nothing and says why', () {
        final FileBrowserSelectionHarness(:selection, refused: (pick, reason)) =
            create();
        var told = 0;
        selection.addListener(() => told++);
        expect(selection.refusalOf(pick), reason);
        expect(
          selection.toggle(pick),
          isA<FileToggle$Refused>().having((r) => r.reason, 'reason', reason),
        );
        expect(selection.contains(pick), isFalse);
        expect(selection.orderOf(pick), isNull);
        expect(selection.isEmpty, isTrue);
        expect(told, 0);
      });

      test('a selected pick is not refused', () {
        final FileBrowserSelectionHarness(:selection, :picks) = create();
        selection.toggle(picks.first);
        expect(selection.refusalOf(picks.first), isNull);
      });
    });
  }
}
