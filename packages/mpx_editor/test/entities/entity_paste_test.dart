import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';

// The picture is 900 x 600, so a third of its height is 200. The test font's
// letters are squares: 100 at the first size, so two lines fit.
const _source = MediaDimensions(900, 600);

EntitiesController _editing(EntitiesPolicy policy) {
  final tool = EntitiesController(source: _source, policy: policy);
  addTearDown(tool.dispose);
  return tool..addText();
}

double _size(EntitiesController tool) =>
    (tool.selected! as EditEntity$Text).size;

void main() {
  for (final (name, policy, shrunk) in [
    // Four lines are twice too high: at once to a half.
    ('Android', EntitiesPolicy.$Android, 0.5 / 9),
    ('iOS', EntitiesPolicy.$IOS, 0.5 / 9),
    // Seven tenths-steps: the first to be 200 or less.
    ('desktop', EntitiesPolicy.$Desktop, 0.4783 / 9),
    ('web', EntitiesPolicy.$Web, 0.4783 / 9),
  ]) {
    group(name, () {
      test('a large paste gets smaller letters', () {
        final tool = _editing(
          policy.copyWith(
            minTextSize: 0.1 / 9,
            textSize: 1 / 9,
            textByShorterSide: false,
          ),
        )..editText('a\nb\nc\nd');
        expect(_size(tool), closeTo(shrunk, 1e-4));
      });

      test('no smaller than the smallest', () {
        final tool = _editing(policy)..editText('line\n' * 40);
        expect(_size(tool), closeTo(policy.textSizesOn(_source).least, 1e-5));
      });

      test('a paste that fits and what is typed do not', () {
        final tool = _editing(policy)..editText('aa\nbb');
        final first = policy.textSizesOn(_source).first;
        expect(_size(tool), closeTo(first, 1e-5));
        for (var i = 0; i < 12; i++) {
          tool.editText('${(tool.selected! as EditEntity$Text).text}\nc');
        }
        expect(_size(tool), closeTo(first, 1e-5));
      });
    });
  }

  test('a dropped edit has its letters back, and the next text its size', () {
    final tool = _editing(EntitiesPolicy.$Android)
      ..editText('one')
      ..commitEdit()
      ..startEdit()
      ..editText('one\n2\n3\n4\n5\n6');
    expect(_size(tool), lessThan(1 / 9));
    tool.cancelEdit();
    expect(_size(tool), closeTo(1 / 9, 1e-5));
    expect(tool.look.size, 1 / 9);
  });

  test('a scaled text is judged as it is seen', () {
    final tool = EntitiesController(
      source: _source,
      policy: EntitiesPolicy.$Android,
      part: EntitiesPart([
        EditEntity$Text(
          id: const EntityId('text'),
          placement: EntityPlacement(center: SourcePoint(450, 300), scale: 0.5),
          text: 'a',
          style: EntityTextStyle.plain,
          color: const EditColor(0xFFFFFFFF),
          typeface: const TypefaceKey('default'),
          align: EntityTextAlign.center,
          size: 1 / 9,
          maxWidth: 880,
        ),
      ]),
    );
    addTearDown(tool.dispose);
    tool
      ..startEdit(const EntityId('text'))
      ..editText('a\nb\nc\nd');
    expect(_size(tool), closeTo(1 / 9, 1e-5));
  });
}
