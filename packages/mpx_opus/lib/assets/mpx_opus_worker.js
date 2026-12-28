// The Ogg/Opus library off the page's thread: this worker holds the WASM
// build of `native/`, `lib/src/binding/opus_files_js.dart` talks to it.
//
// A message is {id, call, ...}, and each gets one answer, in order: {id, ...}
// with what the call gives, or {id, error} with the library's number for what
// went wrong, or {id, broken} when the library itself cannot go on; the page
// then ends this worker.
'use strict';

/** `MPX_OPUS_ABI_VERSION`: what the calls here are written for. */
const ABI_VERSION = 3;

const ERR_MEMORY = -1;

let library;
let ready;

/** An error the library gave a number. */
class Refused {
  constructor(code) {
    this.code = code;
  }
}

/**
 * What the C library asks of a system. There is none: every file is a bad one,
 * and so is what it would print to before it gives up.
 */
function systemOf(module) {
  const BAD_FILE = 8;
  const system = {};
  for (const { name } of WebAssembly.Module.imports(module)) {
    system[name] = () => BAD_FILE;
  }
  system.proc_exit = (code) => {
    throw new Error(`exit ${code}`);
  };
  return system;
}

async function load(url) {
  const response = await fetch(url);
  if (!response.ok) throw new Error(`${response.status} for ${url}`);
  // Not compiled while it streams: that asks the host for the right MIME type.
  const module = await WebAssembly.compile(await response.arrayBuffer());
  const instance = await WebAssembly.instantiate(module, {
    wasi_snapshot_preview1: systemOf(module),
  });
  library = instance.exports;
  library._initialize();
  const version = library.mpx_opus_abi_version();
  if (version !== ABI_VERSION) {
    throw new Error(`${url} is version ${version}, not ${ABI_VERSION}`);
  }
}

// The memory moves when it grows, so nobody keeps a view of it over a call.
const bytesAt = (at, length) => new Uint8Array(library.memory.buffer, at, length);
const floatsAt = (at, length) =>
  new Float32Array(library.memory.buffer, at, length);

function check(code) {
  if (code < 0) throw new Refused(code);
  return code;
}

/** Calls use(address) with length bytes of the library's memory. */
function withRoom(length, use) {
  const at = library.malloc(Math.max(length, 8));
  if (at === 0) throw new Refused(ERR_MEMORY);
  try {
    return use(at);
  } finally {
    library.free(at);
  }
}

function withBytes(bytes, use) {
  return withRoom(bytes.length, (at) => {
    bytesAt(at, bytes.length).set(bytes);
    return use(at, BigInt(bytes.length));
  });
}

/** Calls create(error) for a handle; a null one fails with *error. */
function handleOf(create) {
  return withRoom(4, (error) => {
    const handle = create(error);
    if (handle !== 0) return handle;
    throw new Refused(new Int32Array(library.memory.buffer, error, 1)[0]);
  });
}

function taken(length, take) {
  if (length === 0) return new Uint8Array(0);
  return withRoom(length, (at) => {
    take(at);
    return bytesAt(at, length).slice();
  });
}

const encoded = (handle) =>
  taken(Number(library.mpx_opus_encoder_pending(handle)), (at) =>
    library.mpx_opus_encoder_take(handle, at),
  );

/** The file made of what add(editor) puts into an editor. */
function edited(serial, add) {
  const editor = library.mpx_opus_editor_create();
  if (editor === 0) throw new Refused(ERR_MEMORY);
  try {
    add(editor);
    check(library.mpx_opus_editor_finish(editor, serial));
    const length = Number(library.mpx_opus_editor_pending(editor));
    return taken(length, (at) => library.mpx_opus_editor_take(editor, at));
  } finally {
    library.mpx_opus_editor_destroy(editor);
  }
}

const calls = {
  startEncoder: ({ bitrate, forVoice, pageSamples, serial }) => ({
    handle: handleOf((error) =>
      library.mpx_opus_encoder_create(
        bitrate,
        forVoice ? 1 : 0,
        BigInt(pageSamples),
        serial,
        error,
      ),
    ),
  }),

  add({ handle, samples }) {
    withRoom(samples.length * 4, (at) => {
      floatsAt(at, samples.length).set(samples);
      check(library.mpx_opus_encoder_add(handle, at, BigInt(samples.length)));
    });
    return { bytes: encoded(handle) };
  },

  flush({ handle }) {
    check(library.mpx_opus_encoder_flush(handle));
    return { bytes: encoded(handle) };
  },

  finish({ handle }) {
    try {
      check(library.mpx_opus_encoder_finish(handle));
      return { bytes: encoded(handle) };
    } finally {
      library.mpx_opus_encoder_destroy(handle);
    }
  },

  closeEncoder({ handle }) {
    library.mpx_opus_encoder_destroy(handle);
    return {};
  },

  openDecoder({ file }) {
    const handle = withBytes(file, (at, length) =>
      handleOf((error) => library.mpx_opus_decoder_open(at, length, error)),
    );
    return {
      handle,
      channels: library.mpx_opus_decoder_channels(handle),
      length: Number(library.mpx_opus_decoder_length(handle)),
    };
  },

  read({ handle, count }) {
    const channels = library.mpx_opus_decoder_channels(handle);
    return withRoom(count * channels * 4, (at) => {
      const read = check(
        Number(library.mpx_opus_decoder_read(handle, at, BigInt(count))),
      );
      return { samples: floatsAt(at, read * channels).slice() };
    });
  },

  seek({ handle, position }) {
    check(library.mpx_opus_decoder_seek(handle, BigInt(position)));
    return {};
  },

  closeDecoder({ handle }) {
    library.mpx_opus_decoder_destroy(handle);
    return {};
  },

  crop: ({ file, start, end, serial }) => ({
    bytes: edited(serial, (editor) =>
      withBytes(file, (at, length) =>
        check(
          library.mpx_opus_editor_append_range(
            editor,
            at,
            length,
            BigInt(start),
            BigInt(end),
          ),
        ),
      ),
    ),
  }),

  join: ({ files, serial }) => ({
    bytes: edited(serial, (editor) => {
      for (const file of files) {
        withBytes(file, (at, length) =>
          check(library.mpx_opus_editor_append(editor, at, length)),
        );
      }
    }),
  }),
};

async function serve(message) {
  const { id, call } = message;
  try {
    await ready;
    const answer = calls[call](message);
    const made = answer.bytes ?? answer.samples;
    self.postMessage({ id, ...answer }, made ? [made.buffer] : []);
  } catch (error) {
    self.postMessage(
      error instanceof Refused
        ? { id, error: error.code }
        : { id, broken: String(error) },
    );
  }
}

self.onmessage = ({ data }) => {
  if (data.call === 'load') {
    ready = load(data.module);
    // Whoever asks for something hears of it.
    ready.catch(() => {});
  } else {
    // Every call waits for the same promise and then runs to its end, so they
    // are served in the order they came.
    serve(data);
  }
};
