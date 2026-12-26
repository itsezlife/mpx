// The microphone of a page, on the browser's audio thread:
// `lib/src/voice/web_capture_hand_js.dart` puts it behind the device.
//
// It posts blocks of one channel at 48000 samples a second, each -1 to 1. Any
// message to it means stop: it posts what is left, then null, and ends.
'use strict';

const RATE = 48000;

/** 20 ms: seldom enough for the page, often enough for a level that moves. */
const BLOCK = 960;

class MpxCapture extends AudioWorkletProcessor {
  constructor() {
    super();
    this.block = new Float32Array(BLOCK);
    this.length = 0;
    this.stopped = false;
    // For a context that would not run at RATE: how far apart two samples are
    // in what comes in, where the next one is, and the last one before.
    this.step = sampleRate / RATE;
    this.at = 0;
    this.before = 0;
    this.port.onmessage = () => {
      if (this.stopped) return;
      this.stopped = true;
      this.post();
      this.port.postMessage(null);
    };
  }

  add(sample) {
    this.block[this.length++] = Math.max(-1, Math.min(1, sample));
    if (this.length === BLOCK) this.post();
  }

  post() {
    if (this.length === 0) return;
    const block = this.block.slice(0, this.length);
    this.length = 0;
    this.port.postMessage(block, [block.buffer]);
  }

  process([[samples]]) {
    if (this.stopped) return false;
    // None while the device starts.
    if (!samples) return true;
    if (this.step === 1) {
      for (const sample of samples) this.add(sample);
      return true;
    }
    // Between `before` (at 0) and the samples (from 1 on).
    for (; this.at < samples.length; this.at += this.step) {
      const left = Math.floor(this.at);
      const from = left === 0 ? this.before : samples[left - 1];
      this.add(from + (samples[left] - from) * (this.at - left));
    }
    this.at -= samples.length;
    this.before = samples[samples.length - 1];
    return true;
  }
}

registerProcessor('mpx-capture', MpxCapture);
