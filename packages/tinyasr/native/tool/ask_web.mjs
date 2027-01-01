// Loads each WebAssembly module named on the command line the way a page
// does and asks it for its version and for a model it has to refuse. The
// module with threads runs its tasks here, one after another.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

for (const path of process.argv.slice(2)) {
  const module = new WebAssembly.Module(readFileSync(path));
  const shared = WebAssembly.Module.imports(module).some((i) => i.kind === 'memory');
  const env = { now: () => performance.now() / 1000 };
  if (shared) {
    env.memory = new WebAssembly.Memory({ initial: 1024, maximum: 16384, shared: true });
    env.parallel_for = (n, task, ctx) => {
      for (let i = 0; i < n; i++) api.tinyasr_web_task(task, ctx, i);
    };
  }
  const api = new WebAssembly.Instance(module, { env }).exports;
  const memory = shared ? env.memory : api.memory;

  const version = api.tinyasr_version();
  assert.equal(version, 10);

  const size = 512;
  const error = api.tinyasr_alloc(size);
  assert.equal(error % 16, 0);
  assert.equal(api.tinyasr_load(0, 0, 0, 0, error, size), 0);
  const bytes = new Uint8Array(memory.buffer, error, size).slice();
  const reason = new TextDecoder().decode(bytes.subarray(0, bytes.indexOf(0)));
  assert.match(reason, /no recognizer model/);
  api.tinyasr_dealloc(error, size);

  console.log(`${path}: version ${version}, ${shared ? 'threads' : 'one thread'}`);
}
