import 'package:meta/meta.dart';
import 'package:mpx_core/src/asset/asset_cache_budgets.dart';

/// What one tier of an `AssetCacheScope` holds now, and what it has given
/// back and made again since the scope was made (`AssetCacheScope.usage`).
@immutable
final class AssetTierUsage {
  /// A tier's usage.
  const AssetTierUsage({
    required this.budget,
    required this.bytes,
    required this.unpinnedBytes,
    required this.entries,
    required this.evictions,
    required this.redecodes,
  });

  /// The tier's budget for entries nobody shows.
  final int budget;

  /// Bytes of every entry of the tier, shown or not.
  final int bytes;

  /// Bytes of the entries nobody shows: what the budget bounds.
  final int unpinnedBytes;

  /// Bytes of the entries a surface holds; never evicted.
  int get pinnedBytes => bytes - unpinnedBytes;

  /// Entries of the tier with a picture.
  final int entries;

  /// Entries dropped with a picture worth keeping, since the scope was made.
  final int evictions;

  /// Entries made again after they were evicted, since the scope was made.
  final int redecodes;

  @override
  bool operator ==(Object other) =>
      other is AssetTierUsage &&
      other.budget == budget &&
      other.bytes == bytes &&
      other.unpinnedBytes == unpinnedBytes &&
      other.entries == entries &&
      other.evictions == evictions &&
      other.redecodes == redecodes;

  @override
  int get hashCode =>
      Object.hash(budget, bytes, unpinnedBytes, entries, evictions, redecodes);

  @override
  String toString() =>
      'AssetTierUsage($bytes of $budget, unpinned $unpinnedBytes, '
      '$entries entries, $evictions evictions, $redecodes re-decodes)';
}

/// A snapshot of an `AssetCacheScope`'s memory per [AssetTier], for a debug
/// panel or a device run.
@immutable
final class AssetCacheUsage {
  /// The usage of [still] and [animated].
  const AssetCacheUsage({required this.still, required this.animated});

  /// The still tier.
  final AssetTierUsage still;

  /// The animated tier.
  final AssetTierUsage animated;

  /// The usage of [tier].
  AssetTierUsage of(AssetTier tier) => switch (tier) {
    AssetTier.still => still,
    AssetTier.animated => animated,
  };

  @override
  bool operator ==(Object other) =>
      other is AssetCacheUsage &&
      other.still == still &&
      other.animated == animated;

  @override
  int get hashCode => Object.hash(still, animated);

  @override
  String toString() => 'AssetCacheUsage(still: $still, animated: $animated)';
}
