/// The web intake in a real browser:
/// `flutter test --platform chrome test/web`. The VM gate skips it
/// (`@TestOn`), and `unit_test.dart` does not import it: `package:web`
/// does not compile for the VM.
@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:web/web.dart' as web;

void main() {
  test('the platform routes are the web ones', () async {
    expect(PlatformIntake.dropSource(), isNotNull);
    expect(PlatformIntake.clipboardReader(), isNotNull);
    final intake = await PlatformIntake.fileIntake();
    expect(intake.canCaptureWithSystemCamera, isFalse);
  });

  // What the browser is told by it (`dropEffect`) cannot be read here: a
  // transfer that no real drag made ignores it.
  testWidgets('a move asks the region whether it takes the drag', (
    tester,
  ) async {
    final source = PlatformIntake.dropSource()!;
    final events = <DropEvent>[];
    addTearDown(source.events.listen(events.add).cancel);
    final asked = <Offset?>[];
    DropAnswer answers(DropOffer offer, Offset? at) {
      asked.add(at);
      return DropAnswer.refuse;
    }

    void fire(String type) => web.document.dispatchEvent(
      web.DragEvent(
        type,
        web.DragEventInit(
          dataTransfer: web.DataTransfer(),
          clientX: 1,
          clientY: 2,
          cancelable: true,
        ),
      ),
    );
    await tester.pumpWidget(
      source.wrap(const SizedBox.shrink(), answers: answers),
    );
    fire('dragenter');
    fire('dragover');
    expect(asked.toSet(), {const Offset(1, 2)});
    fire('drop');
    await tester.pump();
    expect(
      events.last,
      isA<DropRelease>().having((e) => e.isRefused, 'refused', isTrue),
      reason: 'let go where it is refused, nothing is read',
    );
    asked.clear();
    await tester.pumpWidget(const SizedBox.shrink());
    fire('dragover');
    expect(asked, isEmpty, reason: 'the region is gone');
  });

  test('DOM drags come out as drop events with blob files', () async {
    final source = PlatformIntake.dropSource()!;
    final events = <DropEvent>[];
    final subscription = source.events.listen(events.add);
    final transfer = web.DataTransfer();
    transfer.items.add(
      web.File(
        ['abc'.toJS].toJS,
        'a.png',
        web.FilePropertyBag(type: 'image/png'),
      ),
    );
    void fire(String type) => web.document.dispatchEvent(
      web.DragEvent(
        type,
        web.DragEventInit(dataTransfer: transfer, clientX: 30, clientY: 40),
      ),
    );
    fire('dragenter');
    fire('dragover');
    fire('drop');
    await pumpEventQueue();
    await subscription.cancel();

    expect(events.first, isA<DropEnter>());
    expect((events.first as DropEnter).offer.types, contains('Files'));
    expect((events.first as DropEnter).offer.items, const [
      DropOfferItem(mimeType: 'image/png'),
    ]);
    expect(events[1], isA<DropOver>());
    expect(events[2], isA<DropRelease>());
    final done = events.last as DropDone;
    expect(done.files.single.name, 'a.png');
    expect(done.files.single.size, 3);
    expect(done.files.single.source, isA<IntakeSource$Blob>());
    expect(done.position, const Offset(30, 40));
    expect((events[1] as DropOver).position, const Offset(30, 40));
  });

  test(
    'what comes beside a dragged file is told of it, not one more thing',
    () async {
      final source = PlatformIntake.dropSource()!;
      final events = <DropEvent>[];
      final subscription = source.events.listen(events.add);
      final transfer = web.DataTransfer()
        ..setData('text/uri-list', 'https://a.b/c.png');
      transfer.items.add(
        web.File(
          ['a'.toJS].toJS,
          'c.png',
          web.FilePropertyBag(type: 'image/png'),
        ),
      );
      web.document.dispatchEvent(
        web.DragEvent('dragenter', web.DragEventInit(dataTransfer: transfer)),
      );
      await pumpEventQueue();
      await subscription.cancel();
      expect((events.single as DropEnter).offer.items, const [
        DropOfferItem(mimeType: 'image/png'),
      ]);
    },
  );

  test('a pick ends empty when the window returns from the dialog with '
      'nothing', () async {
    final intake = await PlatformIntake.fileIntake();
    final pick = intake.pickFiles(filter: IntakeFilter.images);
    web.window.dispatchEvent(web.Event('focus'));
    expect(await pick.timeout(const Duration(seconds: 3)), isEmpty);
  });
}
