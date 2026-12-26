import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_capture/testing.dart';
import 'package:mpx_core/mpx_core.dart';

void main() {
  group('FakeRoundPreviewPictures', () {
    RoundPreviewPicturesContract.run(() {
      final pictures = FakeRoundPreviewPictures();
      return RoundPreviewPicturesHarness(
        pictures: pictures,
        take: const RecordedTake(
          path: '/round',
          kind: RecordKind.round,
          duration: Duration(seconds: 3),
        ),
        showFrame: () => pictures.last.show(
          const RecordPicture(textureId: 1, size: MediaDimensions(400, 400)),
        ),
      );
    });
  });
}
