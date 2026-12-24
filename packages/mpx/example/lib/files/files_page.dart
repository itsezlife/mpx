import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_example/files/files_demo.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/mpx_ui.dart';

/// The file browser of the set in a bare route: a `FileBrowser` in the look
/// of the platform over a [FilesDemo], the device library behind its gallery
/// root, and a line that says what was picked.
class FilesPage extends StatefulWidget {
  /// Creates the page over [library].
  const FilesPage({
    required this.library,
    required this.clock,
    this.open = FilesDemo.open,
    super.key,
  });

  /// The device library, which the app owns.
  final MediaLibrary library;

  /// The stack's playback clock.
  final PlaybackClock clock;

  /// Opens what is browsed; the page disposes it.
  final Future<FilesDemo> Function() open;

  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  final OrderedFileSelection _selection = OrderedFileSelection(cap: 10);
  // The gallery level's thumbnails come from the library.
  late final AssetPipeline _pipeline = AssetPipeline(
    fetcher: LibraryFetcher(widget.library),
    decoders: DecoderRegistry()
      ..register(MediaKind.still, const ImageCodecDecoder())
      ..register(MediaKind.animatedImage, const ImageCodecDecoder()),
  );
  late final AssetCacheScope _scope = AssetCacheScope(
    producer: _pipeline,
    clock: widget.clock,
  );
  FilesDemo? _demo;
  FileBrowserController? _browser;
  List<FilePick> _delivered = const [];

  late final TargetPlatform _platform = Theme.of(context).platform;

  late final FileBrowserSkin _skin = FileBrowserSkin(
    style: FileBrowserStyle.forPlatform(_platform),
    tokens: const FileBrowserTokens(
      field: Color(0xFF1C1C1D),
      buttonFill: Color(0xFF1C1C1D),
    ),
    labels: FileBrowserLabels(
      sizes: const FileSizeLabels(
        bytes: 'B',
        kilobytes: 'KB',
        megabytes: 'MB',
        gigabytes: 'GB',
      ),
      title: 'Files',
      back: 'Back',
      search: 'Search',
      clearSearch: 'Clear',
      closeSearch: 'Close search',
      sortByDate: 'Sort by date',
      sortByName: 'Sort by name',
      rootOf: (root) => switch (root.kind) {
        FileRootKind.deviceStorage => const FileBrowserText(
          'Internal storage',
          'Browse the device',
        ),
        FileRootKind.removableStorage => FileBrowserText(
          root.name ?? 'SD card',
          'Browse the card',
        ),
        FileRootKind.appFolder => const FileBrowserText(
          'Demo folder',
          'Made-up files of this app',
        ),
        FileRootKind.gallery => const FileBrowserText(
          'Gallery',
          'Photos and videos as files',
        ),
        FileRootKind.systemFiles => const FileBrowserText('Choose from Files'),
        FileRootKind.host => FileBrowserText(root.name ?? 'Folder'),
      },
      folder: 'Folder',
      pickedElsewhere: 'Picked elsewhere',
      recentFiles: 'Recent files',
      sentFiles: 'Recently sent files',
      filesByName: 'Files A-Z',
      loading: 'Loading files',
      noFiles: const FileBrowserText('No recent files'),
      emptyFolder: const FileBrowserText('Empty folder'),
      noResults: (query) => FileBrowserText('No results', 'Nothing for $query'),
      searchFailed: (_) => const FileBrowserText(
        'Search failed',
        'Not every place could be searched.',
      ),
      noAccess: (_) => const FileBrowserText(
        'No access to files',
        'Allow access to browse them.',
      ),
      allowAccess: 'Allow access',
      dateOf: DateFormat.yMMMd().format,
    ),
  );

  static const _gridLabels = LibraryGridLabels(
    photo: 'Photo',
    video: 'Video',
    open: 'Open',
    select: 'Select',
    gif: 'GIF',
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
    unawaited(_start());
  }

  Future<void> _start() async {
    final demo = await widget.open();
    if (!mounted) return demo.dispose();
    setState(() {
      _demo = demo;
      _browser = FileBrowserController(
        source: demo.source,
        intake: demo.intake,
        selection: _selection,
        recents: demo.recents,
        policy: FileBrowserPolicy.forPlatform(_platform),
        onEvent: _onEvent,
      );
    });
  }

  @override
  void dispose() {
    _browser?.dispose();
    unawaited(_demo?.dispose());
    _selection.dispose();
    _scope.dispose();
    _pipeline.dispose();
    super.dispose();
  }

  void _onEvent(FileBrowserEvent event) {
    switch (event) {
      case FileBrowserEvent$Delivered(:final picks):
        setState(() => _delivered = picks);
        // A picker would close here; the demo stays open for the next pick.
        _browser?.resumePicking();
      case FileBrowserEvent$Refused(:final reason):
        _say(switch (reason) {
          FileRefusal$Unreadable() => 'The file cannot be read',
          FileRefusal$Filtered() => 'Not a file of this kind',
          FileRefusal$Empty() => 'The file is empty',
          FileRefusal$TooLarge() => 'The file is too large',
          FileRefusal$Cap() => 'No more files can be picked',
          FileRefusal$Host() => 'Not picked',
        });
      case FileBrowserEvent$LevelLost():
        _say('The folder cannot be opened');
      case FileBrowserEvent$SystemPickFailed():
        _say('The system picker did not open');
      case FileBrowserEvent$SelectingChanged():
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _offerSelect(IntakeFile file, Rect row) async {
    final screen = Offset.zero & MediaQuery.sizeOf(context);
    final chosen = await showMenu<bool>(
      context: context,
      position: RelativeRect.fromRect(row, screen),
      items: const [PopupMenuItem(value: true, child: Text('Select'))],
    );
    if (mounted && (chosen ?? false)) _browser?.select(file);
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: ThemeData.dark(),
    child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        bottomNavigationBar: _PickedLine(
          selection: _selection,
          delivered: _delivered,
        ),
        body: switch (_browser) {
          null => const SizedBox.expand(),
          final browser => AssetCacheProvider(
            scope: _scope,
            child: FileBrowser(
              controller: browser,
              skin: _skin,
              onBack: () => unawaited(Navigator.of(context).maybePop()),
              onOfferSelect: (file, row) => unawaited(_offerSelect(file, row)),
              gallery: FileBrowserGallery(
                library: widget.library,
                labels: _gridLabels,
                stateLabels: _stateLabels,
              ),
            ),
          ),
        },
      ),
    ),
  );
}

/// What is selected, or what the last tap delivered.
class _PickedLine extends StatelessWidget {
  const _PickedLine({required this.selection, required this.delivered});

  final OrderedFileSelection selection;
  final List<FilePick> delivered;

  static String _namesOf(List<FilePick> picks) =>
      [for (final pick in picks) pick.name ?? 'unnamed'].join(', ');

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFF2A2A2A),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: ListenableBuilder(
          listenable: selection,
          builder: (context, _) => Text(
            switch ((selection.picks, delivered)) {
              ([], []) => 'Nothing picked',
              ([], final picks) => 'Delivered: ${_namesOf(picks)}',
              (final picks, _) =>
                'Selected ${picks.length}: ${_namesOf(picks)}',
            },
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    ),
  );
}
