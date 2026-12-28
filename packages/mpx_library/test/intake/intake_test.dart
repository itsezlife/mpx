import 'dart:io';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/testing.dart';

IntakeFile _file(String name, int size) => IntakeFile(
  source: IntakeSource.path('/tmp/$name'),
  name: name,
  size: size,
  modified: DateTime.utc(2026, 11, 20),
);

void main() {
  group('DropTracker', () {
    test('nested enters and leaves keep the drag until the last leave', () {
      final tracker = DropTracker();
      addTearDown(tracker.dispose);
      tracker
        ..add(const DropEnter(DropOffer(types: ['Files'])))
        ..add(const DropEnter(DropOffer(types: ['Files'])))
        ..add(const DropLeave());
      expect(tracker.active, isTrue, reason: 'a child left, the window not');
      tracker.add(const DropLeave());
      expect(tracker.active, isFalse);
    });

    test('the watchdog ends a drag without an over for 500 ms', () {
      fakeAsync((async) {
        final tracker = DropTracker(
          watchdog: const Duration(milliseconds: 500),
        );
        final changes = <bool>[];
        tracker.addListener(() => changes.add(tracker.active));
        tracker.add(const DropEnter(DropOffer()));
        async.elapse(const Duration(milliseconds: 400));
        tracker.add(const DropOver());
        async.elapse(const Duration(milliseconds: 400));
        expect(tracker.active, isTrue, reason: 'the over re-armed it');
        async.elapse(const Duration(milliseconds: 101));
        expect(tracker.active, isFalse);
        expect(changes, [true, false]);
        tracker.dispose();
      });
    });

    test('a silent drag goes on with its next move', () {
      fakeAsync((async) {
        final tracker = DropTracker(
          watchdog: const Duration(milliseconds: 500),
        );
        const offer = DropOffer(types: ['Files']);
        tracker
          ..add(const DropEnter(offer))
          ..add(const DropEnter(offer));
        async.elapse(const Duration(seconds: 1));
        expect(tracker.active, isFalse);
        tracker.add(const DropOver(position: Offset(1, 2)));
        expect(tracker.offer, offer);
        expect(tracker.position, const Offset(1, 2));
        tracker.add(const DropLeave());
        expect(tracker.active, isTrue, reason: 'one of two elements left');
        tracker
          ..add(const DropLeave())
          ..add(const DropOver());
        expect(tracker.active, isFalse, reason: 'left, not silent');
        tracker.dispose();
      });
    });

    test('without a watchdog a resting pointer keeps the drag', () {
      fakeAsync((async) {
        final tracker = DropTracker()..add(const DropEnter(DropOffer()));
        async.elapse(const Duration(minutes: 1));
        expect(tracker.active, isTrue);
        tracker.dispose();
      });
    });

    test('an offer gets better while the drag goes on', () {
      final tracker = DropTracker();
      addTearDown(tracker.dispose);
      var changes = 0;
      tracker
        ..addListener(() => changes++)
        ..add(const DropEnter(DropOffer(items: [DropOfferItem()])));
      expect(tracker.offer?.count, 1);
      expect(tracker.offer?.items?.single.kind, isNull, reason: 'not guessed');
      const better = DropOffer(items: [DropOfferItem(name: 'a.jpg', size: 3)]);
      tracker.add(const DropOver(offer: better));
      expect(tracker.offer?.items?.single.kind, IntakeKind.photo);
      expect(changes, 2);
      tracker.add(const DropOver(offer: better));
      expect(changes, 2, reason: 'nothing new');
    });

    test('a drop ends the drag and a later leave changes nothing', () {
      final tracker = DropTracker();
      addTearDown(tracker.dispose);
      tracker
        ..add(const DropEnter(DropOffer()))
        ..add(const DropDone([]))
        ..add(const DropLeave());
      expect(tracker.active, isFalse);
    });

    test('the files of a drop let go before do not end the next drag', () {
      final tracker = DropTracker();
      addTearDown(tracker.dispose);
      tracker
        ..add(const DropEnter(DropOffer()))
        ..add(const DropRelease())
        ..add(const DropEnter(DropOffer()));
      expect(tracker.awaitsFiles, isTrue);
      tracker.add(const DropDone([]));
      expect(tracker.active, isTrue);
      tracker.add(const DropDone([]));
      expect(tracker.active, isFalse, reason: 'a source that tells no release');
    });

    test('a drag that tells no types is offered as unknown files', () {
      final tracker = DropTracker();
      addTearDown(tracker.dispose);
      tracker.add(const DropEnter(DropOffer()));
      expect(tracker.offer?.types, isEmpty);
      expect(tracker.offer?.hasFiles, isTrue);
    });
  });

  testWidgets('the drop region takes files under the ceiling', (tester) async {
    final source = FakeDropSource();
    final drops = <IntakeDrop>[];
    final refused = <DropRefusal>[];
    DropHover? shown;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: 100, top: 50),
            child: SizedBox(
              width: 200,
              height: 200,
              child: IntakeDropRegion(
                source: source,
                maxFileBytes: 100,
                onDrop: drops.add,
                onRefused: (reason, _) => refused.add(reason),
                builder: (context, hover) {
                  shown = hover;
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        ),
      ),
    );
    source.add(
      const DropEnter(DropOffer(types: ['Files']), position: Offset(110, 60)),
    );
    await tester.pump();
    expect(shown?.position, const Offset(10, 10), reason: 'local');
    source.add(const DropOver(position: Offset(250, 200)));
    await tester.pump();
    expect(shown?.position, const Offset(150, 150), reason: 'follows over');
    source.add(
      DropDone(
        [_file('a.png', 10), _file('big.mov', 1000)],
        refusals: const [DropRefusal.notAFile],
        position: const Offset(260, 210),
      ),
    );
    await tester.pump();
    expect(shown, isNull);
    expect(drops.single.files.map((f) => f.name), ['a.png']);
    expect(
      drops.single.position,
      const Offset(160, 160),
      reason: 'which zone took it',
    );
    expect(refused, [DropRefusal.notAFile, DropRefusal.tooLarge]);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a release is told at once, with the drag as it was; the files '
      'follow', (tester) async {
    final source = FakeDropSource();
    final log = <String>[];
    final hovers = <Offset?>[];
    await tester.pumpWidget(
      IntakeDropRegion(
        source: source,
        answers: (hover) => switch (hover.position!.dy) {
          < 100 => DropAnswer.ignore,
          < 200 => DropAnswer.take,
          _ => DropAnswer.refuse,
        },
        onHover: (hover) => hovers.add(hover?.position),
        onRelease: (hover) =>
            log.add('release ${hover.offer.count} ${hover.position}'),
        onDrop: (drop) => log.add('drop ${drop.files.length}'),
        onRefused: (reason, _) => log.add('refused ${reason.name}'),
        builder: (context, hover) {
          log.add(hover == null ? 'none' : 'hover');
          return const SizedBox.expand();
        },
      ),
    );
    const offer = DropOffer(items: [DropOfferItem(name: 'a.png')]);
    expect(source.answerTo(offer, const Offset(0, 50)), DropAnswer.ignore);
    expect(source.answerTo(offer, const Offset(0, 150)), DropAnswer.take);
    log.clear();
    source.add(const DropEnter(offer, position: Offset(5, 150)));
    await tester.pump();
    source.add(const DropRelease(position: Offset(5, 160)));
    await tester.pump();
    source.add(DropDone([_file('a.png', 1)], position: const Offset(5, 160)));
    expect(hovers, const [Offset(5, 150), null]);
    expect(log, ['hover', 'release 1 Offset(5.0, 160.0)', 'none', 'drop 1']);

    log.clear();
    source.drop([_file('a.png', 1)], at: const Offset(5, 50));
    expect(log, isEmpty, reason: 'let go where nothing takes it');

    source.drop([_file('a.png', 1)], at: const Offset(5, 250));
    expect(log, ['refused notHere'], reason: 'let go where it is refused');
  });

  testWidgets('files come with the release they belong to, whichever is read '
      'first', (tester) async {
    final source = FakeDropSource();
    final released = <DropHover>[];
    final drops = <IntakeDrop>[];
    await tester.pumpWidget(
      IntakeDropRegion(
        source: source,
        onRelease: released.add,
        onDrop: drops.add,
        builder: (_, _) => const SizedBox.expand(),
      ),
    );
    const slow = DropRelease(position: Offset(1, 1));
    const quick = DropRelease(position: Offset(2, 2));
    for (final release in [slow, quick]) {
      source
        ..add(const DropEnter(DropOffer()))
        ..add(release);
    }
    source
      ..add(DropDone([_file('quick', 1)], release: quick))
      ..add(DropDone([_file('slow', 1)], release: slow));
    await tester.pump();
    expect(drops.first.release, same(released.last));
    expect(drops.last.release, same(released.first));
  });

  test('a picture without a file, a promised one and a link', () {
    const bitmap = DropOfferItem(mimeType: 'image/png', isLocalFile: false);
    const promised = DropOfferItem(
      name: 'a.gif',
      isLocalFile: false,
      isPromised: true,
    );
    const letter = DropOfferItem(
      name: 'a.pdf',
      isLocalFile: false,
      isPromised: true,
    );
    const link = DropOfferItem(isLocalFile: false);
    const file = DropOfferItem(name: 'a.png');
    expect(
      [
        for (final item in [bitmap, promised, letter, link, file])
          (item.isBitmap, item.isTakeable),
      ],
      const [
        (true, true),
        (true, true),
        (false, true),
        (false, false),
        (false, true),
      ],
    );
  });

  test('a folder is its files and those one level below, by name', () async {
    final directory = Directory.systemTemp.createTempSync('mpx_folder');
    addTearDown(() => directory.deleteSync(recursive: true));
    for (final name in ['b.txt', 'a.png', '.hidden', 'in/c.pdf', 'in/on/d']) {
      File('${directory.path}/$name')
        ..createSync(recursive: true)
        ..writeAsStringSync('x');
    }
    final files = await IntakeFiles.inFolder(directory.path);
    expect(files.map((f) => f.name), ['a.png', 'b.txt', 'c.pdf']);
    expect(await IntakeFiles.inFolder('${directory.path}/none'), isEmpty);
  });

  test('classification table', () {
    IntakeKind of({
      String? mime,
      String? name,
      bool? animated,
      bool? hasAudio,
    }) => IntakeKind.classify(
      mimeType: mime,
      name: name,
      animated: animated,
      hasAudio: hasAudio,
    );
    expect(of(mime: 'image/jpeg'), IntakeKind.photo);
    expect(of(mime: 'image/jpg'), IntakeKind.photo);
    expect(of(mime: 'image/gif'), IntakeKind.animation);
    expect(of(mime: 'image/webp', animated: true), IntakeKind.animation);
    expect(of(mime: 'image/webp'), IntakeKind.photo);
    expect(of(mime: 'image/tiff'), IntakeKind.file);
    expect(of(mime: 'video/mp4'), IntakeKind.video);
    expect(of(mime: 'video/mp4', hasAudio: false), IntakeKind.animation);
    expect(of(mime: 'audio/mpeg'), IntakeKind.audio);
    expect(of(mime: 'application/pdf'), IntakeKind.file);
    expect(of(name: 'clip.MOV'), IntakeKind.video, reason: 'by extension');
    expect(
      of(mime: 'application/octet-stream', name: 'a.gif'),
      IntakeKind.animation,
    );
    expect(of(name: 'notes'), IntakeKind.file);
    expect(of(), IntakeKind.file);
  });

  test('plain fields map to intake files', () async {
    final directory = Directory.systemTemp.createTempSync('mpx_intake');
    addTearDown(() => directory.deleteSync(recursive: true));
    final pasted = await IntakeFiles.fromBytes(
      Uint8List.fromList([1, 2, 3]),
      mimeType: 'image/png',
      directory: directory.path,
    );
    expect(pasted.mimeType, 'image/png');
    expect(pasted.size, 3);
    expect(pasted.name, endsWith('.png'));
    final path = (pasted.source as IntakeSource$Path).path;
    expect(File(path).readAsBytesSync(), [1, 2, 3]);

    final again = await IntakeFiles.fromPath(path);
    expect(again?.dedupKey, pasted.dedupKey);
    expect(again?.mimeType, 'image/png');
    expect(await IntakeFiles.fromPath('${directory.path}/missing'), isNull);
  });

  test('the fake clipboard answers what it holds', () async {
    final reader = FakeClipboardReader([_file('shot.png', 4)]);
    expect((await reader.readFiles()).single.name, 'shot.png');
    expect(reader.reads, 1);
  });
}
