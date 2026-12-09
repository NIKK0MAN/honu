#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <winrt/Windows.Media.h>

#include <deque>
#include <memory>
#include <mutex>
#include <string>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Honu's own calls (lib/core/desktop_bridge.dart): fullscreen, and the
  // music in Windows' media controls (SMTC) with the media keys.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> desktop_;
  void ToggleFullScreen();
  bool fullscreen_ = false;
  LONG windowed_style_ = 0;
  RECT windowed_rect_{};

  void SetUpMediaControls();
  void ShowNowPlaying(const flutter::EncodableMap* song);
  winrt::Windows::Media::SystemMediaTransportControls media_{nullptr};

  // Media buttons arrive on another thread: queued, then sent to Dart from
  // the window's own thread (kCommandMessage).
  void Queue(std::string name, int64_t position_ms = -1);
  std::mutex commands_lock_;
  std::deque<std::pair<std::string, int64_t>> commands_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
