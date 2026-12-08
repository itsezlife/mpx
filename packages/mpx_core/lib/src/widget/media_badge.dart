import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mpx_core/src/asset/asset_binding.dart';
import 'package:mpx_core/src/asset/asset_transfer.dart';
import 'package:mpx_core/src/identity/media_descriptor.dart';
import 'package:mpx_core/src/widget/media_badge_style.dart';
import 'package:mpx_core/src/widget/media_loading_style.dart';

/// The small label over media: its [duration] (or "GIF" when [gif]), or,
/// while bytes move ([transfer]), "received / total" or "sent / total" in
/// its place (under it for a download where the format keeps the time);
/// the total under the time while it waits for the user. Nothing when
/// neither shows. A narrow cell says what the format's narrow rules say.
///
/// [MediaBadge.binding] reads all of it from a binding: the descriptor's
/// duration and kind, the transfer, and the playback position, so a clip
/// that plays counts down. Only a video is timed: a GIF
/// (`MediaDescriptor.isGif`) reads "GIF" and any other content has no
/// first row. The style is the platform's
/// (`MediaLoadingStyleScope`) unless [style] is given; [width] is the
/// media's: below `MediaSizeFormat.narrowBelow` the badge follows the
/// format's narrow rules (a percent, the time, or nothing).
class MediaBadge extends StatefulWidget {
  /// A badge of the given facts.
  const MediaBadge({
    this.duration,
    this.gif = false,
    this.transfer = AssetTransfer.none,
    this.width = double.infinity,
    this.style,
    this.strings = const MediaBadgeStrings(),
    super.key,
  }) : binding = null;

  /// The badge of [binding]'s content.
  const MediaBadge.binding(
    AssetBinding this.binding, {
    this.width = double.infinity,
    this.style,
    this.strings = const MediaBadgeStrings(),
    super.key,
  }) : duration = null,
       gif = false,
       transfer = AssetTransfer.none;

  /// The binding whose content the badge describes, or null.
  final AssetBinding? binding;

  /// The content's duration, or null for none.
  final Duration? duration;

  /// The shortest video whose binding badge shows its time: a shorter one
  /// would read "0:00".
  static const Duration shortestTimed = Duration(seconds: 1);

  /// Whether the content is an animated image, labelled instead of timed.
  final bool gif;

  /// The content's download.
  final AssetTransfer transfer;

  /// The width of the media under the badge.
  final double width;

  /// The style, or null for the platform's.
  final MediaBadgeStyle? style;

  /// Unit names and labels.
  final MediaBadgeStrings strings;

  /// The rows of a badge of the given facts: the time (or GIF) first, then
  /// the size; empty when nothing shows.
  static List<String> rowsOf({
    required MediaBadgeStyle style,
    required MediaBadgeStrings strings,
    Duration? duration,
    bool gif = false,
    AssetTransfer transfer = AssetTransfer.none,
    double width = double.infinity,
  }) {
    final format = style.sizeFormat;
    final narrow = width < format.narrowBelow;
    final time = gif
        ? strings.gif
        : switch (duration) {
            final duration? => MediaSizeFormat.duration(duration),
            null => null,
          };
    // The bytes moving, and whether they are an upload's.
    final (moved, total, upload) = switch (transfer) {
      AssetTransfer$Sending(:final sent, :final total) => (sent, total, true),
      AssetTransfer$Receiving(:final received, :final total) => (
        received,
        total,
        false,
      ),
      AssetTransfer$Waiting(:final total, :final upload) => (0, total, upload),
      _ => (null, null, false),
    };
    final shownMoved = switch (moved) {
      0 when format.sizeAfterFirstByte => null,
      _ => moved,
    };
    if (narrow) {
      final says = shownMoved == null
          ? format.narrowIdle
          : upload
          ? format.narrowUpload
          : format.narrowDownload;
      return switch ((says, shownMoved, total)) {
        (MediaNarrowBadge.nothing, _, _) => const [],
        (MediaNarrowBadge.percent, final moved?, final total?) => [
          format.percent(moved, total),
        ],
        (MediaNarrowBadge.percent || MediaNarrowBadge.time, _, _) => [?time],
      };
    }
    if (shownMoved case final moved?) {
      return [
        if (!upload && format.timeWhileDownloading) ?time,
        format.progress(moved, total, strings),
      ];
    }
    final size = switch (transfer) {
      // A download that stopped short shows the bytes it left.
      AssetTransfer$AwaitingUser(:final received, :final total?)
          when received > 0 =>
        format.progress(received, total, strings),
      AssetTransfer$AwaitingUser(:final total?) ||
      AssetTransfer$Failed(:final total?) => format.size(total, strings),
      _ => null,
    };
    return [?time, ?size];
  }

  @override
  State<MediaBadge> createState() => _MediaBadgeState();
}

class _MediaBadgeState extends State<MediaBadge>
    with SingleTickerProviderStateMixin {
  // Made when a clip first plays under the badge.
  Ticker? _ticker;
  AssetBinding? _listened;
  List<String> _rows = const [];
  // The last rows shown, kept while the badge fades out.
  List<String> _shownRows = const [];
  MediaBadgeStyle? _style;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _style = widget.style ?? MediaLoadingStyleScope.resolve(context).badge;
    _rows = _read();
    if (_rows.isNotEmpty) _shownRows = _rows;
  }

  @override
  void didUpdateWidget(MediaBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.binding, widget.binding)) _listen();
    _style = widget.style ?? MediaLoadingStyleScope.resolve(context).badge;
    _rows = _read();
    if (_rows.isNotEmpty) _shownRows = _rows;
  }

  void _listen() {
    _listened?.removeListener(_bindingChanged);
    _listened = widget.binding?..addListener(_bindingChanged);
  }

  List<String> _read() {
    final style = _style;
    if (style == null) return const [];
    final binding = widget.binding;
    if (binding == null) {
      return MediaBadge.rowsOf(
        style: style,
        strings: widget.strings,
        duration: widget.duration,
        gif: widget.gif,
        transfer: widget.transfer,
        width: widget.width,
      );
    }
    final descriptor = binding.descriptor;
    final gif = descriptor?.isGif ?? false;
    // Only a video with a timeline is timed: a GIF reads "GIF", and an
    // animation (a sticker, an emoji) has no label. A clip shorter than
    // [shortestTimed] would read "0:00", so it has no time either.
    var duration = switch (descriptor?.duration) {
      final whole?
          when descriptor?.kind == MediaKind.video &&
              !gif &&
              whole >= MediaBadge.shortestTimed =>
        whole,
      _ => null,
    };
    final playing = binding.isPlaying && duration != null;
    // The time left at the clip's position, held, paused or playing: a clip
    // that stops (a viewer holds it, it scrolls away) keeps the time of its
    // frame rather than going back to its whole length. Only a clip that
    // never played reads its length.
    final position = binding.paintable.playbackPosition;
    if (duration != null && position != null) {
      final left = duration - position;
      duration = left.isNegative ? Duration.zero : left;
    }
    // The clip may play on another surface of its entry (this badge's view
    // only shows the controls), and nothing tells the badge when it moves:
    // its position is read every frame while it moves, and, once it stood
    // still for a while (held by a viewer, paused), a few times a second,
    // which brings the per-frame reading back as soon as it moves again (a
    // hold let go, a seek).
    final follows =
        !gif &&
        duration != null &&
        position != null &&
        binding.paintable.isAnimated;
    if (position != _lastPosition || playing) {
      _still = 0;
    } else if (_ticker?.isActive ?? false) {
      _still++;
    }
    _lastPosition = position;
    final everyFrame =
        !gif &&
        duration != null &&
        (playing || (follows && _still < _stillFrames));
    _syncTicker(playing: everyFrame);
    _syncPoll(polls: follows && !everyFrame);
    return MediaBadge.rowsOf(
      style: style,
      strings: widget.strings,
      duration: duration,
      gif: gif,
      transfer: binding.transfer,
      width: widget.width,
    );
  }

  // How many frames a position that stands still is read before the badge
  // stops reading it; a change of the binding reads it again.
  static const int _stillFrames = 60;
  Duration? _lastPosition;
  int _still = 0;

  // The slow reading of a clip that stands still.
  static const Duration _pollEvery = Duration(milliseconds: 250);
  Timer? _poll;

  void _syncPoll({required bool polls}) {
    if (polls) {
      _poll ??= Timer.periodic(_pollEvery, (_) => _refresh());
    } else {
      _poll?.cancel();
      _poll = null;
    }
  }

  // A clip that plays counts down: its position is read every frame, and
  // the badge rebuilds only when the text changes.
  void _syncTicker({required bool playing}) {
    final ticker = _ticker;
    if (playing && !(ticker?.isActive ?? false)) {
      (_ticker ??= createTicker((_) => _refresh())).start();
    } else if (!playing && (ticker?.isActive ?? false)) {
      ticker!.stop();
    }
  }

  // The binding changed (a hold ended, it came into view): its position may
  // move again.
  void _bindingChanged() {
    _still = 0;
    _refresh();
  }

  void _refresh() {
    if (!mounted) return;
    final rows = _read();
    if (_same(rows, _rows)) return;
    setState(() {
      _rows = rows;
      if (rows.isNotEmpty) _shownRows = rows;
    });
  }

  static bool _same(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _listened?.removeListener(_bindingChanged);
    _poll?.cancel();
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = _style!;
    final rows = _shownRows;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: _rows.isEmpty ? 0 : 1,
        duration: style.fade,
        child: rows.isEmpty
            ? const SizedBox.shrink()
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: style.background,
                  borderRadius: BorderRadius.circular(style.radius),
                ),
                child: Padding(
                  padding: style.padding,
                  child: AnimatedSize(
                    duration: style.resize,
                    alignment: Alignment.topLeft,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final row in rows)
                          Text(
                            row,
                            style: style.textStyle,
                            maxLines: 1,
                            softWrap: false,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
