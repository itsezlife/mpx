import 'package:meta/meta.dart';

/// Which budget an entry counts against.
enum AssetTier {
  /// Stills: one decoded frame, small and cheap to make again.
  still,

  /// Animations: frame buffers and decoder state, large and slow to make
  /// again. Budgeted apart so a screenful of animations cannot push every
  /// still out, and the reverse.
  animated,
}

/// How one tier's budget follows a device's memory: a [fraction] of it,
/// never below [floorBytes] nor above [ceilingBytes]
/// (`AssetCacheBudgets.scaled`).
///
/// The floor keeps a small device's lists usable; the ceiling keeps a large
/// one from holding more decoded pixels than any list scrolls back to.
@immutable
final class AssetBudgetScale {
  /// A scale taking [fraction] of the memory, held between [floorBytes] and
  /// [ceilingBytes].
  const AssetBudgetScale({
    required this.fraction,
    required this.floorBytes,
    required this.ceilingBytes,
  }) : assert(
         fraction >= 0 && floorBytes >= 0 && ceilingBytes >= floorBytes,
         'a scale takes a share of memory between a floor and a ceiling '
         'above it',
       );

  /// The share of the memory the tier takes.
  final double fraction;

  /// The least the tier keeps, however little memory there is.
  final int floorBytes;

  /// The most the tier keeps, however much memory there is.
  final int ceilingBytes;

  /// The budget of a device with [memoryBytes].
  int of(int memoryBytes) =>
      (memoryBytes * fraction).round().clamp(floorBytes, ceilingBytes);

  @override
  bool operator ==(Object other) =>
      other is AssetBudgetScale &&
      other.fraction == fraction &&
      other.floorBytes == floorBytes &&
      other.ceilingBytes == ceilingBytes;

  @override
  int get hashCode => Object.hash(fraction, floorBytes, ceilingBytes);

  @override
  String toString() =>
      'AssetBudgetScale($fraction, $floorBytes..$ceilingBytes)';
}

/// Byte budgets of the unattached entries' cache, one per [AssetTier].
///
/// An entry with a live binding is pinned and counts toward its tier's bytes
/// but is never evicted, so a tier can exceed its budget while surfaces hold
/// more than it. The budget bounds what is kept for later (pager keep-alive,
/// scrolling back), not what is on screen.
///
/// ## Defaults
///
/// [AssetCacheBudgets.defaults] is 24 MiB of stills and 32 MiB of animations.
/// The still figure keeps a few screens of a scrolling grid of mid-size
/// stills: scrolling down and back, 24 MiB keeps all of the last four screens
/// of 192 px cells (24 a screen, 144 KiB each) and of 102 px cells (64 a
/// screen, 40 KiB each), where 16 MiB already misses one cell in twelve and
/// 12 MiB one in three.
///
/// The animated figure covers a grid that stays mounted while hidden and
/// keeps its pinned animations, about 35 cells of 160 px Lottie (about
/// 10 MiB) and 64 playing 99 px images (about 8 MiB), and leaves about two
/// more screens of animations for scrolling back with their positions. For scale, a 10 MiB animation cache charges an
/// animation only its two frame buffers and never recycles one a cell still
/// uses. Pinned bytes come out of the budget first,
/// so a surface that shows more than a tier's budget leaves nothing for
/// keep-alive; a host with another device class or layout sets its own.
@immutable
final class AssetCacheBudgets {
  /// Creates budgets of [stillBytes] and [animatedBytes].
  const AssetCacheBudgets({
    this.stillBytes = _defaultStillBytes,
    this.animatedBytes = _defaultAnimatedBytes,
  }) : assert(
         stillBytes >= 0 && animatedBytes >= 0,
         'budgets are not negative',
       );

  /// Budgets scaled to the memory a device gives the app: [still] and
  /// [animated] each take their fraction of [memoryBytes], between their
  /// floor and ceiling.
  ///
  /// [memoryBytes] is the host's reading of what the platform grants one
  /// app (a phone's per-app memory class, say), not a measure of what is
  /// free now: free memory changes by the second and a budget that followed
  /// it would evict at random. A device that cannot tell (null) gets
  /// [fallback], the [defaults] unless the host passes its own. A device
  /// the platform calls short of memory ([lowMemory]) is held to the floors,
  /// however much it reports.
  ///
  /// A fixed budget fits one class of device: what keeps a few screens of a
  /// list on a phone with a 128 MiB memory class leaves most of a 512 MiB
  /// one unused, and the list it shows decodes again on every scroll back.
  factory AssetCacheBudgets.scaled({
    required int? memoryBytes,
    required AssetBudgetScale still,
    required AssetBudgetScale animated,
    bool lowMemory = false,
    AssetCacheBudgets fallback = defaults,
  }) {
    if (memoryBytes == null) return fallback;
    if (lowMemory) {
      return AssetCacheBudgets(
        stillBytes: still.floorBytes,
        animatedBytes: animated.floorBytes,
      );
    }
    return AssetCacheBudgets(
      stillBytes: still.of(memoryBytes),
      animatedBytes: animated.of(memoryBytes),
    );
  }

  /// The documented defaults; see the class documentation.
  static const AssetCacheBudgets defaults = AssetCacheBudgets();

  static const int _defaultStillBytes = 24 * 1024 * 1024;
  static const int _defaultAnimatedBytes = 32 * 1024 * 1024;

  /// Bytes the still tier may keep unattached.
  final int stillBytes;

  /// Bytes the animated tier may keep unattached.
  final int animatedBytes;

  /// The budget of [tier].
  int of(AssetTier tier) => switch (tier) {
    AssetTier.still => stillBytes,
    AssetTier.animated => animatedBytes,
  };

  @override
  bool operator ==(Object other) =>
      other is AssetCacheBudgets &&
      other.stillBytes == stillBytes &&
      other.animatedBytes == animatedBytes;

  @override
  int get hashCode => Object.hash(stillBytes, animatedBytes);

  @override
  String toString() =>
      'AssetCacheBudgets(still: $stillBytes, animated: $animatedBytes)';
}
