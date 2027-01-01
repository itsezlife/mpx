import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:mpx_speech/src/models/pinned_speech_models.dart';
import 'package:mpx_speech/src/models/speech_model_file.dart';
import 'package:mpx_speech/src/models/speech_model_source.dart';

/// The source that needs no server of the host: a list that is known and a
/// public repository of files.
///
/// A file's `location` is its path in the repository. Requests say nothing
/// about who asks; the repository's host sees the address they come from.
final class RepositoryModelSource implements SpeechModelSource {
  /// Offers [files] of a repository's [root]; the pinned ones of the public
  /// repository by default. [client] is the host's, which closes it; without
  /// one each transfer has its own.
  RepositoryModelSource({
    this.files = PinnedSpeechModels.files,
    Uri? root,
    http.Client? client,
  }) : root = root ?? _pinned,
       _client = client;

  static final Uri _pinned = Uri.parse(
    'https://huggingface.co/${PinnedSpeechModels.repository}'
    '/resolve/${PinnedSpeechModels.revision}/',
  );

  /// The list.
  final List<SpeechModelFile> files;

  /// What a file's location is added to; it ends with a slash.
  final Uri root;

  final http.Client? _client;

  @override
  Future<List<SpeechModelFile>> models() async => files;

  @override
  Stream<List<int>> read(SpeechModelFile file, {int offset = 0}) {
    final aborted = Completer<void>();
    final client = _client ?? http.Client();
    StreamSubscription<List<int>>? body;
    late final StreamController<List<int>> out;

    Future<void> send() async {
      final request = http.AbortableRequest(
        'GET',
        root.resolve(file.location),
        abortTrigger: aborted.future,
      );
      if (offset > 0) request.headers['range'] = 'bytes=$offset-';
      try {
        final response = await client.send(request);
        if (aborted.isCompleted) return;
        final bytes = switch (response.statusCode) {
          206 when _startsAt(response, offset) => response.stream,
          // The whole file, where ranges are not served.
          200 => _after(response.stream, offset),
          final status => throw http.ClientException(
            'The answer was $status',
            request.url,
          ),
        };
        body = bytes.listen(
          out.add,
          onError: out.addError,
          onDone: () => unawaited(out.close()),
          cancelOnError: true,
        );
        if (out.isPaused) body!.pause();
      } on Object catch (error, stackTrace) {
        if (aborted.isCompleted) return;
        out.addError(error, stackTrace);
        unawaited(out.close());
      }
    }

    out = StreamController(
      onListen: () => unawaited(send()),
      onPause: () => body?.pause(),
      onResume: () => body?.resume(),
      onCancel: () {
        if (!aborted.isCompleted) aborted.complete();
        body?.cancel().ignore();
        if (_client == null) client.close();
      },
    );
    return out.stream;
  }

  /// A browser may not be shown the range it got; then it is what was asked.
  static bool _startsAt(http.StreamedResponse response, int offset) {
    final range = response.headers['content-range'];
    return range == null || range.startsWith('bytes $offset-');
  }

  static Stream<List<int>> _after(Stream<List<int>> bytes, int offset) {
    var left = offset;
    return bytes.map((piece) {
      if (left == 0) return piece;
      final skipped = left < piece.length ? left : piece.length;
      left -= skipped;
      return piece.sublist(skipped);
    });
  }
}
