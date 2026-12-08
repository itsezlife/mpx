import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

// 1.24 MB: 1.2 rounded or cut down.
const _received = 1300234;
const _total = 4718592;

void main() {
  group('MediaSizeFormat', () {
    test(r'$Android writes each unit, rounded', () {
      expect(
        MediaSizeFormat.$Android.progress(_received, _total),
        '1.2 MB / 4.5 MB',
      );
      expect(
        MediaSizeFormat.$Android.progress(300 * 1024, _total),
        '300.0 KB / 4.5 MB',
      );
      // 1.25 MB rounds up.
      expect(MediaSizeFormat.$Android.size(1310720 + 1), '1.3 MB');
    });

    test(r'$IOS writes each unit, its tenths cut down', () {
      expect(
        MediaSizeFormat.$IOS.progress(_received, _total),
        '1.2 MB / 4.5 MB',
      );
      expect(MediaSizeFormat.$IOS.size(1310720 + 1), '1.2 MB');
    });

    test(r"$Desktop writes one unit, the total's: tenths of a megabyte cut "
        'down, whole kilobytes, bytes', () {
      expect(
        MediaSizeFormat.$Desktop.progress(_received, _total),
        '1.2 / 4.5 MB',
      );
      expect(
        MediaSizeFormat.$Desktop.progress(100 * 1024, 300 * 1024 + 900),
        '100 / 300 KB',
      );
      expect(MediaSizeFormat.$Desktop.progress(10, 900), '10 / 900 B');
      expect(
        MediaSizeFormat.$Desktop.progress(1310720 + 1, _total * 300),
        '1.2 / 1350.0 MB',
      );
    });

    test('sizes pick their unit', () {
      const format = MediaSizeFormat.$Android;
      expect(format.size(830), '830 B');
      expect(format.size(12800), '12.5 KB');
      expect(format.size(_total), '4.5 MB');
      expect(format.size(1288490189), '1.2 GB');
      expect(format.size(1101005), '1.1 MB');
    });

    test(r'the narrow form is a floored percent, $Android pads it to two '
        'digits', () {
      expect(MediaSizeFormat.$Android.percent(_received, _total), '27%');
      expect(MediaSizeFormat.$Android.percent(0, _total), ' 0%');
      expect(MediaSizeFormat.$IOS.percent(0, _total), '0%');
      expect(MediaSizeFormat.$Android.narrowBelow, 120);
    });

    test('durations are m:ss and h:mm:ss', () {
      expect(MediaSizeFormat.duration(const Duration(seconds: 13)), '0:13');
      expect(MediaSizeFormat.duration(const Duration(seconds: 75)), '1:15');
      expect(
        MediaSizeFormat.duration(const Duration(hours: 1, seconds: 5)),
        '1:00:05',
      );
      expect(MediaSizeFormat.duration(const Duration(seconds: -2)), '0:00');
    });
  });

  group('MediaBadge rows', () {
    const strings = MediaBadgeStrings();
    const time = Duration(seconds: 13);

    List<String> rows(
      MediaBadgeStyle style, {
      Duration? duration,
      bool gif = false,
      AssetTransfer transfer = AssetTransfer.none,
      double width = 300,
    }) => MediaBadge.rowsOf(
      style: style,
      strings: strings,
      duration: duration,
      gif: gif,
      transfer: transfer,
      width: width,
    );

    const android = MediaBadgeStyle.$Android;
    const ios = MediaBadgeStyle.$IOS;
    const desktop = MediaBadgeStyle.$Desktop;
    const sending = AssetTransfer.sending(_received, _total);
    const receiving = AssetTransfer.receiving(_received, _total);

    test('a duration alone; GIF for an animated image', () {
      for (final style in [android, ios, desktop]) {
        expect(rows(style, duration: time), ['0:13']);
        expect(rows(style, gif: true), ['GIF']);
        expect(rows(style), isEmpty);
      }
    });

    test('an upload: its bytes in the time\'s place, one row', () {
      expect(rows(android, duration: time, transfer: sending), [
        '1.2 MB / 4.5 MB',
      ]);
      expect(rows(ios, duration: time, transfer: sending), ['1.2 MB / 4.5 MB']);
      expect(rows(desktop, duration: time, transfer: sending), [
        '1.2 / 4.5 MB',
      ]);
      for (final style in [android, ios, desktop]) {
        expect(rows(style, transfer: AssetTransfer.sent), isEmpty);
        expect(rows(style, duration: time, transfer: AssetTransfer.sent), [
          '0:13',
        ]);
      }
    });

    test(r'$Android shows no bytes before the first one moved: no "0%", no '
        '"0 B / ..."', () {
      const unstarted = AssetTransfer.sending(0, _total);
      expect(rows(android, duration: time, transfer: unstarted), ['0:13']);
      expect(rows(android, transfer: unstarted, width: 80), isEmpty);
      expect(
        rows(android, transfer: const AssetTransfer.waiting(_total), width: 80),
        isEmpty,
      );
      expect(rows(ios, transfer: unstarted), ['0 B / 4.5 MB']);
    });

    test('a download: Android and desktop write its bytes in the time\'s '
        'place, iOS under it', () {
      expect(rows(android, duration: time, transfer: receiving), [
        '1.2 MB / 4.5 MB',
      ]);
      expect(rows(desktop, duration: time, transfer: receiving), [
        '1.2 / 4.5 MB',
      ]);
      expect(rows(ios, duration: time, transfer: receiving), [
        '0:13',
        '1.2 MB / 4.5 MB',
      ]);
    });

    test('a narrow cell: Android a percent and never the time; iOS the '
        'time while it uploads and a percent while it downloads; desktop '
        'nothing', () {
      expect(rows(android, duration: time, transfer: sending, width: 80), [
        '27%',
      ]);
      expect(rows(android, duration: time, transfer: receiving, width: 80), [
        '27%',
      ]);
      expect(rows(android, duration: time, width: 80), isEmpty);
      expect(rows(ios, duration: time, transfer: sending, width: 80), ['0:13']);
      expect(rows(ios, duration: time, transfer: receiving, width: 80), [
        '27%',
      ]);
      expect(rows(ios, duration: time, width: 80), ['0:13']);
      for (final transfer in [AssetTransfer.none, sending, receiving]) {
        expect(
          rows(desktop, duration: time, transfer: transfer, width: 80),
          isEmpty,
        );
      }
    });

    test('the total while it waits for the user or failed', () {
      expect(rows(ios, transfer: const AssetTransfer.awaitingUser(_total)), [
        '4.5 MB',
      ]);
      expect(
        rows(
          ios,
          transfer: const AssetTransfer.failed(
            AssetFailureKind.transient,
            10,
            _total,
          ),
        ),
        ['4.5 MB'],
      );
    });

    test('a download that stopped short shows the bytes it left', () {
      expect(
        rows(
          ios,
          transfer: const AssetTransfer.awaitingUser(_total, _received),
        ),
        ['1.2 MB / 4.5 MB'],
      );
    });

    test('a host string replaces the label', () {
      expect(
        MediaBadge.rowsOf(
          style: ios,
          strings: const MediaBadgeStrings(gif: 'Gif', megabytes: 'Mo'),
          gif: true,
          transfer: const AssetTransfer.awaitingUser(_total),
        ),
        ['Gif', '4.5 Mo'],
      );
    });
  });

  group('MediaBadge widget', () {
    late FakeAssetProducer producer;
    late ManualPlaybackTickSource ticks;
    late AssetCacheScope scope;
    const key = MediaKey.remote('clip');

    setUp(() {
      producer = FakeAssetProducer();
      ticks = ManualPlaybackTickSource();
      scope = AssetCacheScope(
        producer: producer,
        clock: PlaybackClock(ticks: ticks),
      );
      addTearDown(scope.dispose);
    });

    Widget host(Widget child) => MaterialApp(
      theme: ThemeData(platform: TargetPlatform.iOS),
      home: Align(alignment: Alignment.topLeft, child: child),
    );

    testWidgets('reads the binding: descriptor, transfer, then nothing', (
      tester,
    ) async {
      final binding = scope.attach(
        key,
        const AssetSpec(pixelWidth: 8, pixelHeight: 8),
        const AssetProfile(),
      );
      addTearDown(binding.detach);
      await tester.pumpWidget(host(MediaBadge.binding(binding)));
      expect(find.byType(Text), findsNothing);

      producer.last
        ..describe(
          const MediaDescriptor(
            key: key,
            kind: MediaKind.video,
            duration: Duration(seconds: 13),
            byteSize: _total,
          ),
        )
        ..transfer(_received, null);
      await tester.pump();

      expect(find.text('0:13'), findsOneWidget);
      expect(find.text('1.2 MB / 4.5 MB'), findsOneWidget);
    });

    // What the first row says per kind of content: a video its duration, a
    // GIF (an animated image or a silent loop coded as video) "GIF" and
    // never a duration, anything else nothing; a video under a second has
    // no time to read.
    for (final (name, descriptor, label) in [
      (
        'a video: its duration',
        const MediaDescriptor(
          key: key,
          kind: MediaKind.video,
          animated: true,
          duration: Duration(seconds: 13),
        ),
        '0:13',
      ),
      (
        'a video of a second: its duration',
        const MediaDescriptor(
          key: key,
          kind: MediaKind.video,
          animated: true,
          duration: Duration(seconds: 1),
        ),
        '0:01',
      ),
      (
        'a video shorter than a second: nothing',
        const MediaDescriptor(
          key: key,
          kind: MediaKind.video,
          animated: true,
          duration: Duration(milliseconds: 900),
        ),
        null,
      ),
      (
        'a silent loop coded as video: GIF',
        const MediaDescriptor(
          key: key,
          kind: MediaKind.video,
          animated: true,
          silentLoop: true,
          duration: Duration(seconds: 13),
        ),
        'GIF',
      ),
      (
        'an animated image with a duration: GIF',
        const MediaDescriptor(
          key: key,
          kind: MediaKind.animatedImage,
          animated: true,
          duration: Duration(seconds: 3),
        ),
        'GIF',
      ),
      (
        'a vector animation with a duration: nothing',
        const MediaDescriptor(
          key: key,
          kind: MediaKind.vectorAnimation,
          animated: true,
          duration: Duration(seconds: 3),
        ),
        null,
      ),
    ]) {
      testWidgets('labels by kind, $name', (tester) async {
        final binding = scope.attach(
          key,
          const AssetSpec(pixelWidth: 8, pixelHeight: 8),
          const AssetProfile(),
        );
        addTearDown(binding.detach);
        producer.last.describe(descriptor);
        await tester.pumpWidget(host(MediaBadge.binding(binding)));

        final texts = [
          for (final text in tester.widgetList<Text>(find.byType(Text)))
            text.data,
        ];
        expect(texts, [?label]);
      });
    }

    testWidgets('counts down while the clip plays', (tester) async {
      final binding = scope.attach(
        key,
        const AssetSpec(pixelWidth: 8, pixelHeight: 8),
        const AssetProfile(animate: true, loop: true),
      );
      addTearDown(binding.detach);
      producer.last
        ..describe(
          const MediaDescriptor(
            key: key,
            kind: MediaKind.video,
            duration: Duration(seconds: 13),
          ),
        )
        ..advance(
          AssetStage.full,
          frames: List.filled(13, const Duration(seconds: 1)),
        );
      await tester.pumpWidget(host(MediaBadge.binding(binding)));
      expect(find.text('0:13'), findsOneWidget);

      for (var i = 1; i <= 6; i++) {
        ticks.tick(Duration(milliseconds: 500 * i));
        binding.advancePlayback();
      }
      await tester.pump();

      expect(find.text('0:10'), findsOneWidget);
    });

    testWidgets('counts down while another surface of the entry plays the '
        'clip (a view that only shows the controls)', (tester) async {
      const spec = AssetSpec(pixelWidth: 8, pixelHeight: 8);
      final playing = scope.attach(
        key,
        spec,
        const AssetProfile(animate: true, loop: true),
      );
      addTearDown(playing.detach);
      producer.last
        ..describe(
          const MediaDescriptor(
            key: key,
            kind: MediaKind.video,
            duration: Duration(seconds: 13),
          ),
        )
        ..advance(
          AssetStage.full,
          frames: List.filled(13, const Duration(seconds: 1)),
        );
      final controls = scope.attach(key, spec, const AssetProfile());
      addTearDown(controls.detach);
      await tester.pumpWidget(host(MediaBadge.binding(controls)));
      expect(find.text('0:13'), findsOneWidget);

      for (var i = 1; i <= 6; i++) {
        ticks.tick(Duration(milliseconds: 500 * i));
        playing.advancePlayback();
        await tester.pump(const Duration(milliseconds: 16));
      }

      expect(find.text('0:10'), findsOneWidget);
    });

    testWidgets('picks the count-down up again when the clip moves after '
        'standing still for long (a viewer held it, then seeked it back)', (
      tester,
    ) async {
      const spec = AssetSpec(pixelWidth: 8, pixelHeight: 8);
      final playing = scope.attach(
        key,
        spec,
        const AssetProfile(animate: true, loop: true),
      );
      addTearDown(playing.detach);
      final content = producer.last
        ..describe(
          const MediaDescriptor(
            key: key,
            kind: MediaKind.video,
            duration: Duration(seconds: 13),
          ),
        );
      final clip = content.advance(
        AssetStage.full,
        frames: List.filled(13, const Duration(seconds: 1)),
      );
      final controls = scope.attach(key, spec, const AssetProfile());
      addTearDown(controls.detach);
      await tester.pumpWidget(host(MediaBadge.binding(controls)));

      // Held for seconds: the clip stands still.
      final hold = scope.holdPlayback(key, spec);
      for (var i = 0; i < 180; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      // Seeked back and let go, after the viewer's close.
      clip.seekPlayback(const Duration(seconds: 2));
      hold.release();
      for (var i = 0; i < 120; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.text('0:11'), findsOneWidget);

      var t = const Duration(seconds: 10);
      for (var i = 1; i <= 6; i++) {
        t += const Duration(milliseconds: 500);
        ticks.tick(t);
        playing.advancePlayback();
        await tester.pump(const Duration(milliseconds: 600));
      }

      expect(find.text('0:08'), findsOneWidget);
    });

    testWidgets('a held or paused clip keeps the time left at its position, '
        'not the whole length', (tester) async {
      final binding = scope.attach(
        key,
        const AssetSpec(pixelWidth: 8, pixelHeight: 8),
        const AssetProfile(animate: true, loop: true),
      );
      addTearDown(binding.detach);
      producer.last
        ..describe(
          const MediaDescriptor(
            key: key,
            kind: MediaKind.video,
            duration: Duration(seconds: 13),
          ),
        )
        ..advance(
          AssetStage.full,
          frames: List.filled(13, const Duration(seconds: 1)),
        );
      await tester.pumpWidget(host(MediaBadge.binding(binding)));
      for (var i = 1; i <= 6; i++) {
        ticks.tick(Duration(milliseconds: 500 * i));
        binding.advancePlayback();
      }
      await tester.pump();
      expect(find.text('0:10'), findsOneWidget);

      final hold = scope.holdPlayback(
        key,
        const AssetSpec(pixelWidth: 8, pixelHeight: 8),
      );
      await tester.pump();
      expect(binding.isPlaying, isFalse);
      expect(find.text('0:10'), findsOneWidget);

      hold.release();
      binding.visible = false;
      await tester.pump();
      expect(find.text('0:10'), findsOneWidget);
    });

    testWidgets('a host style from its theme changes colours and text only', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: MediaLoadingStyleScope(
            style: (platform) => platform.copyWith(
              badge: platform.badge.copyWith(
                background: Colors.teal,
                textStyle: platform.badge.textStyle.copyWith(
                  color: Colors.amber,
                ),
              ),
            ),
            child: const Align(
              alignment: Alignment.topLeft,
              child: MediaBadge(gif: true),
            ),
          ),
        ),
      );

      final text = tester.widget<Text>(find.text('GIF'));
      expect(text.style!.color, Colors.amber);
      expect(text.style!.fontSize, 12);
      final box = tester.widget<DecoratedBox>(find.byType(DecoratedBox));
      expect((box.decoration as BoxDecoration).color, Colors.teal);
      expect(
        (box.decoration as BoxDecoration).borderRadius,
        BorderRadius.circular(8),
      );
    });
  });

  test('pins each platform style', () {
    expect(MediaBadgeStyle.$Android.offset, const Offset(4, 4));
    // 16.5 high around a 12 line of 1.25: 0.75 above and below, 6 aside.
    expect(
      MediaBadgeStyle.$Android.padding,
      const EdgeInsets.symmetric(horizontal: 6, vertical: 0.75),
    );
    expect(MediaBadgeStyle.$Android.fade, const Duration(milliseconds: 160));
    // 18 high around an 11 line of 1.27: 2 above and below, 7 aside.
    expect(
      MediaBadgeStyle.$IOS.padding,
      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    );
    // A pill whatever its height.
    expect(MediaBadgeStyle.$Desktop.radius, greaterThanOrEqualTo(100));
    expect(MediaBadgeStyle.$Android.background, const Color(0x66000000));
    expect(MediaBadgeStyle.$Android.textStyle.fontSize, 12);
    expect(MediaBadgeStyle.$IOS.offset, const Offset(6, 6));
    expect(MediaBadgeStyle.$IOS.radius, 9);
    expect(MediaBadgeStyle.$IOS.textStyle.fontSize, 11);
    expect(MediaBadgeStyle.$IOS.fade, const Duration(milliseconds: 200));
    expect(MediaBadgeStyle.$Desktop.background, const Color(0x54000000));
    expect(MediaBadgeStyle.$Desktop.textStyle.fontSize, 13);
    expect(MediaLoadingStyle.$IOS.badge, MediaBadgeStyle.$IOS);
  });
}
