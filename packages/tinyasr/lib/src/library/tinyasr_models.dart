import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:tinyasr/src/binding/tinyasr_binding.dart';
import 'package:tinyasr/src/library/tinyasr_arguments.dart';
import 'package:tinyasr/src/library/tinyasr_context.dart';
import 'package:tinyasr/src/library/tinyasr_event.dart';
import 'package:tinyasr/src/library/tinyasr_exception.dart';
import 'package:tinyasr/src/library/tinyasr_json.dart';
import 'package:tinyasr/src/library/tinyasr_model_data.dart';
import 'package:tinyasr/src/library/tinyasr_word.dart';

/// Room for a reason. The longest one lists every language of a model; what
/// does not fit is cut.
const _errorSize = 2048;

/// A loaded recognizer with its voice detector, and a paragraph model when one
/// is set.
///
/// Any number of sessions and files may be open on it, and their calls may
/// alternate: each keeps a state of its own.
final class TinyasrModels {
  TinyasrModels._(this._handle) {
    _ModelsHandle.dropped.attach(this, _handle, detach: this);
  }

  /// See `TinyasrLibrary.loadModels`.
  @internal
  factory TinyasrModels.load(
    TinyasrBinding binding, {
    required TinyasrModelData recognizer,
    required TinyasrModelData voiceDetector,
  }) {
    final address = binding._orThrow(
      TinyasrException.ofLoad,
      (error) => switch ((recognizer, voiceDetector)) {
        (TinyasrModelFile(path: final asr), TinyasrModelFile(path: final vad))
            when binding.opensFiles =>
          binding.usingText(
            TinyasrArguments.text(asr, 'recognizer'),
            (asr) => binding.usingText(
              TinyasrArguments.text(vad, 'voiceDetector'),
              (vad) => binding.loadFile(asr, vad, error, _errorSize),
            ),
          ),
        _ => binding.usingModel(
          recognizer,
          TinyasrFault.recognizer,
          (asr, asrSize) => binding.usingModel(
            voiceDetector,
            TinyasrFault.voiceDetector,
            (vad, vadSize) =>
                binding.load(asr, asrSize, vad, vadSize, error, _errorSize),
          ),
        ),
      },
    );
    return TinyasrModels._(_ModelsHandle(binding, address));
  }

  final _ModelsHandle _handle;

  TinyasrBinding get _binding => _handle.binding;

  /// The codes of the languages it hears, as its file names them. A run takes
  /// one of them.
  late final List<String> languages = List.unmodifiable([
    for (var i = 0; i < _binding.langCount(_handle.address); i++)
      _binding.text(_binding.lang(_handle.address, i))!,
  ]);

  /// How much live sound it takes in at a time: new words show this much after
  /// they were said at the earliest.
  late final Duration chunk = Duration(
    milliseconds: _binding.chunkMs(_handle.address),
  );

  /// Whether [close] was called.
  bool get isClosed => _handle.isClosed;

  /// Sets the model that breaks a text into lines and paragraphs, or none. One
  /// that is refused leaves the last in place.
  ///
  /// With it, a file's pieces come later: up to four are read ahead.
  ///
  /// Throws a [StateError] while a session or a file is open.
  void setParagraphs(TinyasrModelData? paragraphs) {
    final models = _handle.idle('the paragraph model');
    TinyasrException refused(String message) =>
        TinyasrException(TinyasrFault.paragraphs, message);
    _binding._orThrow(
      refused,
      (error) => switch (paragraphs) {
        null => _binding.setPara(models, 0, 0, error, _errorSize),
        TinyasrModelFile(:final path) when _binding.opensFiles =>
          // An empty path and an empty file would turn paragraphs off.
          path.isEmpty
              ? throw refused('no paragraph model')
              : _binding.usingText(
                  TinyasrArguments.text(path, 'paragraphs'),
                  (path) =>
                      _binding.setParaFile(models, path, error, _errorSize),
                ),
        _ => _binding.usingModel(
          paragraphs,
          TinyasrFault.paragraphs,
          (model, size) => size == 0
              ? throw refused('no paragraph model')
              : _binding.setPara(models, model, size, error, _errorSize),
        ),
      },
    );
  }

  /// Sets how many threads work on the long steps, the calling one among them;
  /// 1 at first. The text is the same for any number.
  ///
  /// The others start at the first step, and keep to the cores the calling
  /// thread is held to then (`TinyasrCpu`). As many as the processor has of its
  /// fastest cores is the most that helps.
  ///
  /// Throws a [StateError] while a session or a file is open.
  void setThreads(int threads) => _binding.setThreads(
    _handle.idle('the number of threads'),
    TinyasrArguments.threads(threads),
  );

  /// Starts to hear live sound in [language], one of [languages].
  ///
  /// [beam] is how many readings the passes over a whole sentence weigh: 0 for
  /// the library's default (4), 1 for the fastest. [lowCpu] saves work on a
  /// slow device. [clock] is a clock in seconds that never goes back; the
  /// library times itself by it and does less when it falls behind. It has its
  /// own when null.
  ///
  /// A word at the very start of a sound may be lost when the sound is short. A
  /// quarter of a second of silence before it brings the word back, and the
  /// times in the answer are then that much later.
  ///
  /// Throws a [TinyasrException] of [TinyasrFault.language] for a language the
  /// model does not have.
  TinyasrSession startSession({
    required String language,
    int beam = 0,
    bool lowCpu = false,
    double Function()? clock,
  }) {
    final models = _handle.open;
    TinyasrArguments.beam(beam);
    final address = _start(
      language,
      (language, error) => _binding.sessionNew(
        models,
        language,
        clock,
        beam,
        lowCpu ? 1 : 0,
        error,
        _errorSize,
      ),
    );
    return TinyasrSession._(
      this,
      _RunHandle(_handle, address, _binding.sessionFree),
    );
  }

  /// Starts on a recording in [language]; [beam] and the start of a short
  /// sound as for [startSession].
  ///
  /// Throws a [TinyasrException] of [TinyasrFault.language] for a language the
  /// model does not have.
  TinyasrFile startFile({required String language, int beam = 0}) {
    final models = _handle.open;
    TinyasrArguments.beam(beam);
    final address = _start(
      language,
      (language, error) =>
          _binding.fileNew(models, language, beam, error, _errorSize),
    );
    return TinyasrFile._(this, _RunHandle(_handle, address, _binding.fileFree));
  }

  int _start(String language, int Function(int language, int error) start) =>
      _binding.usingText(
        TinyasrArguments.text(language, 'language'),
        (language) => _binding._orThrow(
          (message) => TinyasrException(TinyasrFault.language, message),
          (error) => start(language, error),
        ),
      );

  /// Releases the models. A second call does nothing.
  ///
  /// Throws a [StateError] while a session or a file is open: they work on
  /// these models.
  void close() {
    if (_handle.isClosed) return;
    _handle.idle('the models');
    _ModelsHandle.dropped.detach(this);
    _handle.release();
  }
}

/// Live sound in one language, whose text comes as it is spoken.
///
/// It keeps the sound of the open sentence, and some more with every minute of
/// silence: end a session that hears nothing for long.
final class TinyasrSession {
  TinyasrSession._(this._models, this._handle) {
    _RunHandle.dropped.attach(this, _handle, detach: this);
  }

  // Held, so that models still in use are never taken for dropped.
  final TinyasrModels _models;
  final _RunHandle _handle;

  TinyasrBinding get _binding => _models._binding;

  /// The code of its language, as the model's file has it.
  late final String language = _binding.text(
    _binding.sessionLang(_handle.open),
  )!;

  /// Hears [samples] (one channel, 16000 a second, -1 to 1) and tells what
  /// changed. Any length will do; what is left over 40 ms waits for the next.
  /// After [finish] nothing is heard.
  List<TinyasrTextEvent> push(Float32List samples) {
    final session = _handle.open;
    TinyasrArguments.samples(samples);
    return _events(
      _binding.usingSamples(
        samples,
        (address) => _binding.text(
          _binding.sessionPush(session, address, samples.length),
        ),
      ),
    );
  }

  /// Ends the sound: every open word becomes final. A second call tells
  /// nothing.
  List<TinyasrTextEvent> finish() =>
      _events(_binding.text(_binding.sessionFinish(_handle.open)));

  List<TinyasrTextEvent> _events(String? json) =>
      TinyasrJson.events(json ?? (throw _noAnswer));

  /// Sets what is said to be about, or nothing.
  void setContext(TinyasrContext? context) {
    final session = _handle.open;
    _binding._usingContext(
      context,
      (title, description, caption, score) => _binding.sessionSetContext(
        session,
        title,
        description,
        caption,
        score,
      ),
    );
  }

  /// Releases it. A second call does nothing.
  void close() {
    if (_handle.isClosed) return;
    _RunHandle.dropped.detach(this);
    _handle.release();
  }
}

/// A recording in one language, heard piece by piece: a piece is a sentence,
/// or 20 seconds of a longer one.
///
/// Push some sound, take [next] until it gives null, and so on; then [finish]
/// and take [next] until null again. Taken like this it holds only the sound of
/// a piece or two.
final class TinyasrFile {
  TinyasrFile._(this._models, this._handle) {
    _RunHandle.dropped.attach(this, _handle, detach: this);
  }

  // Held, so that models still in use are never taken for dropped.
  final TinyasrModels _models;
  final _RunHandle _handle;

  TinyasrBinding get _binding => _models._binding;

  /// The code of its language, as the model's file has it.
  late final String language = _binding.text(_binding.fileLang(_handle.open))!;

  /// Adds [samples] (one channel, 16000 a second, -1 to 1). Fast: the work is
  /// in [next]. After [finish] nothing is added.
  void push(Float32List samples) {
    final file = _handle.open;
    TinyasrArguments.samples(samples);
    _binding.usingSamples(
      samples,
      (address) => _binding.filePush(file, address, samples.length),
    );
  }

  /// Says that no more sound comes.
  void finish() => _binding.fileFinish(_handle.open);

  /// The words of the next piece; null when it needs more sound, or after
  /// [finish] when there are no more.
  List<TinyasrWord>? next() =>
      switch (_binding.text(_binding.fileNext(_handle.open))) {
        null => null,
        final json => TinyasrJson.words(json),
      };

  /// How much of the sound pushed so far is heard, 0 to 1.
  double get progress => _binding.fileProgress(_handle.open);

  /// The end of what was heard, from the start of the sound.
  Duration get position => Duration(
    milliseconds: (_binding.filePosition(_handle.open) * 1000).round(),
  );

  /// Sets what is said to be about, or nothing.
  void setContext(TinyasrContext? context) {
    final file = _handle.open;
    _binding._usingContext(
      context,
      (title, description, caption, score) =>
          _binding.fileSetContext(file, title, description, caption, score),
    );
  }

  /// Releases it, done or not. A second call does nothing.
  void close() {
    if (_handle.isClosed) return;
    _RunHandle.dropped.detach(this);
    _handle.release();
  }
}

const _noAnswer = TinyasrException(
  TinyasrFault.crashed,
  'the library gave no answer',
);

// --- Lifetimes --------------------------------------------------------------

/// The models in the library's memory. Kept apart from [TinyasrModels], so that
/// it outlives one that was dropped.
///
/// The garbage collector finds dropped models and their dropped sessions in
/// any order, and the library must see the sessions go first: so the models go
/// with the last of them.
final class _ModelsHandle {
  _ModelsHandle(this.binding, this.address);

  static final Finalizer<_ModelsHandle> dropped = Finalizer((handle) {
    handle._isDropped = true;
    if (handle._running == 0) handle.release();
  });

  final TinyasrBinding binding;
  final int address;
  int _running = 0;
  bool _isDropped = false;
  bool isClosed = false;

  /// The address while it may be used.
  int get open =>
      isClosed ? throw StateError('The models are closed.') : address;

  /// The address while nothing works on the models, to change [what].
  int idle(String what) => _running == 0
      ? open
      : throw StateError(
          '$_running sessions and files are open: '
          'close them before $what can go or change.',
        );

  void release() {
    isClosed = true;
    binding.free(address);
  }
}

/// A session or a file in the library's memory.
final class _RunHandle {
  _RunHandle(this._models, this._address, this._free) {
    _models._running++;
  }

  static final Finalizer<_RunHandle> dropped = Finalizer(
    (handle) => handle.release(),
  );

  final _ModelsHandle _models;
  final int _address;
  final void Function(int address) _free;
  bool isClosed = false;

  int get open => isClosed ? throw StateError('It is closed.') : _address;

  void release() {
    isClosed = true;
    _free(_address);
    _models._running--;
    if (_models._isDropped && _models._running == 0) _models.release();
  }
}

// --- Calls ------------------------------------------------------------------

extension on TinyasrBinding {
  /// What [call] gives, or the failure of the reason it wrote when that is 0.
  ///
  /// Some failures leave the reason as it was, so it is emptied first, and one
  /// without a reason is a failure all the same.
  int _orThrow(
    TinyasrException Function(String message) failure,
    int Function(int error) call,
  ) => using(_errorSize, (error) {
    write(error, Uint8List(1));
    final result = call(error);
    if (result != 0) return result;
    final reason = text(error)!;
    throw failure(reason.isEmpty ? 'the library gave no reason' : reason);
  });

  void _usingContext(
    TinyasrContext? context,
    void Function(int title, int description, int caption, double score) body,
  ) {
    if (context != null) TinyasrArguments.context(context);
    usingText(
      context?.title,
      (title) => usingText(
        context?.description,
        (description) => usingText(
          context?.caption,
          (caption) => body(
            title,
            description,
            caption,
            math.max(context?.score ?? 0, 0),
          ),
        ),
      ),
    );
  }
}

/// A model's bytes for the length of a load.
@internal
extension TinyasrModelBinding on TinyasrBinding {
  /// Runs [body] with the bytes of [model] in the library's memory.
  T usingModel<T>(
    TinyasrModelData model,
    TinyasrFault fault,
    T Function(int address, int size) body,
  ) {
    switch (model) {
      case TinyasrModelBytes(:final bytes):
        return using(bytes.length, (address) {
          write(address, bytes);
          return body(address, bytes.length);
        });
      case TinyasrModelFile(:final path):
        final (:address, :size) = readFile(path, fault);
        return _released(address, size, body);
      case TinyasrModelMemory(:final address, :final size):
        return _released(address, size, body);
    }
  }

  T _released<T>(
    int address,
    int size,
    T Function(int address, int size) body,
  ) {
    try {
      return body(address, size);
    } finally {
      release(address, size);
    }
  }
}
