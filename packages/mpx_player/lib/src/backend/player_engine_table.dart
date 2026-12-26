import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_player/src/backend/player_backend.dart';

/// Which engine plays an item.
enum PlayerEngineKind {
  /// The platform's own player: Media3 on Android, AVPlayer on Apple.
  system,

  /// The native path that decodes a file into samples itself.
  pcm,

  /// The browser's media element.
  element,

  /// The browser's audio element, fed by a decoder the app brings.
  decodedElement,
}

/// One rule of a [PlayerEngineTable]: the items it is about and what plays
/// them.
@immutable
final class PlayerEngineRule {
  /// Creates a rule for the items of [kinds] whose bytes are one of
  /// [mimeTypes], each null for any.
  const PlayerEngineRule(this.engine, {this.kinds, this.mimeTypes});

  /// What plays them; null for nothing.
  final PlayerEngineKind? engine;

  /// The kinds it is about; null for all.
  final Set<SoundKind>? kinds;

  /// The MIME types it is about, in lower case and without parameters; null for
  /// all.
  final Set<String>? mimeTypes;

  bool _covers(SoundKind kind, String mimeType) =>
      (kinds?.contains(kind) ?? true) &&
      (mimeTypes?.contains(mimeType) ?? true);

  @override
  bool operator ==(Object other) =>
      other is PlayerEngineRule &&
      other.engine == engine &&
      setEquals(other.kinds, kinds) &&
      setEquals(other.mimeTypes, mimeTypes);

  @override
  int get hashCode => Object.hash(
    engine,
    Object.hashAllUnordered(kinds ?? const {}),
    Object.hashAllUnordered(mimeTypes ?? const {}),
  );

  @override
  String toString() => 'PlayerEngineRule($engine, $kinds, $mimeTypes)';
}

/// Picks the engine that plays an item, by its kind and the MIME type of its
/// bytes. The first of the [rules] that is about the item counts; one no rule
/// is about cannot be played here.
///
/// The presets are one per platform; a host puts rules of its own before
/// theirs.
@immutable
final class PlayerEngineTable {
  /// Creates a table of [rules].
  const PlayerEngineTable(this.rules);

  /// The preset of [platform], or of a browser when [isWeb]. [hasOpus] is
  /// whether that browser plays Ogg/Opus by itself.
  factory PlayerEngineTable.of(
    TargetPlatform platform, {
    bool isWeb = kIsWeb,
    bool hasOpus = true,
  }) => switch (platform) {
    _ when isWeb => hasOpus ? $Web : $WebWithoutOpus,
    TargetPlatform.android => $Android,
    TargetPlatform.iOS || TargetPlatform.macOS => $Apple,
    _ => $Desktop,
  };

  static const Set<String> _ogg = {
    'audio/ogg',
    'audio/opus',
    'application/ogg',
  };

  // What the reader of the plain formats reads.
  static const Set<String> _plain = {
    'audio/mpeg',
    'audio/mp3',
    'audio/flac',
    'audio/x-flac',
    'audio/wav',
    'audio/x-wav',
  };

  static const Set<SoundKind> _pictures = {
    SoundKind.roundMessage,
    SoundKind.videoSound,
  };

  /// Android: the platform's player opens everything.
  static const PlayerEngineTable $Android = PlayerEngineTable([
    PlayerEngineRule(PlayerEngineKind.system),
  ]);

  /// iOS and macOS: the platform's player for what it opens, Ogg/Opus on the
  /// native path.
  static const PlayerEngineTable $Apple = PlayerEngineTable([
    PlayerEngineRule(PlayerEngineKind.system, kinds: _pictures),
    PlayerEngineRule(PlayerEngineKind.pcm, mimeTypes: _ogg),
    PlayerEngineRule(
      PlayerEngineKind.system,
      mimeTypes: {
        'audio/mpeg',
        'audio/mp3',
        'audio/mp4',
        'audio/m4a',
        'audio/x-m4a',
        'audio/aac',
        'audio/flac',
        'audio/x-flac',
        'audio/wav',
        'audio/x-wav',
        'audio/aiff',
        'audio/x-aiff',
      },
    ),
  ]);

  /// Windows and Linux: the native path for what it decodes. No picture, and
  /// no AAC, until there is a decoder.
  static const PlayerEngineTable $Desktop = PlayerEngineTable([
    PlayerEngineRule(null, kinds: _pictures),
    PlayerEngineRule(PlayerEngineKind.pcm, mimeTypes: _ogg),
    PlayerEngineRule(PlayerEngineKind.pcm, mimeTypes: _plain),
  ]);

  /// A browser: its own element plays everything.
  static const PlayerEngineTable $Web = PlayerEngineTable([
    PlayerEngineRule(PlayerEngineKind.element),
  ]);

  /// A browser that cannot play Ogg/Opus: a decoder of the app's before its
  /// element for that.
  static const PlayerEngineTable $WebWithoutOpus = PlayerEngineTable([
    PlayerEngineRule(PlayerEngineKind.decodedElement, mimeTypes: _ogg),
    PlayerEngineRule(PlayerEngineKind.element),
  ]);

  /// The rules, the first that is about an item counting.
  final List<PlayerEngineRule> rules;

  /// What plays an item of [kind] in a [mimeType] file, or null when nothing
  /// does.
  PlayerEngineKind? engineFor(SoundKind kind, String mimeType) {
    final type = _bare(mimeType);
    for (final rule in rules) {
      if (rule._covers(kind, type)) return rule.engine;
    }
    return null;
  }

  static String _bare(String mimeType) =>
      mimeType.split(';').first.trim().toLowerCase();

  /// Whether a [mimeType] file is one the reader of the plain formats reads,
  /// for the native path.
  @internal
  static bool $isPlain(String mimeType) => _plain.contains(_bare(mimeType));

  @override
  bool operator ==(Object other) =>
      other is PlayerEngineTable && listEquals(other.rules, rules);

  @override
  int get hashCode => Object.hashAll(rules);

  @override
  String toString() => 'PlayerEngineTable($rules)';
}

/// The backends an app has, found by its [table].
@immutable
final class PlayerBackends {
  /// Creates the backends of an app; a kind of engine left out of [backends]
  /// plays nothing.
  const PlayerBackends({required this.table, required this.backends});

  /// Which engine plays an item.
  final PlayerEngineTable table;

  /// The backend of each kind of engine.
  final Map<PlayerEngineKind, PlayerBackend> backends;

  /// The backend that plays an item of [kind] in a [mimeType] file, or null
  /// when none here does.
  PlayerBackend? backendFor(SoundKind kind, String mimeType) =>
      switch (table.engineFor(kind, mimeType)) {
        final engine? => backends[engine],
        null => null,
      };
}
