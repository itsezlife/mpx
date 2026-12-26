#include "mpx_now_playing.h"

#define NOMINMAX
#include <windows.h>
// Before the WinRT headers: they take COM's interfaces from it.
#include <unknwn.h>

#include <shcore.h>
#include <shlwapi.h>
#include <systemmediatransportcontrolsinterop.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.h>
#include <winrt/Windows.Storage.Streams.h>

#include <algorithm>
#include <chrono>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <utility>
#include <vector>

namespace {

namespace media = winrt::Windows::Media;
namespace streams = winrt::Windows::Storage::Streams;
using winrt::Windows::Foundation::TimeSpan;
using winrt::Windows::Foundation::Uri;

constexpr wchar_t kWindowClass[] = L"dev.mpx.now_playing";
constexpr wchar_t kWakeReason[] = L"Playing";
constexpr UINT kShow = WM_APP;
constexpr UINT kClose = WM_APP + 1;

// --- Messages ---

// `Dart_CObject` of Dart's dart_native_api.h, as far as it is used here. Its
// layout is part of Dart's stable native interface.
struct DartMessage {
  int32_t type;
  union {
    int64_t as_int64;
    // As large as the largest one there.
    void* room[5];
  } value;
};
constexpr int32_t kDartInt64 = 3;

// --- What is shown ---

struct Cover {
  int32_t kind = MPX_NOW_PLAYING_COVER_NONE;
  std::vector<uint8_t> bytes;
  std::wstring address;
};

struct State {
  std::wstring title;
  std::wstring performer;
  std::wstring album;
  int64_t position = 0;
  int64_t duration = 0;
  double speed = 1;
  bool is_shown = false;
  bool is_playing = false;
  int32_t controls = 0;
  int32_t repeat = 0;
  bool is_shuffled = false;
  int32_t wakes = 0;
};

std::wstring TextOf(const uint16_t* text) {
  return text ? reinterpret_cast<const wchar_t*>(text) : L"";
}

TimeSpan TimeOf(int64_t microseconds) {
  return std::chrono::microseconds(microseconds);
}

// Each part of an entry is shown for itself: what a system lacks or refuses
// leaves the others.
template <typename Part>
void Try(Part&& part) {
  try {
    part();
  } catch (...) {
  }
}

// --- What keeps awake ---

class PowerRequest {
 public:
  explicit PowerRequest(POWER_REQUEST_TYPE type) : type_(type) {}
  ~PowerRequest() { Set(false); }

  void Set(bool is_on) {
    if (is_on == (handle_ != nullptr)) return;
    if (!is_on) {
      PowerClearRequest(handle_, type_);
      CloseHandle(std::exchange(handle_, nullptr));
      return;
    }
    REASON_CONTEXT reason = {};
    reason.Version = POWER_REQUEST_CONTEXT_VERSION;
    reason.Flags = POWER_REQUEST_CONTEXT_SIMPLE_STRING;
    reason.Reason.SimpleReasonString = const_cast<wchar_t*>(kWakeReason);
    const HANDLE handle = PowerCreateRequest(&reason);
    if (handle == INVALID_HANDLE_VALUE) return;
    if (PowerSetRequest(handle, type_)) {
      handle_ = handle;
    } else {
      CloseHandle(handle);
    }
  }

 private:
  const POWER_REQUEST_TYPE type_;
  HANDLE handle_ = nullptr;
};

// --- The entry ---

class Entry : public std::enable_shared_from_this<Entry> {
 public:
  Entry(mpx_now_playing_post_fn post, int64_t port) : post_(post), port_(port) {}

  // The thread holds the entry for as long as it runs.
  void Start() {
    std::thread([self = shared_from_this()] { self->Run(); }).detach();
  }

  void Show(const mpx_now_playing_state& state) {
    State next;
    next.title = TextOf(state.title);
    next.performer = TextOf(state.performer);
    next.album = TextOf(state.album);
    next.position = state.position;
    next.duration = state.duration;
    next.speed = state.speed;
    next.is_shown = state.is_shown != 0;
    next.is_playing = state.is_playing != 0;
    next.controls = state.controls;
    next.repeat = state.repeat;
    next.is_shuffled = state.is_shuffled != 0;
    next.wakes = state.wakes;
    std::optional<Cover> cover;
    if (state.cover_kind != MPX_NOW_PLAYING_COVER_KEPT) {
      cover.emplace();
      cover->kind = state.cover_kind;
      cover->address = TextOf(state.cover_address);
      if (state.cover) {
        cover->bytes.assign(state.cover, state.cover + state.cover_length);
      }
    }
    const std::lock_guard guard(lock_);
    state_ = std::move(next);
    if (cover) cover_ = std::move(cover);
    // Before there is a window its thread looks by itself.
    if (window_) PostMessageW(window_, kShow, 0, 0);
  }

  void Close() {
    const std::lock_guard guard(lock_);
    is_closed_ = true;
    if (window_) PostMessageW(window_, kClose, 0, 0);
  }

 private:
  // --- Its thread ---

  void Run() {
    Try([] { winrt::init_apartment(); });
    const HWND window = CreateHiddenWindow();
    const bool is_wanted = [&] {
      const std::lock_guard guard(lock_);
      if (is_closed_) return false;
      window_ = window;
      return window != nullptr;
    }();
    if (is_wanted) {
      Try([&] { Open(window); });
      Apply();
      MSG message;
      while (GetMessageW(&message, nullptr, 0, 0) > 0) {
        DispatchMessageW(&message);
      }
      Leave();
    }
    if (window) DestroyWindow(window);
    winrt::uninit_apartment();
  }

  // The system activates it on a click on the entry, so it has to be one that
  // can be: neither a child nor one for messages only.
  HWND CreateHiddenWindow() {
    static const ATOM type = [] {
      WNDCLASSEXW description = {};
      description.cbSize = sizeof(description);
      description.lpfnWndProc = OnMessage;
      description.hInstance = GetModuleHandleW(nullptr);
      description.lpszClassName = kWindowClass;
      return RegisterClassExW(&description);
    }();
    if (!type) return nullptr;
    return CreateWindowExW(WS_EX_TOOLWINDOW, kWindowClass, nullptr, WS_POPUP, 0,
                           0, 0, 0, nullptr, nullptr, GetModuleHandleW(nullptr),
                           this);
  }

  static LRESULT CALLBACK OnMessage(HWND window, UINT message, WPARAM wide,
                                    LPARAM longer) {
    if (message == WM_NCCREATE) {
      const auto* creation = reinterpret_cast<CREATESTRUCTW*>(longer);
      SetWindowLongPtrW(window, GWLP_USERDATA,
                        reinterpret_cast<LONG_PTR>(creation->lpCreateParams));
    }
    auto* self =
        reinterpret_cast<Entry*>(GetWindowLongPtrW(window, GWLP_USERDATA));
    switch (message) {
      case kShow:
        self->Apply();
        return 0;
      case kClose:
        PostQuitMessage(0);
        return 0;
      case WM_NCACTIVATE:
        if (wide) self->Post(MPX_NOW_PLAYING_HEARD_OPEN);
        break;
    }
    return DefWindowProcW(window, message, wide, longer);
  }

  void Open(HWND window) {
    const auto interop =
        winrt::get_activation_factory<media::SystemMediaTransportControls,
                                      ISystemMediaTransportControlsInterop>();
    winrt::check_hresult(interop->GetForWindow(
        window, winrt::guid_of<media::ISystemMediaTransportControls>(),
        winrt::put_abi(controls_)));
    controls_.IsEnabled(false);
    controls_.ButtonPressed([weak = weak_from_this()](auto&&, auto&& press) {
      const auto self = weak.lock();
      if (!self) return;
      using Button = media::SystemMediaTransportControlsButton;
      switch (press.Button()) {
        case Button::Play:
          return self->Post(MPX_NOW_PLAYING_HEARD_PLAY);
        case Button::Pause:
          return self->Post(MPX_NOW_PLAYING_HEARD_PAUSE);
        case Button::Stop:
          return self->Post(MPX_NOW_PLAYING_HEARD_STOP);
        case Button::Previous:
          return self->Post(MPX_NOW_PLAYING_HEARD_PREVIOUS);
        case Button::Next:
          return self->Post(MPX_NOW_PLAYING_HEARD_NEXT);
        default:
          return;
      }
    });
  }

  void Leave() {
    app_.Set(false);
    screen_.Set(false);
    if (!controls_) return;
    Try([&] { Clear(); });
    controls_ = nullptr;
  }

  // Presses come on threads of the system.
  void Post(int32_t what, int64_t value = 0) {
    const std::lock_guard guard(lock_);
    if (is_closed_) return;
    DartMessage message = {};
    message.type = kDartInt64;
    message.value.as_int64 = value * 16 + what;
    post_(port_, &message);
  }

  void Apply() {
    State state;
    std::optional<Cover> cover;
    {
      const std::lock_guard guard(lock_);
      state = state_;
      cover = std::exchange(cover_, std::nullopt);
    }
    app_.Set(state.wakes & MPX_NOW_PLAYING_WAKES_APP);
    screen_.Set(state.wakes & MPX_NOW_PLAYING_WAKES_SCREEN);
    if (!controls_) return;
    if (cover) {
      picture_ = nullptr;
      Try([&] { picture_ = PictureOf(*cover); });
    }
    if (!state.is_shown) return Try([&] { Clear(); });
    Try([&] { ShowButtons(state); });
    Try([&] { ShowTexts(state); });
    Try([&] { ShowTime(state); });
    Try([&] {
      controls_.PlaybackStatus(state.is_playing
                                   ? media::MediaPlaybackStatus::Playing
                                   : media::MediaPlaybackStatus::Paused);
    });
  }

  void Clear() {
    Offer(0);
    controls_.PlaybackStatus(media::MediaPlaybackStatus::Closed);
    controls_.DisplayUpdater().ClearAll();
    controls_.DisplayUpdater().Update();
    controls_.IsEnabled(false);
  }

  void ShowButtons(const State& state) {
    controls_.IsEnabled(true);
    const auto has = [&](int32_t control) {
      return (state.controls & control) != 0;
    };
    controls_.IsPlayEnabled(has(MPX_NOW_PLAYING_PLAY_PAUSE));
    controls_.IsPauseEnabled(has(MPX_NOW_PLAYING_PLAY_PAUSE));
    controls_.IsStopEnabled(has(MPX_NOW_PLAYING_STOP));
    controls_.IsPreviousEnabled(has(MPX_NOW_PLAYING_PREVIOUS));
    controls_.IsNextEnabled(has(MPX_NOW_PLAYING_NEXT));
    Offer(state.controls);
    using Repeat = media::MediaPlaybackAutoRepeatMode;
    controls_.AutoRepeatMode(state.repeat == 1   ? Repeat::Track
                             : state.repeat == 2 ? Repeat::List
                                                 : Repeat::None);
    controls_.ShuffleEnabled(state.is_shuffled);
    controls_.PlaybackRate(state.speed);
  }

  // The system offers these where somebody listens for them.
  void Offer(int32_t offered) {
    const auto weak = weak_from_this();
    Listen(
        offered & MPX_NOW_PLAYING_SEEK, seek_,
        [&] {
          return controls_.PlaybackPositionChangeRequested(
              [weak](auto&&, auto&& press) {
                if (const auto self = weak.lock()) {
                  self->Post(
                      MPX_NOW_PLAYING_HEARD_SEEK,
                      std::chrono::duration_cast<std::chrono::microseconds>(
                          press.RequestedPlaybackPosition())
                          .count());
                }
              });
        },
        [&](auto token) { controls_.PlaybackPositionChangeRequested(token); });
    Listen(
        offered & MPX_NOW_PLAYING_REPEAT, repeat_,
        [&] {
          return controls_.AutoRepeatModeChangeRequested(
              [weak](auto&&, auto&& press) {
                if (const auto self = weak.lock()) {
                  using Repeat = media::MediaPlaybackAutoRepeatMode;
                  const auto repeat = press.RequestedAutoRepeatMode();
                  self->Post(MPX_NOW_PLAYING_HEARD_REPEAT,
                             repeat == Repeat::Track  ? 1
                             : repeat == Repeat::List ? 2
                                                      : 0);
                }
              });
        },
        [&](auto token) { controls_.AutoRepeatModeChangeRequested(token); });
    Listen(
        offered & MPX_NOW_PLAYING_SHUFFLE, shuffle_,
        [&] {
          return controls_.ShuffleEnabledChangeRequested(
              [weak](auto&&, auto&& press) {
                if (const auto self = weak.lock()) {
                  self->Post(MPX_NOW_PLAYING_HEARD_SHUFFLE,
                             press.RequestedShuffleEnabled() ? 1 : 0);
                }
              });
        },
        [&](auto token) { controls_.ShuffleEnabledChangeRequested(token); });
    Listen(
        offered & MPX_NOW_PLAYING_SPEED, speed_,
        [&] {
          return controls_.PlaybackRateChangeRequested(
              [weak](auto&&, auto&& press) {
                if (const auto self = weak.lock()) {
                  self->Post(MPX_NOW_PLAYING_HEARD_SPEED,
                             static_cast<int64_t>(
                                 press.RequestedPlaybackRate() * 1e6 + .5));
                }
              });
        },
        [&](auto token) { controls_.PlaybackRateChangeRequested(token); });
  }

  template <typename Add, typename Remove>
  static void Listen(bool is_offered, std::optional<winrt::event_token>& token,
                     Add&& add, Remove&& remove) {
    if (is_offered == token.has_value()) return;
    if (is_offered) {
      token = add();
    } else {
      remove(*std::exchange(token, std::nullopt));
    }
  }

  void ShowTexts(const State& state) {
    const auto updater = controls_.DisplayUpdater();
    updater.Type(media::MediaPlaybackType::Music);
    const auto texts = updater.MusicProperties();
    texts.Title(state.title);
    texts.Artist(state.performer);
    texts.AlbumTitle(state.album);
    updater.Thumbnail(picture_);
    updater.Update();
  }

  void ShowTime(const State& state) {
    media::SystemMediaTransportControlsTimelineProperties time;
    const auto position = std::max<int64_t>(state.position, 0);
    const auto end = std::max(state.duration, position);
    time.StartTime(TimeOf(0));
    time.MinSeekTime(TimeOf(0));
    time.EndTime(TimeOf(end));
    time.MaxSeekTime(TimeOf(end));
    time.Position(TimeOf(position));
    controls_.UpdateTimelineProperties(time);
  }

  static streams::RandomAccessStreamReference PictureOf(const Cover& cover) {
    streams::IRandomAccessStream stream{nullptr};
    switch (cover.kind) {
      case MPX_NOW_PLAYING_COVER_BYTES: {
        winrt::com_ptr<IStream> memory;
        memory.attach(SHCreateMemStream(
            cover.bytes.data(), static_cast<UINT>(cover.bytes.size())));
        winrt::check_pointer(memory.get());
        winrt::check_hresult(CreateRandomAccessStreamOverStream(
            memory.get(), BSOS_DEFAULT,
            winrt::guid_of<streams::IRandomAccessStream>(),
            winrt::put_abi(stream)));
        break;
      }
      case MPX_NOW_PLAYING_COVER_FILE:
        winrt::check_hresult(CreateRandomAccessStreamOnFile(
            cover.address.c_str(), 0 /* to read */,
            winrt::guid_of<streams::IRandomAccessStream>(),
            winrt::put_abi(stream)));
        break;
      case MPX_NOW_PLAYING_COVER_URI:
        return streams::RandomAccessStreamReference::CreateFromUri(
            Uri(cover.address));
      default:
        return nullptr;
    }
    return streams::RandomAccessStreamReference::CreateFromStream(stream);
  }

  const mpx_now_playing_post_fn post_;
  const int64_t port_;

  // Over what other threads touch.
  std::mutex lock_;
  State state_;
  std::optional<Cover> cover_;
  HWND window_ = nullptr;
  bool is_closed_ = false;

  // The thread's own.
  media::SystemMediaTransportControls controls_{nullptr};
  streams::RandomAccessStreamReference picture_{nullptr};
  std::optional<winrt::event_token> seek_;
  std::optional<winrt::event_token> repeat_;
  std::optional<winrt::event_token> shuffle_;
  std::optional<winrt::event_token> speed_;
  PowerRequest app_{PowerRequestExecutionRequired};
  PowerRequest screen_{PowerRequestDisplayRequired};
};

}  // namespace

struct mpx_now_playing {
  std::shared_ptr<Entry> entry;
};

mpx_now_playing* mpx_now_playing_open(mpx_now_playing_post_fn post,
                                      int64_t port) {
  try {
    auto entry = std::make_shared<Entry>(post, port);
    entry->Start();
    return new mpx_now_playing{std::move(entry)};
  } catch (...) {
    return nullptr;
  }
}

void mpx_now_playing_show(mpx_now_playing* entry,
                          const mpx_now_playing_state* state) {
  // It has no memory for it: the one before stays.
  Try([&] { entry->entry->Show(*state); });
}

void mpx_now_playing_close(void* entry) {
  auto* closed = static_cast<mpx_now_playing*>(entry);
  closed->entry->Close();
  delete closed;
}
