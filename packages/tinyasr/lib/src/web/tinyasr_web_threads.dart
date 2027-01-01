import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;

import 'package:tinyasr/src/library/tinyasr_exception.dart';
import 'package:tinyasr/src/web/tinyasr_web_module.dart';

@JS('Int32Array')
extension type _Words._(JSObject _) implements JSObject {
  external factory _Words(_SharedArrayBuffer buffer);
}

@JS('SharedArrayBuffer')
extension type _SharedArrayBuffer._(JSObject _) implements JSObject {
  external factory _SharedArrayBuffer(int length);
}

@JS('Atomics')
extension type _Atomics._(JSObject _) implements JSObject {
  external static int load(_Words words, int index);
  external static int store(_Words words, int index, int value);
  external static int add(_Words words, int index, int value);
  external static int compareExchange(
    _Words words,
    int index,
    int expected,
    int replacement,
  );
  external static int notify(_Words words, int index, int count);
  external static String wait(_Words words, int index, int value, int timeout);
}

@JS('Worker')
extension type _Worker._(JSObject _) implements JSObject {
  external factory _Worker(String url);
  external set onmessage(JSFunction handler);
  external set onerror(JSFunction handler);
  external void postMessage(JSAny? message);
  external void terminate();
}

extension type _ThreadApi._(JSObject _) implements JSObject {
  // The module's own names.
  // ignore_for_file: non_constant_identifier_names
  external int tinyasr_alloc(int size);
  external void tinyasr_web_task(int task, int context, int index);
  @JS('__tls_size')
  external JSObject get tlsSize;
  @JS('__tls_align')
  external JSObject get tlsAlign;
}

/// The threads of the module that shares its memory: workers that take tasks
/// of a parallel step while the thread that started it does the same.
///
/// A step is over within microseconds, so messages between workers are far too
/// slow: they meet in a few shared words (`lib/assets/tinyasr_thread.js` has
/// the other side). [_ticket] holds the number of the step and how many of its
/// tasks nobody has taken, in one word, so that a thread late for one step
/// cannot take a task of the next by mistake.
final class TinyasrWebThreads {
  TinyasrWebThreads._(this._api);

  // The shared words.
  static const int _ticket = 0;
  static const int _task = 1;
  static const int _context = 2;
  static const int _base = 3;
  static const int _done = 4;

  /// How many tasks fit into a ticket.
  static const int _most = 0xfff;
  static const int _steps = 0x7ffff;

  /// Set in [_done] by a thread whose task did not end.
  static const int _broken = 1 << 30;
  static const int _spins = 20000;

  /// A step takes milliseconds. A thread silent for this long was taken by the
  /// browser, and without it the step never ends.
  static const int _patienceMs = 30000;
  static const Duration _startTimeout = Duration(seconds: 10);

  static const int _stackSize = 1 << 20;

  final _ThreadApi _api;
  final _Words _words = _Words(_SharedArrayBuffer(8 * 4));
  final List<_Worker> _workers = [];
  int _step = 0;

  /// How many there are, with the one that runs the library.
  int get count => _workers.length + 1;

  /// Why no more than one thread can run here, or null when more can.
  static String? get unavailable {
    if (!globalContext.has('WorkerGlobalScope')) {
      return 'a page may not wait for its threads: open the library in a '
          'worker';
    }
    if (globalContext['crossOriginIsolated'] case final isolated?
        when (isolated as JSBoolean).toDart) {
      return globalContext.has('Worker') ? null : 'no workers in a worker here';
    }
    return 'the page is not isolated by its server';
  }

  /// Starts [count] - 1 workers from [script] over [module], whose instance
  /// here gives [exports] and works in [memory].
  ///
  /// Throws a [TinyasrException] when one does not start.
  static Future<TinyasrWebThreads> start({
    required int count,
    required Uri script,
    required WasmModule module,
    required WasmMemory memory,
    required JSObject exports,
  }) async {
    final threads = TinyasrWebThreads._(exports as _ThreadApi);
    try {
      await Future.wait([
        for (var i = 1; i < count; i++) threads._add(script, module, memory),
      ]).timeout(_startTimeout);
    } on TimeoutException {
      threads.end();
      throw const TinyasrException(
        TinyasrFault.library,
        'the threads did not start in time',
      );
    } on TinyasrException {
      threads.end();
      rethrow;
    }
    return threads;
  }

  Future<void> _add(Uri script, WasmModule module, WasmMemory memory) {
    final started = Completer<void>();
    void fail(String reason) {
      if (started.isCompleted) return;
      started.completeError(
        TinyasrException(TinyasrFault.library, '$script: $reason'),
        StackTrace.current,
      );
    }

    int of(JSObject global) => (global['value']! as JSNumber).toDartInt;
    // For as long as the module lives, like the thread.
    final align = of(_api.tlsAlign);
    final storage = _api.tinyasr_alloc(of(_api.tlsSize) + align);
    final stack = _api.tinyasr_alloc(_stackSize);
    if (storage == 0 || stack == 0) {
      throw const TinyasrException(
        TinyasrFault.memory,
        'no memory for a thread',
      );
    }
    final worker = _Worker('$script')
      ..onmessage = ((JSObject event) {
        final reason = event['data'] as JSString?;
        if (reason != null) return fail(reason.toDart);
        if (!started.isCompleted) started.complete();
      }).toJS
      ..onerror = ((JSObject event) {
        event.callMethod<JSAny?>('preventDefault'.toJS);
        fail('the worker did not load');
      }).toJS;
    _workers.add(worker);
    worker.postMessage(
      JSObject()
        ..['module'] = module
        ..['memory'] = memory
        ..['words'] = _words
        // A stack grows down from its end.
        ..['stack'] = (stack + _stackSize).toJS
        ..['storage'] = ((storage + align - 1) ~/ align * align).toJS,
    );
    return started.future;
  }

  /// `env.parallel_for` of `tinyasr_web.h`: runs [count] tasks and returns
  /// when all have ended. Throws a [TinyasrException] when one never will.
  void run(int count, int task, int context) {
    for (var base = 0; base < count; base += _most) {
      _runStep(base, math.min(count - base, _most), task, context);
    }
  }

  void _runStep(int base, int count, int task, int context) {
    _Atomics.store(_words, _task, task);
    _Atomics.store(_words, _context, context);
    _Atomics.store(_words, _base, base);
    _Atomics.store(_words, _done, 0);
    _step = (_step + 1) & _steps;
    // Last: with it the step begins.
    _Atomics.store(_words, _ticket, _step << 12 | count);
    _Atomics.notify(_words, _ticket, math.min(count - 1, _workers.length));
    while (true) {
      final ticket = _Atomics.load(_words, _ticket);
      final left = ticket & _most;
      if (left == 0) break;
      if (_Atomics.compareExchange(_words, _ticket, ticket, ticket - 1) !=
          ticket) {
        continue;
      }
      _api.tinyasr_web_task(task, context, base + left - 1);
      _Atomics.add(_words, _done, 1);
    }
    var spins = 0;
    while (true) {
      final done = _Atomics.load(_words, _done);
      if (done == count) return;
      if (done >= _broken) {
        throw const TinyasrException(TinyasrFault.crashed, 'a thread broke');
      }
      if (++spins < _spins) continue;
      if (_Atomics.wait(_words, _done, done, _patienceMs) == 'timed-out') {
        throw const TinyasrException(TinyasrFault.crashed, 'a thread is gone');
      }
    }
  }

  /// Ends the workers.
  void end() {
    for (final worker in _workers) {
      worker.terminate();
    }
    _workers.clear();
  }
}
