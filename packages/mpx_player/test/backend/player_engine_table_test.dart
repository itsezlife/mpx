import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/mpx_player.dart';
import 'package:mpx_player/testing.dart';

void main() {
  const voice = SoundKind.voiceMessage;
  const music = SoundKind.music;
  const round = SoundKind.roundMessage;
  const video = SoundKind.videoSound;
  const system = PlayerEngineKind.system;
  const pcm = PlayerEngineKind.pcm;
  const element = PlayerEngineKind.element;
  const none = null;

  // Platform, kind, MIME type, engine: every cell, "none" included.
  final cells = <(String, PlayerEngineTable, SoundKind, String, Object?)>[
    for (final (kind, mimeType) in [
      (voice, 'audio/ogg'),
      (music, 'audio/ogg'),
      (music, 'audio/mpeg'),
      (music, 'audio/x-anything'),
      (round, 'video/mp4'),
      (video, 'video/webm'),
    ])
      ('Android', PlayerEngineTable.$Android, kind, mimeType, system),

    ('Apple', PlayerEngineTable.$Apple, voice, 'audio/ogg', pcm),
    ('Apple', PlayerEngineTable.$Apple, voice, 'audio/opus', pcm),
    ('Apple', PlayerEngineTable.$Apple, voice, 'audio/mp4', system),
    ('Apple', PlayerEngineTable.$Apple, music, 'audio/ogg', pcm),
    ('Apple', PlayerEngineTable.$Apple, music, 'audio/mpeg', system),
    ('Apple', PlayerEngineTable.$Apple, music, 'audio/mp4', system),
    ('Apple', PlayerEngineTable.$Apple, music, 'audio/flac', system),
    ('Apple', PlayerEngineTable.$Apple, music, 'audio/x-ms-wma', none),
    ('Apple', PlayerEngineTable.$Apple, round, 'video/mp4', system),
    ('Apple', PlayerEngineTable.$Apple, video, 'video/mp4', system),

    ('desktop', PlayerEngineTable.$Desktop, voice, 'audio/ogg', pcm),
    ('desktop', PlayerEngineTable.$Desktop, music, 'audio/ogg', pcm),
    ('desktop', PlayerEngineTable.$Desktop, music, 'audio/mpeg', pcm),
    ('desktop', PlayerEngineTable.$Desktop, music, 'audio/flac', pcm),
    ('desktop', PlayerEngineTable.$Desktop, music, 'audio/wav', pcm),
    ('desktop', PlayerEngineTable.$Desktop, music, 'audio/mp4', none),
    ('desktop', PlayerEngineTable.$Desktop, music, 'audio/aac', none),
    ('desktop', PlayerEngineTable.$Desktop, round, 'video/mp4', none),
    ('desktop', PlayerEngineTable.$Desktop, video, 'video/mp4', none),

    ('web', PlayerEngineTable.$Web, voice, 'audio/ogg', element),
    ('web', PlayerEngineTable.$Web, music, 'audio/ogg', element),
    ('web', PlayerEngineTable.$Web, music, 'audio/mpeg', element),
    ('web', PlayerEngineTable.$Web, round, 'video/mp4', element),
    for (final kind in [voice, music])
      (
        'web without Opus',
        PlayerEngineTable.$WebWithoutOpus,
        kind,
        'audio/ogg',
        PlayerEngineKind.decodedElement,
      ),
    (
      'web without Opus',
      PlayerEngineTable.$WebWithoutOpus,
      music,
      'audio/mpeg',
      element,
    ),
    (
      'web without Opus',
      PlayerEngineTable.$WebWithoutOpus,
      round,
      'video/mp4',
      element,
    ),
  ];
  for (final (platform, table, kind, mimeType, engine) in cells) {
    test('$platform, ${kind.name}, $mimeType: ${engine ?? 'none'}', () {
      expect(table.engineFor(kind, mimeType), engine);
    });
  }

  test('a MIME type counts without its parameters and its case', () {
    expect(
      PlayerEngineTable.$Apple.engineFor(music, 'Audio/OGG; codecs=opus'),
      pcm,
    );
  });

  test('each platform has its table', () {
    PlayerEngineTable of(TargetPlatform platform) =>
        PlayerEngineTable.of(platform);
    expect(of(TargetPlatform.android), PlayerEngineTable.$Android);
    expect(of(TargetPlatform.iOS), PlayerEngineTable.$Apple);
    expect(of(TargetPlatform.macOS), PlayerEngineTable.$Apple);
    expect(of(TargetPlatform.windows), PlayerEngineTable.$Desktop);
    expect(of(TargetPlatform.linux), PlayerEngineTable.$Desktop);
    expect(
      PlayerEngineTable.of(TargetPlatform.iOS, isWeb: true),
      PlayerEngineTable.$Web,
    );
    expect(
      PlayerEngineTable.of(TargetPlatform.iOS, isWeb: true, hasOpus: false),
      PlayerEngineTable.$WebWithoutOpus,
    );
  });

  test('a host puts a rule of its own before the others', () {
    final table = PlayerEngineTable([
      const PlayerEngineRule(PlayerEngineKind.pcm, mimeTypes: {'audio/mp4'}),
      ...PlayerEngineTable.$Desktop.rules,
    ]);
    expect(table.engineFor(music, 'audio/mp4'), pcm);
    expect(table.engineFor(round, 'video/mp4'), none);
  });

  test('backends are found by the table, and one that is not there plays '
      'nothing', () {
    final player = FakePlayerBackend();
    final backends = PlayerBackends(
      table: PlayerEngineTable.$Apple,
      backends: {system: player},
    );
    expect(backends.backendFor(music, 'audio/mpeg'), player);
    expect(backends.backendFor(voice, 'audio/ogg'), isNull);
    expect(backends.backendFor(music, 'audio/x-ms-wma'), isNull);
  });
}
