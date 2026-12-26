import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

void main() {
  for (final kind in RecordKind.values) {
    group('FakeRecordPreviewEngine, a ${kind.name}', () {
      RecordPreviewEngineContract.run(() {
        final engine = FakeRecordPreviewEngine(
          unplayable: {'/broken'},
          picture: const RecordPicture(
            textureId: 1,
            size: MediaDimensions(400, 400),
          ),
        );
        RecordedTake take(String path) => RecordedTake(
          path: path,
          kind: kind,
          duration: const Duration(seconds: 3),
        );
        return RecordPreviewEngineHarness(
          engine: engine,
          take: take('/take'),
          broken: take('/broken'),
          pass: engine.pass,
        );
      });
    });
  }
}
