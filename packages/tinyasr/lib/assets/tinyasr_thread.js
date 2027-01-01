// A thread of tinyasr in a page: a worker that runs tasks of the library's
// parallel steps in the memory it shares with the one that runs the library.
// The other side is lib/src/web/tinyasr_web_threads.dart.
//
// The words both share; see there for what each means.
const TICKET = 0, TASK = 1, CONTEXT = 2, BASE = 3, DONE = 4;
const LEFT = 0xfff; // of TICKET: how many tasks nobody has taken
const BROKEN = 1 << 30; // in DONE: a task did not end
const SPINS = 20000; // before it sleeps: steps follow each other closely

onmessage = async ({ data: { module, memory, words, stack, storage } }) => {
  let run;
  try {
    const env = {
      memory,
      now: () => performance.now() / 1000,
      // A task starts no step of its own.
      parallel_for: () => { throw new Error('a step within a step'); },
    };
    const api = (await WebAssembly.instantiate(module, { env })).exports;
    api.__stack_pointer.value = stack;
    api.__wasm_init_tls(storage);
    run = api.tinyasr_web_task;
  } catch (error) {
    postMessage(String(error));
    return;
  }
  postMessage(null);
  try {
    for (let spins = 0; ;) {
      const ticket = Atomics.load(words, TICKET);
      const left = ticket & LEFT;
      if (left === 0) {
        if (++spins < SPINS) continue;
        Atomics.wait(words, TICKET, ticket);
        spins = 0;
        continue;
      }
      spins = 0;
      // Read before the task is taken: once it is, the step cannot end and the
      // next one cannot write here.
      const task = Atomics.load(words, TASK) >>> 0;
      const context = Atomics.load(words, CONTEXT) >>> 0;
      const index = Atomics.load(words, BASE) + left - 1;
      if (Atomics.compareExchange(words, TICKET, ticket, ticket - 1) !== ticket) {
        continue;
      }
      run(task, context, index);
      Atomics.add(words, DONE, 1);
      Atomics.notify(words, DONE);
    }
  } catch (_) {
    Atomics.or(words, DONE, BROKEN);
    Atomics.notify(words, DONE);
  }
};
