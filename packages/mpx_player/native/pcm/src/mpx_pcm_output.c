#include "mpx_pcm_output.h"

#include <AudioToolbox/AudioToolbox.h>
#include <TargetConditionals.h>
#include <ctype.h>
#include <dispatch/dispatch.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include "mpx_pcm.h"

#if TARGET_OS_OSX
#include <CoreAudio/CoreAudio.h>
#else
#include <objc/message.h>
#include <objc/runtime.h>
#endif

#define SILENT_FRAMES (MPX_PCM_RATE / 100)
#define SILENT_NS (10 * 1000 * 1000)
// What a device may ask for at once: iOS does with its screen off.
#define MOST_FRAMES 4096

struct mpx_pcm_output {
  int64_t id;
  // The open one before it.
  mpx_pcm_output* next;
  int32_t kind;
  mpx_pcm_taker taker;

  // The system's.
  AudioUnit unit;
  // From the time the system says a frame goes to the device until it is out.
  int64_t latency;
#if TARGET_OS_OSX
  // Watched; none for the system's default one, which the unit follows.
  AudioDeviceID device;
#endif

  // The silent one.
  dispatch_queue_t queue;
  dispatch_source_t timer;
  int64_t began;
  int64_t blocks;
  int32_t is_broken;
};

// --- The open ones ---

// The system calls a listener on a thread of its own, and nothing says that it
// has returned once the listener is removed. So it is handed the output's id,
// not its address, and the output is looked up here, where closing it waits.
static pthread_mutex_t open_mutex = PTHREAD_MUTEX_INITIALIZER;
static mpx_pcm_output* open_outputs;
static int64_t last_id;

static void add_open(mpx_pcm_output* output) {
  pthread_mutex_lock(&open_mutex);
  output->id = ++last_id;
  output->next = open_outputs;
  open_outputs = output;
  pthread_mutex_unlock(&open_mutex);
}

static void remove_open(const mpx_pcm_output* output) {
  pthread_mutex_lock(&open_mutex);
  mpx_pcm_output** at = &open_outputs;
  while (*at != NULL && *at != output) at = &(*at)->next;
  if (*at != NULL) *at = output->next;
  pthread_mutex_unlock(&open_mutex);
}

#if TARGET_OS_OSX
static void tell_lost(int64_t id) {
  pthread_mutex_lock(&open_mutex);
  const mpx_pcm_output* output = open_outputs;
  while (output != NULL && output->id != id) output = output->next;
  if (output != NULL) output->taker.lost(output->taker.user, id);
  pthread_mutex_unlock(&open_mutex);
}
#endif

// --- The silent one ---

static void take_silently(mpx_pcm_output* output) {
  float out[SILENT_FRAMES * 2];
  // Late is not less: a device's clock does not wait either.
  while (output->began + output->blocks * SILENT_NS <= mpx_pcm_now()) {
    output->blocks++;
    output->taker.take(output->taker.user, out, SILENT_FRAMES,
                       output->began + output->blocks * SILENT_NS +
                           output->latency);
  }
}

static void start_silently(mpx_pcm_output* output) {
  if (output->timer != NULL) return;
  output->began = mpx_pcm_now();
  output->blocks = 0;
  output->timer =
      dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, output->queue);
  dispatch_source_set_timer(output->timer, DISPATCH_TIME_NOW, SILENT_NS, 0);
  dispatch_source_set_event_handler(output->timer, ^{
    take_silently(output);
  });
  dispatch_resume(output->timer);
}

static void stop_silently(mpx_pcm_output* output) {
  if (output->timer == NULL) return;
  dispatch_source_cancel(output->timer);
  // The block under way is over then.
  dispatch_sync(output->queue, ^{
                });
  dispatch_release(output->timer);
  output->timer = NULL;
}

// --- The system's ---

static int64_t to_ns(uint64_t host_time) {
  static mach_timebase_info_data_t base;
  if (base.denom == 0) mach_timebase_info(&base);
  return (int64_t)((unsigned __int128)host_time * base.numer / base.denom);
}

static OSStatus on_render(void* user, AudioUnitRenderActionFlags* flags,
                          const AudioTimeStamp* stamp, UInt32 bus,
                          UInt32 frames, AudioBufferList* data) {
  (void)flags;
  (void)bus;
  const mpx_pcm_output* output = (const mpx_pcm_output*)user;
  const int64_t at = stamp->mFlags & kAudioTimeStampHostTimeValid
                         ? to_ns(stamp->mHostTime)
                         : mpx_pcm_now();
  output->taker.take(output->taker.user, (float*)data->mBuffers[0].mData,
                     (int32_t)frames, at + output->latency);
  return noErr;
}

#if TARGET_OS_OSX

static const AudioObjectPropertyAddress kIsAlive = {
    kAudioDevicePropertyDeviceIsAlive, kAudioObjectPropertyScopeGlobal,
    kAudioObjectPropertyElementMain};

static UInt32 read_number(AudioObjectID object, AudioObjectPropertySelector what,
                          AudioObjectPropertyScope scope) {
  const AudioObjectPropertyAddress address = {what, scope,
                                              kAudioObjectPropertyElementMain};
  UInt32 value = 0;
  UInt32 size = sizeof(value);
  if (AudioObjectGetPropertyData(object, &address, 0, NULL, &size, &value) !=
      noErr) {
    return 0;
  }
  return value;
}

static OSStatus on_alive(AudioObjectID device, UInt32 count,
                         const AudioObjectPropertyAddress* addresses,
                         void* user) {
  (void)count;
  (void)addresses;
  if (read_number(device, kAudioDevicePropertyDeviceIsAlive,
                  kAudioObjectPropertyScopeGlobal) == 0) {
    tell_lost((int64_t)user);
  }
  return noErr;
}

static AudioDeviceID find_device_named(const char* id) {
  CFStringRef uid =
      CFStringCreateWithCString(NULL, id, kCFStringEncodingUTF8);
  if (uid == NULL) return kAudioObjectUnknown;
  const AudioObjectPropertyAddress address = {
      kAudioHardwarePropertyTranslateUIDToDevice,
      kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
  AudioDeviceID device = kAudioObjectUnknown;
  UInt32 size = sizeof(device);
  if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &address,
                                 sizeof(uid), &uid, &size, &device) != noErr) {
    device = kAudioObjectUnknown;
  }
  CFRelease(uid);
  return device;
}

// The core's sound device layer names a device by the bytes of the system's own
// id in hex. A host with that layer has only its names.
static AudioDeviceID find_device(const char* id) {
  const AudioDeviceID named = find_device_named(id);
  const size_t size = strlen(id) / 2;
  if (named != kAudioObjectUnknown || size == 0 || strlen(id) % 2 != 0) {
    return named;
  }
  char* own = (char*)calloc(size + 1, 1);
  if (own == NULL) return kAudioObjectUnknown;
  AudioDeviceID device = kAudioObjectUnknown;
  int32_t is_hex = 1;
  for (size_t i = 0; i < size * 2 && is_hex; i++) {
    const int digit = digittoint(id[i]);
    is_hex = isxdigit(id[i]) != 0;
    own[i / 2] = (char)((unsigned char)own[i / 2] << 4 | digit);
  }
  if (is_hex) device = find_device_named(own);
  free(own);
  return device;
}

static int64_t read_latency(AudioUnit unit) {
  AudioDeviceID device = kAudioObjectUnknown;
  UInt32 size = sizeof(device);
  if (AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice,
                           kAudioUnitScope_Global, 0, &device,
                           &size) != noErr) {
    return 0;
  }
  UInt32 frames = read_number(device, kAudioDevicePropertyLatency,
                              kAudioObjectPropertyScopeOutput);
  const AudioObjectPropertyAddress streams = {kAudioDevicePropertyStreams,
                                              kAudioObjectPropertyScopeOutput,
                                              kAudioObjectPropertyElementMain};
  AudioStreamID stream = kAudioObjectUnknown;
  size = sizeof(stream);
  // Room for the first alone, which is what it gives then.
  if (AudioObjectGetPropertyData(device, &streams, 0, NULL, &size, &stream) ==
      noErr) {
    frames += read_number(stream, kAudioStreamPropertyLatency,
                          kAudioObjectPropertyScopeGlobal);
  }
  const AudioObjectPropertyAddress rates = {
      kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal,
      kAudioObjectPropertyElementMain};
  Float64 rate = 0;
  size = sizeof(rate);
  if (AudioObjectGetPropertyData(device, &rates, 0, NULL, &size, &rate) !=
          noErr ||
      rate <= 0) {
    return 0;
  }
  return (int64_t)(frames * 1e9 / rate);
}

#else

// The session is read here, never set: that is the sound arbiter's.
static int64_t read_latency(AudioUnit unit) {
  (void)unit;
  const Class class = objc_getClass("AVAudioSession");
  if (class == NULL) return 0;
  const id session = ((id(*)(Class, SEL))objc_msgSend)(
      class, sel_registerName("sharedInstance"));
  const double seconds = ((double (*)(id, SEL))objc_msgSend)(
      session, sel_registerName("outputLatency"));
  return (int64_t)(seconds * 1e9);
}

#endif

static int32_t set_up(mpx_pcm_output* output, const char* id) {
  AudioComponentDescription what = {
      .componentType = kAudioUnitType_Output,
      .componentManufacturer = kAudioUnitManufacturer_Apple,
  };
#if TARGET_OS_OSX
  if (id != NULL) {
    output->device = find_device(id);
    if (output->device == kAudioObjectUnknown) return 0;
  }
  what.componentSubType = id != NULL ? kAudioUnitSubType_HALOutput
                                     : kAudioUnitSubType_DefaultOutput;
#else
  (void)id;
  what.componentSubType = kAudioUnitSubType_RemoteIO;
#endif
  const AudioComponent component = AudioComponentFindNext(NULL, &what);
  if (component == NULL ||
      AudioComponentInstanceNew(component, &output->unit) != noErr) {
    return 0;
  }
#if TARGET_OS_OSX
  if (id != NULL &&
      AudioUnitSetProperty(output->unit, kAudioOutputUnitProperty_CurrentDevice,
                           kAudioUnitScope_Global, 0, &output->device,
                           sizeof(output->device)) != noErr) {
    return 0;
  }
#endif
  const AudioStreamBasicDescription format = {
      .mSampleRate = MPX_PCM_RATE,
      .mFormatID = kAudioFormatLinearPCM,
      .mFormatFlags = kAudioFormatFlagsNativeFloatPacked,
      .mBytesPerPacket = 2 * sizeof(float),
      .mFramesPerPacket = 1,
      .mBytesPerFrame = 2 * sizeof(float),
      .mChannelsPerFrame = 2,
      .mBitsPerChannel = 8 * sizeof(float),
  };
  const AURenderCallbackStruct render = {on_render, output};
  const UInt32 most = MOST_FRAMES;
  if (AudioUnitSetProperty(output->unit, kAudioUnitProperty_StreamFormat,
                           kAudioUnitScope_Input, 0, &format,
                           sizeof(format)) != noErr ||
      AudioUnitSetProperty(output->unit, kAudioUnitProperty_SetRenderCallback,
                           kAudioUnitScope_Input, 0, &render,
                           sizeof(render)) != noErr ||
      AudioUnitSetProperty(output->unit,
                           kAudioUnitProperty_MaximumFramesPerSlice,
                           kAudioUnitScope_Global, 0, &most,
                           sizeof(most)) != noErr ||
      AudioUnitInitialize(output->unit) != noErr) {
    return 0;
  }
#if TARGET_OS_OSX
  if (id != NULL) {
    AudioObjectAddPropertyListener(output->device, &kIsAlive, on_alive,
                                   (void*)output->id);
  }
#endif
  return 1;
}

// --- Either ---

mpx_pcm_output* mpx_pcm_output_open(int32_t kind, const char* id,
                                    int64_t latency,
                                    const mpx_pcm_taker* taker) {
  mpx_pcm_output* output = (mpx_pcm_output*)calloc(1, sizeof(mpx_pcm_output));
  if (output == NULL) return NULL;
  output->kind = kind;
  output->taker = *taker;
  add_open(output);
  if (kind == MPX_PCM_OUTPUT_SILENT) {
    output->latency = latency;
    output->queue = dispatch_queue_create("dev.mpx.pcm.silent", NULL);
  } else if (!set_up(output, id)) {
    mpx_pcm_output_close(output);
    return NULL;
  }
  return output;
}

int64_t mpx_pcm_output_id(const mpx_pcm_output* output) { return output->id; }

int32_t mpx_pcm_output_is_running(mpx_pcm_output* output) {
  if (output->kind == MPX_PCM_OUTPUT_SILENT) return output->timer != NULL;
  UInt32 runs = 0;
  UInt32 size = sizeof(runs);
  AudioUnitGetProperty(output->unit, kAudioOutputUnitProperty_IsRunning,
                       kAudioUnitScope_Global, 0, &runs, &size);
  return runs != 0;
}

int32_t mpx_pcm_output_start(mpx_pcm_output* output) {
  if (mpx_pcm_output_is_running(output)) return 1;
  if (output->kind == MPX_PCM_OUTPUT_SILENT) {
    if (output->is_broken) return 0;
    start_silently(output);
    return 1;
  }
  // Read each time: another device may be the default one by now.
  output->latency = read_latency(output->unit);
  return AudioOutputUnitStart(output->unit) == noErr;
}

void mpx_pcm_output_stop(mpx_pcm_output* output) {
  if (output->kind == MPX_PCM_OUTPUT_SILENT) {
    stop_silently(output);
  } else if (output->unit != NULL) {
    AudioOutputUnitStop(output->unit);
  }
}

void mpx_pcm_output_break(mpx_pcm_output* output) {
  mpx_pcm_output_stop(output);
  output->is_broken = 1;
}

void mpx_pcm_output_close(mpx_pcm_output* output) {
  remove_open(output);
  mpx_pcm_output_stop(output);
  if (output->queue != NULL) dispatch_release(output->queue);
#if TARGET_OS_OSX
  if (output->device != kAudioObjectUnknown) {
    AudioObjectRemovePropertyListener(output->device, &kIsAlive, on_alive,
                                      (void*)output->id);
  }
#endif
  if (output->unit != NULL) {
    AudioUnitUninitialize(output->unit);
    AudioComponentInstanceDispose(output->unit);
  }
  free(output);
}
