import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

void main() {
  testWidgets('a widget follows who sounds now', (tester) async {
    final arbiter = FakeSoundArbiter();
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: SoundHoldersListenable(arbiter),
        builder: (context, holders, _) => Text(
          holders.map((claim) => claim.kind.name).join(),
          textDirection: TextDirection.ltr,
        ),
      ),
    );
    final handle = arbiter.file(const SoundClaim(SoundKind.music));
    await tester.pump();
    expect(find.text('music'), findsOneWidget);

    handle.dispose();
    await tester.pump();
    expect(find.text(''), findsOneWidget);
  });
}
