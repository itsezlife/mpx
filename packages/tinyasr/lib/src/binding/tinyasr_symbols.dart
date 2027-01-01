// The C API of native/third_party/tinyasr/include, bound by hand. The asset id
// of these `@Native`s is this file's library URI, the name hook/build.dart
// registers the library under: moving this file means changing `_assetName`
// there. The names are the headers' and are documented there.
// ignore_for_file: public_member_api_docs, non_constant_identifier_names
import 'dart:ffi';

@Native<Uint32 Function()>()
external int tinyasr_version();
