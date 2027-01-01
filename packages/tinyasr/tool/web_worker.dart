import 'package:tinyasr/src/recognizer/tinyasr_link_js.dart';

/// The worker of a recogniser in a page; `tool/build_worker.sh` compiles it.
void main() => TinyasrWorker$JS.run();
