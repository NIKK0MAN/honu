#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <systemmediatransportcontrolsinterop.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Storage.Streams.h>

#include <chrono>
#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {

using winrt::Windows::Media::MediaPlaybackStatus;
using winrt::Windows::Media::MediaPlaybackType;
using winrt::Windows::Media::PlaybackPositionChangeRequestedEventArgs;
using winrt::Windows::Media::SystemMediaTransportControls;
using winrt::Windows::Media::SystemMediaTransportControlsButton;
using winrt::Windows::Media::SystemMediaTransportControlsButtonPressedEventArgs;
using winrt::Windows::Media::SystemMediaTransportControlsTimelineProperties;

// A media button was queued (see FlutterWindow::Queue).
constexpr UINT kCommandMessage = WM_APP + 1;

const flutter::EncodableValue* Find(const flutter::EncodableMap& map,
                                    const char* key) {
  auto it = map.find(flutter::EncodableValue(key));
  return it == map.end() ? nullptr : &it->second;
}

std::string Text(const flutter::EncodableMap& map, const char* key) {
  auto value = Find(map, key);
  if (value == nullptr) return "";
  auto text = std::get_if<std::string>(value);
  return text == nullptr ? "" : *text;
}

int64_t Millis(const flutter::EncodableMap& map, const char* key) {
  auto value = Find(map, key);
  if (value == nullptr) return 0;
  if (auto d = std::get_if<double>(value)) return static_cast<int64_t>(*d);
  if (auto i = std::get_if<int32_t>(value)) return *i;
  if (auto l = std::get_if<int64_t>(value)) return *l;
  return 0;
}

bool Flag(const flutter::EncodableMap& map, const char* key) {
  auto value = Find(map, key);
  auto flag = value == nullptr ? nullptr : std::get_if<bool>(value);
  return flag != nullptr && *flag;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  desktop_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "honu/desktop",
      &flutter::StandardMethodCodec::GetInstance());
  desktop_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "toggleFullScreen") {
          ToggleFullScreen();
        } else if (call.method_name() == "reduceMotion") {
          // Settings > Accessibility > Visual effects > Animation effects.
          BOOL animations = TRUE;
          SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &animations, 0);
          result->Success(flutter::EncodableValue(!animations));
          return;
        } else if (call.method_name() == "nowPlaying") {
          ShowNowPlaying(
              std::get_if<flutter::EncodableMap>(call.arguments()));
        } else {
          result->NotImplemented();
          return;
        }
        result->Success();
      });
  SetUpMediaControls();

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  media_ = nullptr;
  desktop_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case kCommandMessage: {
      std::deque<std::pair<std::string, int64_t>> commands;
      {
        std::lock_guard<std::mutex> lock(commands_lock_);
        commands.swap(commands_);
      }
      for (auto& [name, position] : commands) {
        if (!desktop_) break;
        flutter::EncodableMap args{
            {flutter::EncodableValue("name"), flutter::EncodableValue(name)}};
        if (position >= 0) {
          args[flutter::EncodableValue("position")] =
              flutter::EncodableValue(static_cast<double>(position));
        }
        desktop_->InvokeMethod(
            "command",
            std::make_unique<flutter::EncodableValue>(std::move(args)));
      }
      return 0;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

// F: the window fills its screen without its frame, and back.
void FlutterWindow::ToggleFullScreen() {
  HWND window = GetHandle();
  if (!fullscreen_) {
    windowed_style_ = GetWindowLong(window, GWL_STYLE);
    GetWindowRect(window, &windowed_rect_);
    MONITORINFO monitor{sizeof(monitor)};
    GetMonitorInfo(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST),
                   &monitor);
    SetWindowLong(window, GWL_STYLE, windowed_style_ & ~WS_OVERLAPPEDWINDOW);
    const RECT& r = monitor.rcMonitor;
    SetWindowPos(window, HWND_TOP, r.left, r.top, r.right - r.left,
                 r.bottom - r.top, SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  } else {
    SetWindowLong(window, GWL_STYLE, windowed_style_);
    const RECT& r = windowed_rect_;
    SetWindowPos(window, nullptr, r.left, r.top, r.right - r.left,
                 r.bottom - r.top,
                 SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  }
  fullscreen_ = !fullscreen_;
}

// Windows' media controls (the volume flyout, the lock screen) for this
// window, and the media keys through them.
void FlutterWindow::SetUpMediaControls() {
  try {
    auto interop = winrt::get_activation_factory<
        SystemMediaTransportControls, ISystemMediaTransportControlsInterop>();
    winrt::check_hresult(interop->GetForWindow(
        GetHandle(),
        winrt::guid_of<winrt::Windows::Media::ISystemMediaTransportControls>(),
        winrt::put_abi(media_)));
    media_.IsPlayEnabled(true);
    media_.IsPauseEnabled(true);
    media_.IsNextEnabled(true);
    media_.IsPreviousEnabled(true);
    media_.IsEnabled(false);  // until there's a song
    media_.ButtonPressed(
        [this](SystemMediaTransportControls const&,
               SystemMediaTransportControlsButtonPressedEventArgs const& args) {
          switch (args.Button()) {
            case SystemMediaTransportControlsButton::Play:
              Queue("play");
              break;
            case SystemMediaTransportControlsButton::Pause:
            case SystemMediaTransportControlsButton::Stop:
              Queue("pause");
              break;
            case SystemMediaTransportControlsButton::Next:
              Queue("next");
              break;
            case SystemMediaTransportControlsButton::Previous:
              Queue("previous");
              break;
            default:
              break;
          }
        });
    media_.PlaybackPositionChangeRequested(
        [this](SystemMediaTransportControls const&,
               PlaybackPositionChangeRequestedEventArgs const& args) {
          Queue("seek", std::chrono::duration_cast<std::chrono::milliseconds>(
                            args.RequestedPlaybackPosition())
                            .count());
        });
  } catch (...) {
    media_ = nullptr;  // no media controls; Honu itself is unaffected
  }
}

void FlutterWindow::Queue(std::string name, int64_t position_ms) {
  {
    std::lock_guard<std::mutex> lock(commands_lock_);
    commands_.emplace_back(std::move(name), position_ms);
  }
  PostMessage(GetHandle(), kCommandMessage, 0, 0);
}

// The song (title, artist, album, cover, place) or, null, nothing playing.
void FlutterWindow::ShowNowPlaying(const flutter::EncodableMap* song) {
  if (!media_) return;
  try {
    auto display = media_.DisplayUpdater();
    if (song == nullptr) {
      display.ClearAll();
      display.Update();
      media_.PlaybackStatus(MediaPlaybackStatus::Closed);
      media_.IsEnabled(false);
      return;
    }
    media_.IsEnabled(true);
    display.Type(MediaPlaybackType::Music);
    auto music = display.MusicProperties();
    music.Title(winrt::to_hstring(Text(*song, "title")));
    music.Artist(winrt::to_hstring(Text(*song, "artist")));
    music.AlbumTitle(winrt::to_hstring(Text(*song, "album")));
    auto art = Text(*song, "artUrl");
    display.Thumbnail(
        art.empty()
            ? nullptr
            : winrt::Windows::Storage::Streams::RandomAccessStreamReference::
                  CreateFromUri(winrt::Windows::Foundation::Uri(
                      winrt::to_hstring(art))));
    display.Update();

    SystemMediaTransportControlsTimelineProperties timeline;
    const std::chrono::milliseconds length(Millis(*song, "duration"));
    timeline.StartTime(std::chrono::milliseconds(0));
    timeline.EndTime(length);
    timeline.MinSeekTime(std::chrono::milliseconds(0));
    timeline.MaxSeekTime(length);
    timeline.Position(std::chrono::milliseconds(Millis(*song, "position")));
    media_.UpdateTimelineProperties(timeline);
    media_.PlaybackStatus(Flag(*song, "playing") ? MediaPlaybackStatus::Playing
                                                 : MediaPlaybackStatus::Paused);
  } catch (...) {
    // A bad cover address or the like: the controls keep what they had.
  }
}
