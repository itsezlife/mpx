import 'package:mpx_speech/src/models/speech_model_file.dart';

/// Where models come from: which there are, and the bytes of one.
///
/// Going on after a break, checking, unpacking, keeping and deleting are not
/// its work: they are the same for every source.
///
/// ## Contract
///
/// - [models] gives the whole list each time. It fails where the list cannot
///   be had.
/// - [read] gives the bytes of a file from an offset, in pieces of any size,
///   as they are at the source: a gzipped file stays gzipped. It fails when
///   they stop coming, and ends when they are all there.
/// - Cancelling the subscription of [read] stops the transfer.
/// - An address that is only good for a while is renewed here.
abstract interface class SpeechModelSource {
  /// The models there are.
  Future<List<SpeechModelFile>> models();

  /// The bytes of [file] from [offset] on.
  Stream<List<int>> read(SpeechModelFile file, {int offset = 0});
}
