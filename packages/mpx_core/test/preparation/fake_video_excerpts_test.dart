import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

void main() {
  VideoExcerptsContract.run(() {
    final excerpts = FakeVideoExcerpts();
    return VideoExcerptsHarness(
      excerpts: excerpts,
      path: '/clip.mp4',
      unreadable: '/gone.mp4',
      edits: PreparationEdits(
        recipe: EditRecipe(
          source: const RecipeSource(
            MediaDimensions(1280, 720),
            duration: Duration(seconds: 5),
          ),
        ),
        directory: '/edits',
      ),
      filesHeld: () =>
          excerpts.held.where((excerpt) => !excerpt.isRunning).length,
      settle: () async {
        for (final excerpt in excerpts.made) {
          excerpt.source == '/gone.mp4' ? excerpt.fail() : excerpt.complete();
        }
        await Future<void>.delayed(Duration.zero);
      },
    );
  });
}
