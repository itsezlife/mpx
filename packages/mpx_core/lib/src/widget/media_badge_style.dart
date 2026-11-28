import 'package:flutter/painting.dart';
import 'package:meta/meta.dart';

/// The unit names and labels of a media badge. English by default; a host
/// passes its own.
@immutable
final class MediaBadgeStrings {
  /// Creates the strings.
  const MediaBadgeStrings({
    this.bytes = 'B',
    this.kilobytes = 'KB',
    this.megabytes = 'MB',
    this.gigabytes = 'GB',
    this.gif = 'GIF',
  });

  /// The unit of bytes.
  final String bytes;

  /// The unit of kilobytes (1024 bytes).
  final String kilobytes;

  /// The unit of megabytes (1024 kilobytes).
  final String megabytes;

  /// The unit of gigabytes (1024 megabytes).
  final String gigabytes;

  /// The label of an animated image, in place of a duration.
  final String gif;

  @override
  bool operator ==(Object other) =>
      other is MediaBadgeStrings &&
      other.bytes == bytes &&
      other.kilobytes == kilobytes &&
      other.megabytes == megabytes &&
      other.gigabytes == gigabytes &&
      other.gif == gif;

  @override
  int get hashCode => Object.hash(bytes, kilobytes, megabytes, gigabytes, gif);
}

/// How a pair of sizes ("received / total") is written.
enum MediaSizePairForm {
  /// Each size with its unit: "1.2 MB / 4.5 MB".
  eachUnit,

  /// One unit, the total's, after both: "1.2 / 4.5 MB".
  sharedUnit,
}

/// What a badge over a narrow cell (narrower than
/// [MediaSizeFormat.narrowBelow], a small part of an album) says in one
/// state of its content.
enum MediaNarrowBadge {
  /// The share moved, "NN%", alone.
  percent,

  /// The time (or "GIF"), as an idle badge says it.
  time,

  /// Nothing: the narrow cell has no badge.
  nothing,
}

/// What a media badge says and how it writes sizes and times, per
/// platform.
///
/// | | Android | iOS | Desktop |
/// | --- | --- | --- | --- |
/// | A pair | "1.2 MB / 4.5 MB", rounded | "1.2 MB / 4.5 MB", cut down | "1.2 / 4.5 MB", cut down; "100 / 300 KB" whole below a megabyte |
/// | Bytes moving, wide | in the time's place | upload: in the time's place; download: under it | in the time's place |
/// | Before the first byte | the time, no size | "0 B / 4.5 MB" | "0 / 4.5 MB" |
/// | Narrow, idle | nothing | the time | nothing |
/// | Narrow, upload | " 0%" (two digits) | the time | nothing |
/// | Narrow, download | " 0%" | "0%" | nothing |
@immutable
final class MediaSizeFormat {
  /// Creates a format.
  const MediaSizeFormat({
    required this.pair,
    this.narrowBelow = 0,
    this.truncates = false,
    this.pairUpToMegabytes = false,
    this.percentDigits = 0,
    this.sizeAfterFirstByte = false,
    this.timeWhileDownloading = false,
    this.narrowIdle = MediaNarrowBadge.time,
    this.narrowUpload = MediaNarrowBadge.percent,
    this.narrowDownload = MediaNarrowBadge.percent,
  });

  /// Android: each unit, rounded; the bytes replace the time once the
  /// first has moved; a narrow cell (below 120) shows " NN%" while bytes
  /// move and nothing otherwise.
  static const MediaSizeFormat $Android = MediaSizeFormat(
    pair: MediaSizePairForm.eachUnit,
    narrowBelow: 120,
    percentDigits: 2,
    sizeAfterFirstByte: true,
    narrowIdle: MediaNarrowBadge.nothing,
  );

  /// iOS: each unit, its tenths cut down; an upload's bytes replace the
  /// time, a download's go under it; a narrow cell (below 120) keeps its
  /// time while it uploads and shows "NN%" while it downloads.
  static const MediaSizeFormat $IOS = MediaSizeFormat(
    pair: MediaSizePairForm.eachUnit,
    narrowBelow: 120,
    truncates: true,
    timeWhileDownloading: true,
    narrowUpload: MediaNarrowBadge.time,
  );

  /// Desktop: one unit, the total's ("1.2 / 4.5 MB", "100 / 300 KB"), cut
  /// down; the bytes replace the time; a narrow cell (below 120) has no
  /// badge.
  static const MediaSizeFormat $Desktop = MediaSizeFormat(
    pair: MediaSizePairForm.sharedUnit,
    narrowBelow: 120,
    truncates: true,
    pairUpToMegabytes: true,
    narrowIdle: MediaNarrowBadge.nothing,
    narrowUpload: MediaNarrowBadge.nothing,
    narrowDownload: MediaNarrowBadge.nothing,
  );

  /// How a pair of sizes is written.
  final MediaSizePairForm pair;

  /// A badge over media narrower than this follows [narrowIdle],
  /// [narrowUpload] and [narrowDownload].
  final double narrowBelow;

  /// Whether tenths are cut down rather than rounded.
  final bool truncates;

  /// Whether a [MediaSizePairForm.sharedUnit] pair counts in bytes, whole
  /// kilobytes ("100 / 300 KB") or tenths of a megabyte, never gigabytes
  /// ("1.2 / 1350.0 MB").
  final bool pairUpToMegabytes;

  /// The width a percent is padded to with spaces on the left; 0 for none.
  final int percentDigits;

  /// Whether the bytes show only once the first has moved: before, the
  /// badge reads as idle.
  final bool sizeAfterFirstByte;

  /// Whether a download's bytes go under the time rather than in its place.
  final bool timeWhileDownloading;

  /// What a narrow cell's badge says while no byte moves.
  final MediaNarrowBadge narrowIdle;

  /// What a narrow cell's badge says while its content uploads.
  final MediaNarrowBadge narrowUpload;

  /// What a narrow cell's badge says while its content downloads.
  final MediaNarrowBadge narrowDownload;

  static const int _kb = 1024;
  static const int _mb = 1024 * 1024;
  static const int _gb = 1024 * 1024 * 1024;

  /// [bytes] with its unit: "830 B", "12.5 KB", "4.5 MB", "1.2 GB".
  String size(
    int bytes, [
    MediaBadgeStrings strings = const MediaBadgeStrings(),
  ]) {
    final (value, unit) = _scaled(bytes, _unitOf(bytes), strings);
    return '$value $unit';
  }

  /// [received] of [total] as [pair] writes it; [received] alone with its
  /// unit when [total] is unknown.
  String progress(
    int received,
    int? total, [
    MediaBadgeStrings strings = const MediaBadgeStrings(),
  ]) {
    if (total == null || total <= 0) return size(received, strings);
    switch (pair) {
      case MediaSizePairForm.eachUnit:
        return '${size(received, strings)} / ${size(total, strings)}';
      case MediaSizePairForm.sharedUnit:
        final unit = switch (_unitOf(total)) {
          _gb when pairUpToMegabytes => _mb,
          final unit => unit,
        };
        final whole = pairUpToMegabytes && unit == _kb;
        final (done, _) = _scaled(received, unit, strings, whole: whole);
        final (all, name) = _scaled(total, unit, strings, whole: whole);
        return '$done / $all $name';
    }
  }

  /// The share of [total] received, as "NN%", padded to [percentDigits].
  String percent(int received, int total) {
    final share = total <= 0 ? 0 : (100 * received / total).floor();
    return '${'${share.clamp(0, 100)}'.padLeft(percentDigits)}%';
  }

  /// [duration] as "m:ss", or "h:mm:ss" from an hour on.
  static String duration(Duration duration) {
    final seconds = duration.isNegative ? 0 : duration.inSeconds;
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = (seconds % 60).toString().padLeft(2, '0');
    if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$s';
    return '$m:$s';
  }

  static int _unitOf(int bytes) => bytes < _kb
      ? 1
      : bytes < _mb
      ? _kb
      : bytes < _gb
      ? _mb
      : _gb;

  (String, String) _scaled(
    int bytes,
    int unit,
    MediaBadgeStrings strings, {
    bool whole = false,
  }) {
    String tenths(int per) {
      if (whole) return '${bytes ~/ per}';
      final value = bytes / per;
      return truncates
          ? ((value * 10).floor() / 10).toStringAsFixed(1)
          : value.toStringAsFixed(1);
    }

    return switch (unit) {
      1 => ('$bytes', strings.bytes),
      _kb => (tenths(_kb), strings.kilobytes),
      _mb => (tenths(_mb), strings.megabytes),
      _ => (tenths(_gb), strings.gigabytes),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is MediaSizeFormat &&
      other.pair == pair &&
      other.narrowBelow == narrowBelow &&
      other.truncates == truncates &&
      other.pairUpToMegabytes == pairUpToMegabytes &&
      other.percentDigits == percentDigits &&
      other.sizeAfterFirstByte == sizeAfterFirstByte &&
      other.timeWhileDownloading == timeWhileDownloading &&
      other.narrowIdle == narrowIdle &&
      other.narrowUpload == narrowUpload &&
      other.narrowDownload == narrowDownload;

  @override
  int get hashCode => Object.hash(
    pair,
    narrowBelow,
    truncates,
    pairUpToMegabytes,
    percentDigits,
    sizeAfterFirstByte,
    timeWhileDownloading,
    narrowIdle,
    narrowUpload,
    narrowDownload,
  );
}

/// The look of a media badge (`MediaBadge`): a small label at the top-left
/// of media with its duration (or "GIF") and, while it downloads, the bytes.
///
/// [$Android], [$IOS] and [$Desktop] are each platform's look; a host
/// sets its theme's text style and colours with [copyWith] through
/// `MediaLoadingStyleScope`.
@immutable
final class MediaBadgeStyle {
  /// Creates a style.
  const MediaBadgeStyle({
    required this.offset,
    required this.background,
    required this.radius,
    required this.padding,
    required this.textStyle,
    required this.fade,
    required this.resize,
    required this.sizeFormat,
  });

  /// Where the badge sits from the top-left corner of the media.
  final Offset offset;

  /// The badge's fill.
  final Color background;

  /// The badge's corner radius.
  final double radius;

  /// Space around the text.
  final EdgeInsets padding;

  /// The text.
  final TextStyle textStyle;

  /// How long the badge takes to come and go.
  final Duration fade;

  /// How long the badge takes to grow to two rows and back.
  final Duration resize;

  /// How sizes and the narrow form are written.
  final MediaSizeFormat sizeFormat;

  /// Android: white 12 on `0x66000000`, 16.5 high with 6 aside, radius 8,
  /// at (4, 4); it comes and goes over 160 ms, the second row grows in over
  /// 200 ms.
  static const MediaBadgeStyle $Android = MediaBadgeStyle(
    offset: Offset(4, 4),
    background: Color(0x66000000),
    radius: 8,
    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 0.75),
    textStyle: TextStyle(color: Color(0xFFFFFFFF), fontSize: 12, height: 1.25),
    fade: Duration(milliseconds: 160),
    resize: Duration(milliseconds: 200),
    sizeFormat: MediaSizeFormat.$Android,
  );

  /// iOS: white 11 with monospaced digits on black at 0.3, an 18 pt
  /// capsule of radius 9 with 7 aside, at (6, 6); 0.2 s fades.
  static const MediaBadgeStyle $IOS = MediaBadgeStyle(
    offset: Offset(6, 6),
    background: Color.from(alpha: 0.3, red: 0, green: 0, blue: 0),
    radius: 9,
    padding: EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    textStyle: TextStyle(
      color: Color(0xFFFFFFFF),
      fontSize: 11,
      height: 1.27,
      fontFeatures: [FontFeature.tabularFigures()],
    ),
    fade: Duration(milliseconds: 200),
    resize: Duration(milliseconds: 200),
    sizeFormat: MediaSizeFormat.$IOS,
  );

  /// Desktop: white 13 on `#00000054`, a pill (radius half its height)
  /// at (4, 4), padded (8, 2).
  static const MediaBadgeStyle $Desktop = MediaBadgeStyle(
    offset: Offset(4, 4),
    background: Color(0x54000000),
    radius: 100,
    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    textStyle: TextStyle(color: Color(0xFFFFFFFF), fontSize: 13, height: 1.2),
    fade: Duration(milliseconds: 200),
    resize: Duration(milliseconds: 200),
    sizeFormat: MediaSizeFormat.$Desktop,
  );

  /// This style with the given fields replaced.
  MediaBadgeStyle copyWith({
    Offset? offset,
    Color? background,
    double? radius,
    EdgeInsets? padding,
    TextStyle? textStyle,
    Duration? fade,
    Duration? resize,
    MediaSizeFormat? sizeFormat,
  }) => MediaBadgeStyle(
    offset: offset ?? this.offset,
    background: background ?? this.background,
    radius: radius ?? this.radius,
    padding: padding ?? this.padding,
    textStyle: textStyle ?? this.textStyle,
    fade: fade ?? this.fade,
    resize: resize ?? this.resize,
    sizeFormat: sizeFormat ?? this.sizeFormat,
  );

  @override
  bool operator ==(Object other) =>
      other is MediaBadgeStyle &&
      other.offset == offset &&
      other.background == background &&
      other.radius == radius &&
      other.padding == padding &&
      other.textStyle == textStyle &&
      other.fade == fade &&
      other.resize == resize &&
      other.sizeFormat == sizeFormat;

  @override
  int get hashCode => Object.hash(
    offset,
    background,
    radius,
    padding,
    textStyle,
    fade,
    resize,
    sizeFormat,
  );
}
