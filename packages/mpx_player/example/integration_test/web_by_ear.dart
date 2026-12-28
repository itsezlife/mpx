import 'package:flutter/material.dart';
import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/mpx_opus.dart';
import 'package:mpx_player/mpx_player.dart';

/// The page's players, to be heard in a browser: a button for each file.
void main() => runApp(const MaterialApp(home: _ByEar()));

class _ByEar extends StatefulWidget {
  const _ByEar();

  @override
  State<_ByEar> createState() => _ByEarState();
}

class _ByEarState extends State<_ByEar> {
  static const _use = PlayerEngineUse(hasPicture: false, loudest: 2);

  static const _types = [
    ('voice.ogg', 'audio/ogg'),
    ('chord.mp3', 'audio/mpeg'),
    ('chord.m4a', 'audio/mp4'),
  ];

  late final WebPlayerBackend _page = WebPlayerBackend.inBrowser(
    sourcesOf: (key) => [
      for (final (name, mimeType) in _types)
        if (key == MediaKey.remote(name))
          PlayerSource(
            RangedRequest(
              url: Uri.base.resolve('assets/assets/$name'),
              cacheKey: BytesCacheKey(name),
            ),
            mimeType: mimeType,
          ),
    ],
    codec: LibopusCodec(
      web: LibopusWebFiles(
        worker: Uri(path: '/packages/mpx_opus/assets/mpx_opus_worker.js'),
        module: Uri(path: '/packages/mpx_opus/assets/mpx_opus.wasm'),
      ),
    ),
  )!;

  late final List<(String, PlayerEngine)> _files = [
    ('voice.ogg, the browser', _engine(_page, 'voice.ogg')),
    ('voice.ogg, the codec', _engine(_page.decoded, 'voice.ogg')),
    ('chord.mp3', _engine(_page, 'chord.mp3')),
    ('chord.m4a', _engine(_page, 'chord.m4a')),
  ];

  static PlayerEngine _engine(PlayerBackend backend, String name) =>
      backend.create(MediaKey.remote(name), use: _use);

  double _speed = 1;
  double _volume = 0.5;

  void _each(void Function(PlayerEngine engine) change) => setState(() {
    for (final (_, engine) in _files) {
      change(engine);
    }
  });

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListView(
      children: [
        Text('The browser plays Ogg/Opus: ${WebPlayerBackend.hasOpus}'),
        for (final (name, engine) in _files)
          ValueListenableBuilder(
            valueListenable: engine.state,
            builder: (context, state, _) => ListTile(
              title: Text(name),
              subtitle: Text(
                '${state.phase.name}, refused: ${state.isRefused}, '
                '${state.error ?? ''}',
              ),
              trailing: Icon(state.playing ? Icons.pause : Icons.play_arrow),
              onTap: () => state.playing
                  ? engine.pause()
                  : (engine
                      ..prepare()
                      ..setVolume(_volume)
                      ..setSpeed(_speed)
                      ..play()),
            ),
          ),
        Text('Speed $_speed'),
        Slider(
          value: _speed,
          min: .5,
          max: 2.5,
          divisions: 20,
          onChanged: (speed) =>
              _each((engine) => engine.setSpeed(_speed = speed)),
        ),
        Text('Volume $_volume'),
        Slider(
          value: _volume,
          max: 2,
          divisions: 20,
          onChanged: (volume) =>
              _each((engine) => engine.setVolume(_volume = volume)),
        ),
      ],
    ),
  );
}
