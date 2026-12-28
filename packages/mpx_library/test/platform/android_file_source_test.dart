import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_library/src/platform/android_file_source.dart';
import 'package:mpx_library/src/platform/android_storage_wire.dart';
import 'package:mpx_library/src/platform/save_platform.dart';
import 'package:mpx_library/testing.dart';

import '../files/file_tree.dart';

const _methods = MethodChannel('test.mpx.library/android-files');
const _events = EventChannel('test.mpx.library/android-files/events');
const _device = FileRootId('device');

/// The plugin's storage side as the Dart side sees it.
final class _NativeStorage {
  _NativeStorage(this.messenger) {
    messenger
      ..setMockMethodCallHandler(_methods, _handle)
      ..setMockStreamHandler(
        _events,
        MockStreamHandler.inline(onListen: (_, sink) => _sink = sink),
      );
    addTearDown(() {
      messenger
        ..setMockMethodCallHandler(_methods, null)
        ..setMockStreamHandler(_events, null);
    });
  }

  final TestDefaultBinaryMessenger messenger;
  MockStreamHandlerEventSink? _sink;

  int sdk = 28;
  bool allFiles = false;
  bool legacy = true;
  AndroidReadAccess read = AndroidReadAccess.granted;
  List<AndroidVolume> volumes = [];
  bool fails = false;
  bool failsRequest = false;
  int requests = 0;
  String? downloads;

  Future<Object?> _handle(MethodCall call) async {
    switch (call.method) {
      case 'storage':
        if (fails) throw PlatformException(code: 'failed', message: '/secret');
        return const AndroidStorageCodec().encode(
          AndroidStorage(
            sdk: sdk,
            allFiles: allFiles,
            legacy: legacy,
            read: read,
            volumes: volumes,
            downloads: downloads,
          ),
        );
      case 'requestAccess':
        requests++;
        if (failsRequest) {
          throw PlatformException(code: 'busy', message: '/secret');
        }
        read = AndroidReadAccess.granted;
        return null;
    }
    return null;
  }

  /// A volume was mounted or removed; completes when the source has read it.
  Future<void> changed() async {
    _sink!.success(null);
    await pumpEventQueue();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _NativeStorage native;

  setUp(
    () => native = _NativeStorage(
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger,
    ),
  );

  AndroidFileSource create() => AndroidFileSource(
    methods: _methods,
    events: _events,
    watchLifecycle: false,
  );

  FileSourceContract.run(() async {
    final tree = contractTree();
    native.volumes = [AndroidVolume(path: tree.path, primary: true)];
    return FileSourceHarness(
      source: create(),
      walked: _device,
      takeAway: () async {
        native.volumes = [];
        await native.changed();
      },
      withholdAccess: () async {
        native.read = AndroidReadAccess.notAsked;
        await native.changed();
      },
    );
  });

  group('the reach and access of a storage root', () {
    const walked = FileReach.walked();
    const picker = FileReach.systemPicker();
    const available = FileRootAccess.available;
    for (final (sdk, allFiles, legacy, read, reach, access) in [
      // API 28 and below: the read permission decides.
      (24, false, true, AndroidReadAccess.granted, walked, available),
      (
        28,
        false,
        true,
        AndroidReadAccess.notAsked,
        walked,
        FileRootAccess.needsGrant,
      ),
      (
        28,
        false,
        true,
        AndroidReadAccess.denied,
        walked,
        FileRootAccess.denied,
      ),
      (28, false, true, AndroidReadAccess.undeclared, picker, available),
      // API 29: only an app on the old storage model reads the tree.
      (29, false, true, AndroidReadAccess.granted, walked, available),
      (29, false, false, AndroidReadAccess.granted, picker, available),
      // API 30 and up: all-files access, whatever the read permission says.
      (30, false, true, AndroidReadAccess.granted, picker, available),
      (30, true, false, AndroidReadAccess.undeclared, walked, available),
      (34, false, false, AndroidReadAccess.denied, picker, available),
      (36, true, false, AndroidReadAccess.denied, walked, available),
    ]) {
      test('API $sdk, all files $allFiles, legacy $legacy, ${read.name}', () {
        final storage = AndroidStorage(
          sdk: sdk,
          allFiles: allFiles,
          legacy: legacy,
          read: read,
        );
        expect((storage.reach, storage.access), (reach, access));
      });
    }
  });

  test('offers the device storage, then each removable volume by its '
      'label', () async {
    native
      ..sdk = 34
      ..volumes = const [
        AndroidVolume(path: '/storage/AB', uuid: 'AB', label: 'Card'),
        AndroidVolume(path: '/storage/emulated/0', primary: true),
      ];
    final source = create();
    addTearDown(source.dispose);
    expect(await source.roots(), const [
      FileRoot(
        id: _device,
        kind: FileRootKind.deviceStorage,
        reach: FileReach.systemPicker(),
      ),
      FileRoot(
        id: FileRootId('volume:AB'),
        kind: FileRootKind.removableStorage,
        reach: FileReach.systemPicker(),
        name: 'Card',
      ),
    ]);
  });

  test('all-files access granted meanwhile turns the roots walked', () async {
    final tree = contractTree();
    native
      ..sdk = 34
      ..volumes = [AndroidVolume(path: tree.path, primary: true)];
    final source = create();
    addTearDown(source.dispose);
    await source.roots();
    var rootChanges = 0;
    source.rootsChanged.addListener(() => rootChanges++);
    native.allFiles = true;
    await source.refresh();
    expect(rootChanges, 1);
    expect((await source.roots()).single.reach, const FileReach.walked());
    await source.refresh();
    expect(rootChanges, 1, reason: 'nothing changed');
  });

  test('asks the system once for a root that needs a grant', () async {
    native
      ..read = AndroidReadAccess.notAsked
      ..volumes = [AndroidVolume(path: contractTree().path, primary: true)];
    final source = create();
    addTearDown(source.dispose);
    await source.roots();
    expect(await source.requestAccess(_device), FileRootAccess.available);
    await source.requestAccess(_device);
    expect(native.requests, 1);
  });

  test('a platform that does not answer offers no storage and reports the '
      'code alone', () async {
    final diagnostics = RecordingDiagnostics.install();
    native.fails = true;
    final source = create();
    addTearDown(source.dispose);
    expect(await source.roots(), isEmpty);
    expect(diagnostics.whereOp(FilesOp.rootsFailed), [
      isMpxEvent(fields: {'code': 'failed'}),
    ]);
    final event = diagnostics.whereOp(FilesOp.rootsFailed).single;
    expect('${event.error}', 'PlatformException(failed)');
    expect(event.stackTrace, isNotNull);
    expect('${diagnostics.events}', isNot(contains('secret')));
  });

  test('a refused request keeps its error and its stack', () async {
    final diagnostics = RecordingDiagnostics.install();
    native
      ..read = AndroidReadAccess.notAsked
      ..failsRequest = true
      ..volumes = [AndroidVolume(path: contractTree().path, primary: true)];
    final source = create();
    addTearDown(source.dispose);
    await source.roots();
    await source.requestAccess(_device);
    final event = diagnostics.whereOp(FilesOp.rootsFailed).single;
    expect(event.fields, {'code': 'busy'});
    expect('${event.error}', 'PlatformException(busy)');
    expect(event.stackTrace, isNotNull);
    expect('${diagnostics.events}', isNot(contains('secret')));
  });

  group('PlatformFileSource', () {
    FileSource? over(SavePlatform platform, {String? appFolder}) =>
        PlatformFileSource.over(
          platform: platform,
          appFolder: appFolder,
          methods: _methods,
          events: _events,
        );

    test('Android: the storage, the app folder that exists, the '
        'gallery', () async {
      final app = contractTree();
      native.volumes = [AndroidVolume(path: app.path, primary: true)];
      final source = over(SavePlatform.android, appFolder: app.path)!;
      addTearDown(source.dispose);
      expect((await source.roots()).map((r) => (r.kind, r.reach)), const [
        (FileRootKind.deviceStorage, FileReach.walked()),
        (FileRootKind.appFolder, FileReach.walked()),
        (FileRootKind.gallery, FileReach.mediaLibrary()),
      ]);
      app.deleteSync(recursive: true);
      expect(
        (await source.roots()).map((r) => r.kind),
        isNot(contains(FileRootKind.appFolder)),
      );
    });

    test('iOS: the gallery and the system picker', () async {
      final source = over(SavePlatform.ios)!;
      addTearDown(source.dispose);
      expect((await source.roots()).map((r) => (r.kind, r.reach)), const [
        (FileRootKind.gallery, FileReach.mediaLibrary()),
        (FileRootKind.systemFiles, FileReach.systemPicker()),
      ]);
    });

    test('no source on the desktops and the web', () {
      for (final platform in SavePlatform.values) {
        if (platform case SavePlatform.android || SavePlatform.ios) continue;
        expect(over(platform), isNull, reason: platform.name);
      }
    });
  });

  group('PlatformRecentFiles', () {
    test('Android: the Downloads folder and the folders the host '
        'names', () async {
      final downloads = contractTree();
      final more = contractTree();
      native.downloads = downloads.path;
      final files = PlatformRecentFiles.over(
        platform: SavePlatform.android,
        folders: [more.path],
        methods: _methods,
      )!;
      final page = await files.page(limit: 10) as RecentFilesOutcome$Page;
      expect(page.files, hasLength(6));
      expect(page.files.first.name, 'b.txt');
    });

    test('no local source elsewhere', () {
      for (final platform in SavePlatform.values) {
        if (platform == SavePlatform.android) continue;
        expect(
          PlatformRecentFiles.over(platform: platform),
          isNull,
          reason: platform.name,
        );
      }
    });
  });

  test('the storage map is refused when a key is missing or wrong', () {
    const codec = AndroidStorageCodec();
    const storage = AndroidStorage(
      sdk: 34,
      allFiles: true,
      legacy: false,
      read: AndroidReadAccess.undeclared,
      volumes: [AndroidVolume(path: '/a', uuid: 'AB', label: 'Card')],
      downloads: '/d',
    );
    final map = codec.encode(storage);
    expect(codec.decode(map), storage);
    expect(() => codec.decode({...map}..remove('sdk')), throwsFormatException);
    expect(
      () => codec.decode({...map, 'read': 'maybe'}),
      throwsFormatException,
    );
  });
}
