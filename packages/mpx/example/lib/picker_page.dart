import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_capture/mpx_capture.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_example/emoji_panel.dart';
import 'package:mpx_example/moving_stickers.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_ui/mpx_ui.dart';

/// The media picker of the set: the device library in a `LibraryPicker`, a
/// live camera in its camera slot (`mpx_capture`'s `CameraSlotPreview`,
/// expanding into the capture surface on a tap), the system camera on a
/// long press or when the session is unavailable, and captured items first
/// in the selection. Photos and videos are edited on the viewer's page
/// (`PickerEditor`); what comes of it lives as long as the page. Edited videos
/// are made when they are picked.
class PickerPage extends StatefulWidget {
  /// Creates the page over [library]; captures land in [store] under local
  /// keys; videos play on [players].
  const PickerPage({
    required this.library,
    required this.store,
    required this.clock,
    this.players,
    super.key,
  });

  /// The device library, which the app owns.
  final MediaLibrary library;

  /// The players the viewer plays library videos on; stills when null.
  final PlayerPool? players;

  /// The bytes store captures move into.
  final IBytesStore store;

  /// The stack's playback clock.
  final PlaybackClock clock;

  @override
  State<PickerPage> createState() => _PickerPageState();
}

class _PickerPageState extends State<PickerPage> {
  MediaLibrary get _library => widget.library;
  final OrderedPickerSelection _selection = OrderedPickerSelection(cap: 10);
  // The camera's shots, oldest first: the grid shows them ahead of the
  // library and the first one opens the viewer.
  final ValueNotifier<List<PickerCapture>> _captures = ValueNotifier([]);
  late final CaptureCache _cache = CaptureCache(store: widget.store);
  static final String _edits = '${Directory.systemTemp.path}/mpx_example_edits';
  late final EditFiles _editFiles = EditFiles.directory(_edits);
  static const Transcoder _transcoder = PlatformTranscoder();
  static final bool _makesVideos =
      Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  final MovingStickers _stickers = MovingStickers();
  late final EmojiPanel _emoji = EmojiPanel(_stickers);
  late final PickerEditor _editor = PickerEditor(
    slots: EditSlots(pickEntity: _stickers.pick, textPanel: _emoji),
    entityPicture: _stickers.pictureOf,
    sourceOf: _originalOf,
    videoOf: widget.players == null ? null : _videoOf,
    excerpts: _makesVideos
        ? CaptureVideoExcerpts(
            transcoder: _transcoder,
            outputDirectory:
                '${Directory.systemTemp.path}/mpx_example_excerpts',
          )
        : null,
    files: _editFiles,
    encoder: const PlatformPixelEncoder(),
    onChanged: (key, result) {
      // An edited item is one the user means to send.
      if (result != null && _selection.orderOf(key) == null) {
        _selection.toggle(key);
      }
    },
  );
  late final AssetPipeline _pipeline = AssetPipeline(
    fetcher: _PickerFetcher(_library, widget.store, _editFiles),
    decoders: DecoderRegistry()
      ..register(MediaKind.still, const ImageCodecDecoder())
      ..register(MediaKind.animatedImage, const ImageCodecDecoder()),
  );
  late final AssetCacheScope _scope = AssetCacheScope(
    producer: _pipeline,
    clock: widget.clock,
  );
  CameraSession? _camera;
  FileIntake? _intake;
  final GlobalKey _slot = GlobalKey();

  static const _gridLabels = LibraryGridLabels(
    photo: 'Photo',
    video: 'Video',
    open: 'Open',
    select: 'Select',
    camera: 'Camera',
  );

  static const _stateLabels = LibraryPickerLabels(
    allMedia: 'Recents',
    allPhotos: 'All photos',
    allVideos: 'All videos',
    cameraAlbum: 'Camera',
    favourites: 'Favourites',
    empty: 'No photos or videos yet',
    failed: 'Your photos could not be read.',
    retry: 'Try again',
    deniedTitle: 'Access to media',
    deniedText: 'Allow access to your photos and videos to pick them.',
    allowAccess: 'Allow access',
    openSettings: 'Open Settings',
    camera: 'Camera',
    restricted: 'Access to photos is restricted on this device.',
    limitedText: 'You allowed access to some photos.',
    manage: 'Manage',
    selectMore: 'Select more photos',
    changeSettings: 'Change settings',
    partialText: 'You allowed access to some photos and videos.',
    cameraDeniedText: 'Allow camera access to take photos here.',
  );

  @override
  void initState() {
    super.initState();
    // Nothing is stored, so what a run before left is nobody's.
    unawaited(_editFiles.sweep(keep: const {}));
    unawaited(_start());
  }

  Future<PickerEditSource> _originalOf(
    LibraryAsset asset,
    CancellationToken cancellation,
  ) async {
    if (PickerCaptureKeys.keyOf(asset) case final MediaKey$Local shot) {
      final bytes = await widget.store.read(CaptureCache.cacheKeyOf(shot));
      if (bytes == null) throw StateError('$shot is gone');
      return PickerEditSource(EditSource.bytes(bytes));
    }
    return PickerEditSource.ofLibrary(_library, asset, cancellation);
  }

  Future<PickerEditVideo> _videoOf(
    LibraryAsset asset,
    CancellationToken cancellation, {
    required bool effects,
  }) async {
    final players = widget.players!;
    final key = PickerCaptureKeys.keyOf(asset);
    if (key is! MediaKey$Local) {
      return PickerEditVideo.ofLibrary(
        _library,
        asset,
        cancellation,
        players: players,
        probe: _transcoder.probe,
        effects: effects,
      );
    }
    final (path, release) = await _fileOf(asset);
    final SourceVideo source;
    try {
      source = await _transcoder.probe(path);
    } on Object {
      release();
      rethrow;
    }
    final surface = PlayerVideoSurface(
      pool: players,
      key: key,
      effects: effects,
    );
    return PickerEditVideo(
      surface: surface,
      source: source,
      sourceBytes: asset.byteSize,
      path: path,
      players: players,
      onRelease: () {
        surface.release();
        release();
      },
    );
  }

  // The file of [asset], and what lets it go. The store has no paths, so a
  // shot is written to one.
  Future<(String, VoidCallback)> _fileOf(LibraryAsset asset) async {
    if (PickerCaptureKeys.keyOf(asset) case final MediaKey$Local shot) {
      final bytes = await widget.store.read(CaptureCache.cacheKeyOf(shot));
      if (bytes == null) throw StateError('$shot is gone');
      final directory = await Directory.systemTemp.createTemp('mpx_shot');
      final file = File('${directory.path}/shot.mp4');
      await file.writeAsBytes(bytes);
      return (file.path, () => directory.deleteSync(recursive: true));
    }
    final lease = await _library.original(asset.id);
    return (lease.path, () => unawaited(lease.release()));
  }

  bool _isPicking = false;

  // What a send does: the edits that are under way are waited for, and an
  // edited video is made of its original.
  Future<void> _pick(PickerViewerItem item) async {
    if (_isPicking) return;
    _isPicking = true;
    try {
      await _editor.settled;
      if (!mounted || !_editor.maySend(item.keys)) return;
      final result = _editor.results.value[item.key];
      final messenger = ScaffoldMessenger.of(context);
      await item.close();
      final asset = item.asset;
      if (asset?.kind != LibraryAssetKind.video || result == null) return;
      final (path, release) = await _fileOf(asset!);
      try {
        final job = _transcoder.compress(
          TranscodeRequest(
            sourcePath: path,
            outputPath: '${Directory.systemTemp.path}/mpx_example_picked.mp4',
            preset: null,
            edits: PreparationEdits(
              recipe: result.recipe,
              settings: result.settings,
              overlay: result.overlay,
              motion: result.motion,
              still: result.stillFile,
              directory: _edits,
            ),
          ),
        );
        final output = await job.output;
        messenger.showSnackBar(
          SnackBar(content: Text('Made ${output.dimensions}, ${output.path}')),
        );
      } on Object catch (error) {
        messenger.showSnackBar(SnackBar(content: Text('Not made: $error')));
      } finally {
        release();
      }
    } finally {
      _isPicking = false;
    }
  }

  Future<void> _start() async {
    final camera = await const PlatformCameraSessions().open(frameRateCap: 30);
    final intake = await PlatformIntake.fileIntake();
    if (!mounted) return unawaited(camera.dispose());
    setState(() {
      _camera = camera;
      _intake = intake;
    });
  }

  @override
  void dispose() {
    _editor.dispose();
    _emoji.dispose();
    _stickers.dispose();
    unawaited(_camera?.dispose());
    _scope.dispose();
    _pipeline.dispose();
    _selection.dispose();
    _captures.dispose();
    super.dispose();
  }

  Future<void> _openCamera() async {
    final camera = _camera;
    if (camera == null || !camera.value.value.isAvailable) {
      return _systemCamera();
    }
    final box = _slot.currentContext?.findRenderObject() as RenderBox?;
    await CameraCaptureSurface.show(
      context,
      session: camera,
      labels: const CaptureSurfaceLabels(
        close: 'Close',
        shutter: 'Take a photo, hold for a video',
        switchCamera: 'Switch camera',
        flash: 'Flash',
        videoMode: 'VIDEO',
        photoMode: 'PHOTO',
      ),
      policy: CaptureSurfacePolicy.forPlatform(Theme.of(context).platform),
      outputDirectory: Directory.systemTemp.path,
      cache: _cache,
      from: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      onCaptured: (shot) {
        final key = shot.key;
        if (key == null) return;
        final output = shot.output;
        _captures.value = [
          ..._captures.value,
          PickerCapture(
            key: key,
            kind: shot.isVideo
                ? LibraryAssetKind.video
                : LibraryAssetKind.photo,
            dimensions: output.dimensions,
            duration: shot.isVideo ? output.duration : null,
            byteSize: output.size,
            created: DateTime.now(),
          ),
        ];
        _selection.toggle(key);
      },
    );
  }

  Future<void> _systemCamera() async {
    final intake = _intake;
    if (intake == null || !intake.canCaptureWithSystemCamera) return;
    final file = await intake.captureWithSystemCamera(IntakeCaptureKind.photo);
    if (file == null || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Took ${file.name}')));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      title: ListenableBuilder(
        listenable: _selection,
        builder: (context, _) =>
            Text('Media picker (${_selection.keys.length})'),
      ),
    ),
    body: AssetCacheProvider(
      scope: _scope,
      child: LibraryPicker(
        library: _library,
        selection: _selection,
        captures: _captures,
        editor: _editor,
        players: widget.players,
        labels: _gridLabels,
        stateLabels: _stateLabels,
        policy: LibraryGridPolicy.forPlatform(Theme.of(context).platform),
        cameraDenied: _camera?.value.value.state == CameraSessionState.denied,
        onCameraTap: () => unawaited(_openCamera()),
        onCameraLongPress: () => unawaited(_systemCamera()),
        onCamera: () => unawaited(_openCamera()),
        onRefused: (key, reason) => ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Not picked: ${reason.name}'))),
        cameraSlotBuilder: (context, signals) {
          final camera = _camera;
          if (camera == null) return const SizedBox.expand();
          return ValueListenableBuilder<CameraSlotSignals>(
            key: _slot,
            valueListenable: signals,
            builder: (context, value, _) => CameraSlotPreview(
              session: camera,
              paused: value.shouldPause,
              onUnavailable: (_) => setState(() {}),
              deniedBuilder: (_) => const Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.all(8),
                  child: Text(
                    'Allow access to camera',
                    style: TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
            ),
          );
        },
        viewerBottomBuilder: (context, item) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () => unawaited(_pick(item)),
                child: Text('Pick ${item.keys.length}'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The library's pictures, the camera's shots and the edited ones.
final class _PickerFetcher implements ContentFetcher {
  _PickerFetcher(MediaLibrary library, this._shots, EditFiles edits)
    : _library = LibraryFetcher(library),
      _edits = EditedFetcher(edits);

  final LibraryFetcher _library;
  final IBytesStore _shots;
  final EditedFetcher _edits;

  @override
  Future<FetchedContent> fetch(FetchRequest request) async {
    final key = request.descriptor.key;
    if (EditedFetcher.handles(key)) return _edits.fetch(request);
    if (key is! MediaKey$Local) return _library.fetch(request);
    final bytes = await _shots.read(CaptureCache.cacheKeyOf(key));
    if (bytes == null) throw FetchFailure.permanent('no shot $key');
    return FetchedContent.bytes(bytes);
  }

  @override
  bool needsDownload(MediaKey key) =>
      LibraryFetcher.handles(key) && _library.needsDownload(key);
}
