import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor/testing.dart';

const _teal = EditColor(0xFF008080);
const _pink = EditColor(0x80FF66AA);

void main() {
  ColorPalette open([EditorMemory? store]) {
    final palette = ColorPalette(memory: ColorMemory(store));
    addTearDown(palette.dispose);
    return palette;
  }

  test('nine presets and five recent colours, two rows of seven', () {
    expect(open().value.colors, hasLength(14));
  });

  test('a new colour goes to the front, and the oldest goes', () {
    final palette = open()
      ..take(_teal)
      ..take(_pink);

    expect(palette.value.recents, [
      _pink,
      _teal,
      ...ColorPalette.standardRecents.take(3),
    ]);
    expect(palette.value.presets, ColorPalette.standardPresets);
  });

  test('one that is there stays where it is', () {
    final palette = open()..take(_teal);
    final before = palette.value;
    palette
      ..take(before.recents[3])
      ..take(ColorPalette.standardPresets[2])
      ..take(_teal);

    expect(palette.value, before);
  });

  test('the recent colours are there again the next time', () async {
    final store = FakeEditorMemory();
    open(store)
      ..take(_teal)
      ..take(_pink);
    await pumpEventQueue();

    final next = open(store);
    await pumpEventQueue();
    expect(next.value.recents.take(2), [_pink, _teal]);
    expect(next.value.recents, hasLength(5));
  });

  test('a colour taken before the store answered counts', () async {
    final store = FakeEditorMemory({'color.recents': 'FF123456'});
    final palette = open(store)..take(_teal);
    await pumpEventQueue();

    expect(palette.value.recents.first, _teal);
    expect(palette.value.recents, isNot(contains(const EditColor(0xFF123456))));
  });

  test('a store with fewer or more colours fills the same places', () async {
    final few = open(FakeEditorMemory({'color.recents': 'FF123456'}));
    final many = open(
      FakeEditorMemory({
        'color.recents': List.generate(9, (i) => 'FF00000$i').join(','),
      }),
    );
    await pumpEventQueue();

    expect(few.value.recents, [
      const EditColor(0xFF123456),
      ...ColorPalette.standardRecents.skip(1),
    ]);
    expect(many.value.recents, hasLength(5));
  });

  test('a tool\'s own colour is remembered beside the others', () async {
    final store = FakeEditorMemory();
    final memory = ColorMemory(store);
    expect(await memory.colorOf(ColorMemory.text), isNull);
    await memory.keep(ColorMemory.text, _pink);

    expect(await ColorMemory(store).colorOf(ColorMemory.text), _pink);
    expect(store.values.keys, ['text.color']);
    expect(await const ColorMemory(null).colorOf(ColorMemory.text), isNull);
  });

  test('a store that fails is told, and stops nothing', () async {
    final recorder = RecordingDiagnostics.install();

    final store = FakeEditorMemory({'color.recents': 'red'});
    final palette = open(store);
    await pumpEventQueue();
    expect(
      recorder.events.single,
      isMpxEvent(
        op: EditOp.memoryFailed,
        fields: {'what': 'colour'},
        error: isFormatException,
      ),
    );
    store.failure = Exception('full');
    palette.take(_teal);
    await pumpEventQueue();
    expect(recorder.whereOp(EditOp.memoryFailed), hasLength(2));
    expect(palette.value.recents.first, _teal);
  });

  test('the codec reads what it wrote, and names what it cannot read', () {
    const codec = ColorListCodec();
    for (final colors in const [
      <EditColor>[],
      [_teal],
      [_teal, _pink, EditColor(0)],
    ]) {
      expect(codec.decode(codec.encode(colors)), colors);
    }
    expect(codec.encode(const [_pink, EditColor(0)]), '80FF66AA,00000000');
    for (final wrong in const ['FF0A84F', 'FF0A84FF,', 'FF0A84FF,+1234567']) {
      expect(
        () => codec.decode(wrong),
        throwsA(
          isFormatException.having(
            (error) => error.message,
            'message',
            startsWith('colour ${wrong.contains(',') ? 1 : 0}:'),
          ),
        ),
      );
    }
  });
}
