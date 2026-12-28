import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_ui/mpx_ui.dart';

import '../golden_baseline.dart';

void main() {
  useGoldenBaselines('test/files/file_row_golden_test.dart');

  for (final (platform, style) in [
    ('android', FileRowStyle.$Android),
    ('ios', FileRowStyle.$IOS),
  ]) {
    for (final direction in TextDirection.values) {
      testWidgets('a row in each state ($platform, ${direction.name})', (
        tester,
      ) async {
        final producer = FakeAssetProducer()
          ..onProduce = (attempt) =>
              attempt.advance(AssetStage.full, fill: const Color(0xFF7E57C2));
        final clock = PlaybackClock(ticks: ManualPlaybackTickSource());
        final scope = AssetCacheScope(producer: producer, clock: clock);
        addTearDown(() {
          scope.dispose();
          clock.dispose();
        });
        FileRow row(
          String name, {
          MediaKey? thumbnail,
          String? subtitle = '1.5 MB',
          bool selected = false,
          bool enabled = true,
          Widget? trailing,
        }) => FileRow(
          name: name,
          subtitle: subtitle,
          thumbnail: thumbnail,
          selected: selected,
          enabled: enabled,
          trailing: trailing,
          style: style,
          onTap: () {},
        );
        await tester.pumpWidget(
          Directionality(
            textDirection: direction,
            child: AssetCacheProvider(
              scope: scope,
              child: Align(
                alignment: Alignment.topLeft,
                child: RepaintBoundary(
                  child: SizedBox(
                    width: 320,
                    child: ColoredBox(
                      color: const Color(0xFF000000),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          row('notes.doc'),
                          row('sheet.csv', selected: true),
                          row('report.pdf', enabled: false),
                          row('a-long-name-of-an-archive.zip'),
                          row('Makefile', subtitle: null),
                          row(
                            'photo.jpeg',
                            thumbnail: const MediaKey$External('photo'),
                            selected: true,
                            trailing: const SizedBox.square(
                              dimension: 24,
                              child: ColoredBox(color: Color(0xFF9E9E9E)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(RepaintBoundary).first,
          matchesGoldenFile(
            'goldens/file_row_${platform}_${direction.name}.png',
          ),
        );
      });
    }
  }
}
