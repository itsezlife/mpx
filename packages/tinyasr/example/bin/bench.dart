import 'dart:io';

import 'package:tinyasr_bench/bench.dart';

/// `dart run bin/bench.dart <folder>`: the same measures on a computer.
Future<void> main(List<String> args) =>
    Bench(args.single, stdout.writeln).run();
