import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/engine/speech_processor.dart';
import 'package:tinyasr/tinyasr.dart';

/// How much work recognition puts into being right.
@immutable
final class SpeechEffort {
  /// Creates an effort.
  const SpeechEffort({
    required this.liveBeam,
    required this.clipBeam,
    this.isLowCpu = false,
  });

  /// How many readings of a sentence are weighed in live speech, 1 for the
  /// fastest.
  final int liveBeam;

  /// The same for a clip.
  final int clipBeam;

  /// Whether live speech looks at an unfinished sentence less often.
  final bool isLowCpu;

  @override
  bool operator ==(Object other) =>
      other is SpeechEffort &&
      other.liveBeam == liveBeam &&
      other.clipBeam == clipBeam &&
      other.isLowCpu == isLowCpu;

  @override
  int get hashCode => Object.hash(liveBeam, clipBeam, isLowCpu);

  @override
  String toString() =>
      'SpeechEffort(live: $liveBeam, clip: $clipBeam, lowCpu: $isLowCpu)';
}

/// How an engine works on one processor: what a [SpeechEnginePolicy] makes of
/// it.
@immutable
final class SpeechEngineSetup {
  /// Creates a setup.
  const SpeechEngineSetup({
    required this.threads,
    required this.effort,
    this.cores = const {},
  });

  /// On how many threads.
  final int threads;

  /// The cores they are held to, by number; none leaves it to the system.
  final Set<int> cores;

  /// With how much effort.
  final SpeechEffort effort;

  @override
  bool operator ==(Object other) =>
      other is SpeechEngineSetup &&
      other.threads == threads &&
      setEquals(other.cores, cores) &&
      other.effort == effort;

  @override
  int get hashCode =>
      Object.hash(threads, Object.hashAllUnordered(cores), effort);

  @override
  String toString() => 'SpeechEngineSetup($threads threads on $cores, $effort)';
}

/// What recognition may take of a device. A preset for each platform; every
/// value can be replaced.
///
/// What is downloaded, and when, is `SpeechFetchPolicy`'s, the device saving
/// power among its conditions.
@immutable
final class SpeechEnginePolicy {
  /// Creates a policy. The values that are not given are those of [desktop],
  /// without its rule for few cores.
  const SpeechEnginePolicy({
    this.mostThreads = 4,
    this.fastFrom = 0.9,
    this.fastFromBesideOne = 0.6,
    this.holdsCores = false,
    this.effort = const SpeechEffort(liveBeam: 4, clipBeam: 4),
    this.smallEffort = const SpeechEffort(liveBeam: 2, clipBeam: 2),
    this.smallBelowCores = 0,
    this.smallOnOneThread = false,
    this.smallWhenSlow = true,
    this.unloadsAfter = const Duration(seconds: 60),
    this.unloadsOnMemoryWarning = true,
    this.clipsWaitForHeat = true,
    this.longestClip = const Duration(seconds: 1200),
    this.longestContext = 256,
    this.retriesAfterCrash = 1,
    this.opensAgainAfter = const Duration(seconds: 3),
  });

  /// The preset of [platform].
  factory SpeechEnginePolicy.of(SoundPlatform platform) => switch (platform) {
    SoundPlatform.android => android,
    SoundPlatform.ios => ios,
    SoundPlatform.desktop => desktop,
    SoundPlatform.web => web,
  };

  /// Android: held to the fast cores, where short bursts of work would
  /// otherwise be left on slow ones.
  static const SpeechEnginePolicy android = SpeechEnginePolicy(
    holdsCores: true,
    smallEffort: _small,
  );

  /// iPhone and iPad: as many threads as there are cores for speed.
  static const SpeechEnginePolicy ios = SpeechEnginePolicy(smallEffort: _small);

  /// macOS, Windows and Linux.
  static const SpeechEnginePolicy desktop = SpeechEnginePolicy(
    smallBelowCores: 4,
  );

  /// A browser. One thread keeps up with live speech only when it looks at an
  /// unfinished sentence less often; several are fastest with a narrow beam.
  static const SpeechEnginePolicy web = SpeechEnginePolicy(
    effort: SpeechEffort(liveBeam: 1, clipBeam: 2),
    smallEffort: SpeechEffort(liveBeam: 4, clipBeam: 1, isLowCpu: true),
    smallOnOneThread: true,
  );

  static const SpeechEffort _small = SpeechEffort(
    liveBeam: 2,
    clipBeam: 2,
    isLowCpu: true,
  );

  /// The most threads. More than four gain nothing.
  final int mostThreads;

  /// A core counts as fast from this share of the fastest one's speed.
  final double fastFrom;

  /// The same where only one core is that fast.
  final double fastFromBesideOne;

  /// Whether the work is held to the fast cores, where the system allows it.
  final bool holdsCores;

  /// The effort on an ordinary device.
  final SpeechEffort effort;

  /// The effort on one that the three rules below find small.
  final SpeechEffort smallEffort;

  /// A device with fewer cores than this is small.
  final int smallBelowCores;

  /// Whether one that gives only one thread is small.
  final bool smallOnOneThread;

  /// Whether one with a slow processor is small
  /// ([SpeechProcessor.isSlow]).
  final bool smallWhenSlow;

  /// How long the models stay in memory after the last use; null for as long
  /// as the app runs.
  final Duration? unloadsAfter;

  /// Whether a warning of the system's that memory is short clears them away at
  /// once. A clip that is being heard then ends; live speech goes on, and they
  /// go after it.
  final bool unloadsOnMemoryWarning;

  /// Whether a clip waits while the device is hot. Live speech does not.
  final bool clipsWaitForHeat;

  /// The longest clip that is heard; null for any.
  final Duration? longestClip;

  /// How many characters are taken of each text around the speech: it comes
  /// from other people, and the engine sets no limit.
  final int longestContext;

  /// How often what was heard when the engine broke down is heard again by a
  /// new one.
  final int retriesAfterCrash;

  /// How long an engine that did not open is not tried again: who asks
  /// meanwhile hears the same at once. The next use after it tries.
  final Duration opensAgainAfter;

  /// How to work on [processor]; on one thread when it gives no more
  /// ([isOneThread]), as in a page that is not isolated.
  SpeechEngineSetup setupOn(
    SpeechProcessor processor, {
    bool isOneThread = false,
  }) {
    final fast = _fastOf(processor.capacities);
    final count = fast.isNotEmpty
        ? fast.length
        : processor.performanceCores ?? processor.cores;
    final threads = isOneThread ? 1 : math.max(1, math.min(count, mostThreads));
    final isSmall =
        processor.cores < smallBelowCores ||
        smallOnOneThread && threads == 1 ||
        smallWhenSlow && processor.isSlow;
    return SpeechEngineSetup(
      threads: threads,
      cores: holdsCores ? fast : const {},
      effort: isSmall ? smallEffort : effort,
    );
  }

  Set<int> _fastOf(List<int> capacities) {
    if (capacities.isEmpty) return const {};
    final fastest = capacities.reduce(math.max);
    Set<int> from(double share) => {
      for (final (core, capacity) in capacities.indexed)
        if (capacity >= fastest * share) core,
    };
    final fast = from(fastFrom);
    return fast.length > 1 ? fast : from(fastFromBesideOne);
  }

  /// [context] as the engine takes it, each text cut to [longestContext] at a
  /// word; null when nothing is left.
  TinyasrContext? contextOf(SpeechContext context) {
    String? cut(String text) {
      final trimmed = text.trim();
      if (trimmed.length <= longestContext) {
        return trimmed.isEmpty ? null : trimmed;
      }
      final start = trimmed.substring(0, longestContext);
      // The next character tells whether the last word is whole.
      final end = trimmed.startsWith(_space, longestContext)
          ? longestContext
          : start.lastIndexOf(_space);
      return end <= 0 ? null : start.substring(0, end).trimRight();
    }

    final title = cut(context.title);
    final caption = cut(context.caption);
    final description = cut(context.description);
    return title == null && caption == null && description == null
        ? null
        : TinyasrContext(
            title: title,
            caption: caption,
            description: description,
          );
  }

  static final RegExp _space = RegExp(r'\s');

  /// A copy with the given values replaced. Those that may be null are
  /// functions.
  SpeechEnginePolicy copyWith({
    int? mostThreads,
    double? fastFrom,
    double? fastFromBesideOne,
    bool? holdsCores,
    SpeechEffort? effort,
    SpeechEffort? smallEffort,
    int? smallBelowCores,
    bool? smallOnOneThread,
    bool? smallWhenSlow,
    ValueGetter<Duration?>? unloadsAfter,
    bool? unloadsOnMemoryWarning,
    bool? clipsWaitForHeat,
    ValueGetter<Duration?>? longestClip,
    int? longestContext,
    int? retriesAfterCrash,
    Duration? opensAgainAfter,
  }) => SpeechEnginePolicy(
    mostThreads: mostThreads ?? this.mostThreads,
    fastFrom: fastFrom ?? this.fastFrom,
    fastFromBesideOne: fastFromBesideOne ?? this.fastFromBesideOne,
    holdsCores: holdsCores ?? this.holdsCores,
    effort: effort ?? this.effort,
    smallEffort: smallEffort ?? this.smallEffort,
    smallBelowCores: smallBelowCores ?? this.smallBelowCores,
    smallOnOneThread: smallOnOneThread ?? this.smallOnOneThread,
    smallWhenSlow: smallWhenSlow ?? this.smallWhenSlow,
    unloadsAfter: unloadsAfter == null ? this.unloadsAfter : unloadsAfter(),
    unloadsOnMemoryWarning:
        unloadsOnMemoryWarning ?? this.unloadsOnMemoryWarning,
    clipsWaitForHeat: clipsWaitForHeat ?? this.clipsWaitForHeat,
    longestClip: longestClip == null ? this.longestClip : longestClip(),
    longestContext: longestContext ?? this.longestContext,
    retriesAfterCrash: retriesAfterCrash ?? this.retriesAfterCrash,
    opensAgainAfter: opensAgainAfter ?? this.opensAgainAfter,
  );
}
