import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';

/// Asks the host for something to lay over the picture; null when the user
/// chose nothing.
typedef EntityPicker = Future<EntityPick?> Function();

/// What a host gives to be laid over the picture.
@immutable
sealed class EntityPick {
  const EntityPick();

  /// Content the host names by [content] and draws itself; [size] is its
  /// shape, in any unit.
  const factory EntityPick.host({
    required HostContentKey content,
    required SourceSize size,
    HostContentHint hint,
    bool animated,
  }) = EntityPick$Host;

  /// A photo in the file [asset], [size] pixels large, upright.
  const factory EntityPick.photo({
    required RecipeAssetId asset,
    required SourceSize size,
  }) = EntityPick$Photo;

  /// Its shape.
  SourceSize get size;
}

/// See [EntityPick.host].
final class EntityPick$Host extends EntityPick {
  /// Creates the pick.
  const EntityPick$Host({
    required this.content,
    required this.size,
    this.hint = HostContentHint.sticker,
    this.animated = false,
  });

  /// The host's name for it.
  final HostContentKey content;

  /// What it is.
  final HostContentHint hint;

  /// Whether the host can play it.
  final bool animated;

  @override
  final SourceSize size;
}

/// See [EntityPick.photo].
final class EntityPick$Photo extends EntityPick {
  /// Creates the pick.
  const EntityPick$Photo({required this.asset, required this.size});

  /// Its file.
  final RecipeAssetId asset;

  @override
  final SourceSize size;
}
