// The C API of native/third_party/tinyasr/include, bound by hand. The asset id
// of these `@Native`s is this file's library URI, the name hook/build.dart
// registers the library under: moving this file means changing `_assetName`
// there. The names are the headers' and are documented there.
//
// Not bound: the two functions that take the host's own pool. Its tasks run on
// threads of the host, where no Dart closure can be called; the library's own
// threads (`tinyasr_set_threads`) do the same work.
//
// None is a leaf call: a leaf holds up the garbage collection of every isolate
// of the app for as long as it runs, and most of these run long.
// ignore_for_file: public_member_api_docs, non_constant_identifier_names
import 'dart:ffi';

typedef Text = Pointer<Uint8>;
typedef Models = Pointer<Void>;
typedef Session = Pointer<Void>;
typedef FilePass = Pointer<Void>;
typedef Identifier = Pointer<Void>;
typedef Clock = Pointer<NativeFunction<Double Function()>>;

@Native<Uint32 Function()>()
external int tinyasr_version();

@Native<
  Models Function(Pointer<Uint8>, Size, Pointer<Uint8>, Size, Text, Size)
>()
external Models tinyasr_load(
  Pointer<Uint8> asr,
  int asrLength,
  Pointer<Uint8> vad,
  int vadLength,
  Text error,
  int errorLength,
);

@Native<Models Function(Text, Text, Text, Size)>()
external Models tinyasr_load_file(
  Text asrPath,
  Text vadPath,
  Text error,
  int errorLength,
);

@Native<Int Function(Models, Pointer<Uint8>, Size, Text, Size)>()
external int tinyasr_set_para(
  Models models,
  Pointer<Uint8> para,
  int paraLength,
  Text error,
  int errorLength,
);

@Native<Int Function(Models, Text, Text, Size)>()
external int tinyasr_set_para_file(
  Models models,
  Text path,
  Text error,
  int errorLength,
);

@Native<Void Function(Models)>()
external void tinyasr_free(Models models);

@Native<Uint32 Function(Models)>()
external int tinyasr_chunk_ms(Models models);

@Native<Uint32 Function(Models)>()
external int tinyasr_lang_count(Models models);

@Native<Text Function(Models, Uint32)>()
external Text tinyasr_lang(Models models, int index);

@Native<Void Function(Models, Uint32)>()
external void tinyasr_set_threads(Models models, int threads);

@Native<Session Function(Models, Text, Clock, Uint32, Int, Text, Size)>()
external Session tinyasr_session_new(
  Models models,
  Text language,
  Clock clock,
  int beam,
  int lowCpu,
  Text error,
  int errorLength,
);

@Native<Text Function(Session, Pointer<Float>, Size)>()
external Text tinyasr_session_push(
  Session session,
  Pointer<Float> samples,
  int count,
);

@Native<Text Function(Session)>()
external Text tinyasr_session_finish(Session session);

@Native<Text Function(Session)>()
external Text tinyasr_session_lang(Session session);

@Native<Void Function(Session, Text, Text, Text, Float)>()
external void tinyasr_session_set_context(
  Session session,
  Text title,
  Text description,
  Text caption,
  double score,
);

@Native<Void Function(Session)>()
external void tinyasr_session_free(Session session);

@Native<FilePass Function(Models, Text, Uint32, Text, Size)>()
external FilePass tinyasr_file_new(
  Models models,
  Text language,
  int beam,
  Text error,
  int errorLength,
);

@Native<Void Function(FilePass, Text, Text, Text, Float)>()
external void tinyasr_file_set_context(
  FilePass file,
  Text title,
  Text description,
  Text caption,
  double score,
);

@Native<Void Function(FilePass, Pointer<Float>, Size)>()
external void tinyasr_file_push(
  FilePass file,
  Pointer<Float> samples,
  int count,
);

@Native<Void Function(FilePass)>()
external void tinyasr_file_finish(FilePass file);

@Native<Text Function(FilePass)>()
external Text tinyasr_file_lang(FilePass file);

@Native<Text Function(FilePass)>()
external Text tinyasr_file_next(FilePass file);

@Native<Float Function(FilePass)>()
external double tinyasr_file_progress(FilePass file);

@Native<Float Function(FilePass)>()
external double tinyasr_file_position(FilePass file);

@Native<Void Function(FilePass)>()
external void tinyasr_file_free(FilePass file);

@Native<Identifier Function(Pointer<Uint8>, Size)>()
external Identifier tinylid_load(Pointer<Uint8> model, int length);

@Native<Void Function(Identifier)>()
external void tinylid_free(Identifier model);

@Native<Uint32 Function(Identifier)>()
external int tinylid_num_languages(Identifier model);

@Native<Text Function(Identifier, Uint32)>()
external Text tinylid_language(Identifier model, int index);

@Native<
  Int32 Function(
    Identifier,
    Pointer<Float>,
    Size,
    Uint32,
    Int32,
    Pointer<Float>,
  )
>()
external int tinylid_predict(
  Identifier model,
  Pointer<Float> samples,
  int count,
  int sampleRate,
  int exact,
  Pointer<Float> out,
);

@Native<Void Function(Identifier, Uint32)>()
external void tinylid_set_threads(Identifier model, int threads);

@Native<
  Int32 Function(
    Identifier,
    Pointer<Float>,
    Size,
    Uint32,
    Int32,
    Pointer<Float>,
  )
>()
external int tinylid_predict_parallel(
  Identifier model,
  Pointer<Float> samples,
  int count,
  int sampleRate,
  int exact,
  Pointer<Float> out,
);

@Native<
  Int32 Function(
    Identifier,
    Pointer<Float>,
    Size,
    Text,
    Text,
    Size,
    Pointer<Float>,
  )
>()
external int tinylid_detect(
  Identifier model,
  Pointer<Float> samples,
  int count,
  Text candidates,
  Text language,
  int languageLength,
  Pointer<Float> probability,
);

@Native<Int32 Function(Identifier, Pointer<Float>, Text, Pointer<Float>)>()
external int tinylid_restrict(
  Identifier model,
  Pointer<Float> probabilities,
  Text languages,
  Pointer<Float> out,
);

@Native<Int32 Function(Identifier, Pointer<Uint8>, Size)>()
external int tinylid_set_vad(Identifier model, Pointer<Uint8> vad, int length);

@Native<Int64 Function(Identifier, Pointer<Float>, Size, Pointer<Float>)>()
external int tinylid_speech(
  Identifier model,
  Pointer<Float> samples,
  int count,
  Pointer<Float> out,
);

@Native<
  Int32 Function(Identifier, Pointer<Float>, Size, Uint32, Pointer<Float>)
>()
external int tinylid_log_mel(
  Identifier model,
  Pointer<Float> samples,
  int count,
  int sampleRate,
  Pointer<Float> out,
);
