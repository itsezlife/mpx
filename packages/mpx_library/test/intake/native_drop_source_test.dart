/// The native drop source over the plugin's own regions.
///
/// **Seam:** [NativeDropSource.wrap] and its events; the plugin's callbacks
/// are called as it calls them (the region first, then the monitor), over a
/// session made of fake items. No native library is loaded.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/src/intake/native_drop_intake.dart';
import 'package:super_clipboard/super_clipboard.dart' as clipboard;
import 'package:super_drag_and_drop/super_drag_and_drop.dart' as dnd;

class _Reader extends clipboard.DataReader {
  _Reader(this.uri);

  final Uri uri;

  @override
  bool canProvide(clipboard.DataFormat format) => true;

  @override
  clipboard.ReadProgress? getValue<T extends Object>(
    clipboard.ValueFormat<T> format,
    clipboard.AsyncValueChanged<T?> onValue, {
    ValueChanged<Object>? onError,
  }) {
    scheduleMicrotask(() => onValue(uri as T));
    return _Progress();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Progress implements clipboard.ReadProgress {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Item extends dnd.DropItem {
  _Item(this.path) : dataReader = _Reader(path);
  _Item.link() : path = Uri.parse('https://a.b/c'), dataReader = null;

  final Uri path;

  @override
  final clipboard.DataReader? dataReader;

  @override
  Object? get localData => null;

  @override
  bool canProvide(clipboard.DataFormat f) => dataReader != null;

  @override
  List<String> get platformFormats => [
    if (dataReader == null) 'public.url' else 'public.file-url',
  ];
}

class _Session extends dnd.DropSession {
  _Session(this.items, {this.allowsCopy = true});

  @override
  final List<dnd.DropItem> items;

  final bool allowsCopy;

  @override
  Listenable get onDisposed => ChangeNotifier();

  @override
  Set<dnd.DropOperation> get allowedOperations => {
    if (allowsCopy) dnd.DropOperation.copy else dnd.DropOperation.move,
  };
}

final class _Plugin {
  _Plugin({DropAccepts? accepts}) {
    source.events.listen(events.add);
    _monitor =
        source.wrap(const SizedBox(), accepts: accepts) as dnd.DropMonitor;
    _region = _monitor.child! as dnd.DropRegion;
  }

  final source = NativeDropSource();
  final events = <DropEvent>[];
  late final dnd.DropMonitor _monitor;
  late final dnd.DropRegion _region;

  Future<dnd.DropOperation> over(
    _Session session,
    Offset at, {
    bool isInside = true,
  }) async {
    final position = dnd.DropPosition(local: at, global: at);
    final answer = isInside
        ? await _region.onDropOver(
            dnd.DropOverEvent(session: session, position: position),
          )
        : dnd.DropOperation.none;
    _monitor.onDropOver!(
      dnd.MonitorDropOverEvent(
        session: session,
        position: position,
        isInside: isInside,
      ),
    );
    return answer;
  }

  void leave(_Session session) =>
      _monitor.onDropLeave!(dnd.DropEvent(session: session));

  Future<void> drop(_Session session, Offset at) => _region.onPerformDrop(
    dnd.PerformDropEvent(
      session: session,
      position: dnd.DropPosition(local: at, global: at),
      acceptedOperation: dnd.DropOperation.copy,
    ),
  );
}

void main() {
  late Directory directory;
  setUp(() => directory = Directory.systemTemp.createTempSync('mpx_native'));
  tearDown(() => directory.deleteSync(recursive: true));

  _Item file(String name, [String text = 'abc']) {
    final file = File('${directory.path}/$name')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    return _Item(file.uri);
  }

  Future<void> read() => Future<void>.delayed(const Duration(milliseconds: 50));

  test('the count is told at once, names, sizes and folders a moment '
      'later', () async {
    final plugin = _Plugin();
    file('box/inside.txt');
    final session = _Session([
      file('a b.jpg'),
      _Item(Directory('${directory.path}/box').uri),
    ]);
    await plugin.over(session, const Offset(1, 1));
    final enter = plugin.events.single as DropEnter;
    expect(enter.offer.count, 2);
    expect(enter.offer.items!.first.name, isNull);
    await read();
    final better = (plugin.events.last as DropOver).offer!;
    expect(better.items, const [
      DropOfferItem(name: 'a b.jpg', size: 3, isFolder: false),
      DropOfferItem(name: 'box', isFolder: true),
    ]);
    await plugin.over(session, const Offset(2, 2));
    expect((plugin.events.last as DropOver).offer, isNull, reason: 'same');
    expect(plugin.events, hasLength(3), reason: 'read once');
  });

  test('what the system does not let be read before the drop stays unknown; '
      'a folder is one by its address', () async {
    final plugin = _Plugin();
    final session = _Session([
      _Item(Uri.parse('file:///not/there/a.jpg')),
      _Item(Uri.parse('file:///not/there/box/')),
    ]);
    await plugin.over(session, Offset.zero);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect((plugin.events.last as DropOver).offer!.items, const [
      DropOfferItem(name: 'a.jpg'),
      DropOfferItem(name: 'box', isFolder: true),
    ]);
  });

  test('where the host takes nothing the pointer says so and the drag goes '
      'on; the leave after it is told', () async {
    final plugin = _Plugin(accepts: (_, at) => at!.dy > 10);
    final session = _Session([file('a.jpg')]);
    expect(await plugin.over(session, Offset.zero), dnd.DropOperation.none);
    expect(plugin.events.single, isA<DropEnter>());
    expect(
      await plugin.over(session, const Offset(0, 20)),
      dnd.DropOperation.copy,
    );
    await plugin.over(session, Offset.zero);
    expect(plugin.events.whereType<DropLeave>(), isEmpty);
    plugin
      ..leave(session)
      ..leave(session);
    expect(plugin.events.whereType<DropLeave>(), hasLength(1));
    // What is read after the leave is not told.
    await read();
    expect(plugin.events.last, isA<DropLeave>());
  });

  test('something over the region ends the drag for it', () async {
    final plugin = _Plugin();
    final session = _Session([file('a.jpg')]);
    await plugin.over(session, Offset.zero);
    await plugin.over(session, Offset.zero, isInside: false);
    expect(plugin.events.last, isA<DropLeave>());
    await plugin.over(session, Offset.zero);
    expect(plugin.events.last, isA<DropEnter>());
  });

  test('a drag that allows no copy never enters', () async {
    final plugin = _Plugin();
    final session = _Session([file('a.jpg')], allowsCopy: false);
    expect(await plugin.over(session, Offset.zero), dnd.DropOperation.none);
    expect(plugin.events, isEmpty);
  });

  test('a drop is told before its files; a folder comes as its files, a '
      'link is refused', () async {
    final plugin = _Plugin();
    file('box/b.txt');
    file('box/a.txt');
    final session = _Session([
      file('one.jpg'),
      _Item(Directory('${directory.path}/box').uri),
      _Item.link(),
    ]);
    await plugin.over(session, Offset.zero);
    final dropped = plugin.drop(session, const Offset(3, 4));
    expect(
      plugin.events.last,
      isA<DropRelease>().having((e) => e.position, 'at', const Offset(3, 4)),
    );
    plugin.leave(session);
    await dropped;
    expect(plugin.events.whereType<DropLeave>(), isEmpty);
    final done = plugin.events.last as DropDone;
    expect(done.files.map((f) => f.name), ['one.jpg', 'a.txt', 'b.txt']);
    expect(done.refused, 1);
  });

  test('a link is told as no file', () async {
    final plugin = _Plugin();
    await plugin.over(_Session([_Item.link()]), Offset.zero);
    final offer = (plugin.events.single as DropEnter).offer;
    expect(offer.hasFiles, isFalse);
    expect(offer.items, const [DropOfferItem(isLocalFile: false)]);
  });
}
