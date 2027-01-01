// The side of Windows: a source reader of Media Foundation.
//
// Its libraries are looked for at run time. An edition of Windows without the
// media features has none, and a library linked to them would not load there.

#define NOMINMAX
#include <windows.h>

#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <wrl/client.h>

#include <cstdint>
#include <new>
#include <string>
#include <vector>

#include "mpx_clip_source.h"

using Microsoft::WRL::ComPtr;

namespace {

struct MediaFoundation {
  decltype(&MFStartup) startup = nullptr;
  decltype(&MFShutdown) shutdown = nullptr;
  decltype(&MFCreateFile) create_file = nullptr;
  decltype(&MFCreateMediaType) create_media_type = nullptr;
  decltype(&MFCreateSourceReaderFromByteStream) create_reader = nullptr;

  MediaFoundation() {
    const HMODULE platform =
        LoadLibraryExW(L"mfplat.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
    const HMODULE readers = LoadLibraryExW(L"mfreadwrite.dll", nullptr,
                                           LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!platform || !readers) return;
    Find(platform, "MFStartup", startup);
    Find(platform, "MFShutdown", shutdown);
    Find(platform, "MFCreateFile", create_file);
    Find(platform, "MFCreateMediaType", create_media_type);
    Find(readers, "MFCreateSourceReaderFromByteStream", create_reader);
  }

  bool IsThere() const {
    return startup && shutdown && create_file && create_media_type &&
           create_reader;
  }

  static const MediaFoundation& Get() {
    static const MediaFoundation found;
    return found;
  }

 private:
  template <typename Function>
  static void Find(HMODULE library, const char* name, Function& function) {
    function = reinterpret_cast<Function>(
        reinterpret_cast<void*>(GetProcAddress(library, name)));
  }
};

constexpr DWORD kMostTracks = 64;

std::wstring Wide(const char* text) {
  const int length = MultiByteToWideChar(CP_UTF8, 0, text, -1, nullptr, 0);
  if (length <= 1) return {};
  std::wstring wide(static_cast<size_t>(length), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text, -1, wide.data(), length);
  wide.pop_back();
  return wide;
}

int32_t ErrorOf(HRESULT result) {
  switch (result) {
    case MF_E_TOPO_CODEC_NOT_FOUND:
    case MF_E_INVALIDMEDIATYPE:
      return MPX_CLIP_SOUND_UNSUPPORTED;
    default:
      return MPX_CLIP_SOUND_UNREADABLE;
  }
}

}  // namespace

struct mpx_clip_source {
  // The calls come from threads that never entered COM: for as long as one
  // apartment for all is kept, they are in it.
  CO_MTA_USAGE_COOKIE apartment = nullptr;
  bool is_started = false;
  ComPtr<IMFByteStream> file;
  ComPtr<IMFSourceReader> reader;
  DWORD stream = 0;
  std::vector<float> samples;
  int32_t sample_rate = 0;
  int32_t channels = 0;

  ~mpx_clip_source() {
    reader.Reset();
    if (file) file->Close();
    file.Reset();
    if (is_started) MediaFoundation::Get().shutdown();
    if (apartment) CoDecrementMTAUsage(apartment);
  }

  HRESULT ReadShape() {
    ComPtr<IMFMediaType> type;
    HRESULT result = reader->GetCurrentMediaType(stream, &type);
    if (FAILED(result)) return result;
    UINT32 rate = 0;
    UINT32 count = 0;
    result = type->GetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, &rate);
    if (SUCCEEDED(result)) {
      result = type->GetUINT32(MF_MT_AUDIO_NUM_CHANNELS, &count);
    }
    sample_rate = static_cast<int32_t>(rate);
    channels = static_cast<int32_t>(count);
    return result;
  }

  // Finds the first sound track: S_FALSE when there is none.
  HRESULT FindSound() {
    for (DWORD index = 0; index < kMostTracks; index++) {
      ComPtr<IMFMediaType> type;
      const HRESULT result = reader->GetNativeMediaType(index, 0, &type);
      if (result == MF_E_INVALIDSTREAMNUMBER) return S_FALSE;
      // A track of a kind it does not know.
      if (FAILED(result)) continue;
      GUID kind = {};
      if (SUCCEEDED(type->GetMajorType(&kind)) && kind == MFMediaType_Audio) {
        stream = index;
        return S_OK;
      }
    }
    return S_FALSE;
  }

  HRESULT Open(const std::wstring& path, std::wstring mime_type) {
    const MediaFoundation& media = MediaFoundation::Get();
    HRESULT result = CoIncrementMTAUsage(&apartment);
    if (FAILED(result)) return result;
    result = media.startup(MF_VERSION, MFSTARTUP_LITE);
    if (FAILED(result)) return result;
    is_started = true;
    result = media.create_file(MF_ACCESSMODE_READ, MF_OPENMODE_FAIL_IF_NOT_EXIST,
                               MF_FILEFLAGS_NONE, path.c_str(), &file);
    if (FAILED(result)) return result;
    // The name of a cache's file says nothing, so the type is told. QuickTime
    // has the same reader and no type of its own there.
    if (mime_type == L"video/quicktime") mime_type = L"video/mp4";
    ComPtr<IMFAttributes> about;
    if (SUCCEEDED(file.As(&about))) {
      about->SetString(MF_BYTESTREAM_CONTENT_TYPE, mime_type.c_str());
    }
    return media.create_reader(file.Get(), nullptr, &reader);
  }

  // Asks for floats, at the file's own rate and channels.
  HRESULT Choose() {
    reader->SetStreamSelection(
        static_cast<DWORD>(MF_SOURCE_READER_ALL_STREAMS), FALSE);
    HRESULT result = reader->SetStreamSelection(stream, TRUE);
    if (FAILED(result)) return result;
    ComPtr<IMFMediaType> type;
    result = MediaFoundation::Get().create_media_type(&type);
    if (FAILED(result)) return result;
    type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    type->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_Float);
    result = reader->SetCurrentMediaType(stream, nullptr, type.Get());
    return FAILED(result) ? result : ReadShape();
  }

  int64_t Duration() {
    PROPVARIANT value;
    PropVariantInit(&value);
    ULONGLONG ticks = 0;
    const HRESULT result = reader->GetPresentationAttribute(
        static_cast<DWORD>(MF_SOURCE_READER_MEDIASOURCE), MF_PD_DURATION,
        &value);
    if (SUCCEEDED(result) && value.vt == VT_UI8) ticks = value.uhVal.QuadPart;
    PropVariantClear(&value);
    return ticks > 0 ? static_cast<int64_t>(ticks / 10) : -1;
  }

  // S_FALSE at the end.
  HRESULT Next(mpx_clip_piece* piece) {
    while (true) {
      DWORD flags = 0;
      LONGLONG time = 0;
      ComPtr<IMFSample> sample;
      HRESULT result =
          reader->ReadSample(stream, 0, nullptr, &flags, &time, &sample);
      if (FAILED(result)) return result;
      if (flags & MF_SOURCE_READERF_ERROR) return E_FAIL;
      if (flags & MF_SOURCE_READERF_CURRENTMEDIATYPECHANGED) {
        result = ReadShape();
        if (FAILED(result)) return result;
      }
      if (sample && channels > 0) {
        ComPtr<IMFMediaBuffer> buffer;
        result = sample->ConvertToContiguousBuffer(&buffer);
        if (FAILED(result)) return result;
        BYTE* bytes = nullptr;
        DWORD length = 0;
        result = buffer->Lock(&bytes, nullptr, &length);
        if (FAILED(result)) return result;
        const size_t count =
            length / sizeof(float) / static_cast<size_t>(channels);
        const float* from = reinterpret_cast<const float*>(bytes);
        samples.assign(from, from + count * static_cast<size_t>(channels));
        buffer->Unlock();
        if (count > 0) {
          piece->samples = samples.data();
          piece->count = static_cast<int64_t>(count);
          piece->time = time / 10;
          piece->sample_rate = sample_rate;
          piece->channels = channels;
          return S_OK;
        }
      }
      if (flags & MF_SOURCE_READERF_ENDOFSTREAM) return S_FALSE;
    }
  }
};

int32_t mpx_clip_source_is_available(void) {
  return MediaFoundation::Get().IsThere() ? 1 : 0;
}

mpx_clip_source* mpx_clip_source_open(const char* path, const char* mime_type,
                                      mpx_clip_sound_info* info) {
  if (!mpx_clip_source_is_available()) {
    info->error = MPX_CLIP_SOUND_UNSUPPORTED;
    return nullptr;
  }
  mpx_clip_source* source = nullptr;
  HRESULT result = E_OUTOFMEMORY;
  try {
    source = new mpx_clip_source();
    result = source->Open(Wide(path), Wide(mime_type));
    info->error = MPX_CLIP_SOUND_UNREADABLE;
    if (SUCCEEDED(result)) {
      result = source->FindSound();
      if (result == S_FALSE) {
        info->error = MPX_CLIP_SOUND_NO_SOUND;
        delete source;
        return nullptr;
      }
      result = source->Choose();
      info->error = ErrorOf(result);
    }
    if (SUCCEEDED(result)) {
      info->error = 0;
      info->sample_rate = source->sample_rate;
      info->channels = source->channels;
      info->duration = source->Duration();
      return source;
    }
  } catch (const std::bad_alloc&) {
    info->error = MPX_CLIP_SOUND_UNREADABLE;
  }
  info->detail = static_cast<int32_t>(result);
  delete source;
  return nullptr;
}

int32_t mpx_clip_source_next(mpx_clip_source* source, mpx_clip_piece* piece,
                             int32_t* detail) {
  HRESULT result = E_OUTOFMEMORY;
  try {
    result = source->Next(piece);
  } catch (const std::bad_alloc&) {
  }
  if (result == S_OK) return 1;
  if (result == S_FALSE) return 0;
  *detail = static_cast<int32_t>(result);
  return MPX_CLIP_SOUND_UNREADABLE;
}

int32_t mpx_clip_source_is_trimmed(const mpx_clip_source*) { return 0; }

void mpx_clip_source_close(mpx_clip_source* source) { delete source; }
