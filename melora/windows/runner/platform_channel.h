#ifndef RUNNER_PLATFORM_CHANNEL_H_
#define RUNNER_PLATFORM_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <cstdint>
#include <memory>
#include <string>
#include <vector>

#include "camera.h"
#include "win32_window.h"

// Answers the `melora/platform` channel: opening links, choosing and dropping files,
// encrypting the Google sign-in for this Windows user, and matching the title
// bar to the app. The Dart side is lib/platform/bridge.dart.
class PlatformChannel {
 public:
  PlatformChannel(flutter::BinaryMessenger* messenger, Win32Window* host);

  // Marks a WM_COPYDATA message that carries the path of a file.
  static constexpr ULONG_PTR kFileMessage = 0x4d4c5241;

  // Takes files dropped on the window or sent by a second copy of the app.
  // Returns whether the message was one of those.
  bool HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

  // Passes a file on to the app, now or once it listens.
  void HandOverFile(const std::wstring& path);

 private:
  using Call = flutter::MethodCall<flutter::EncodableValue>;
  using Result = flutter::MethodResult<flutter::EncodableValue>;

  void Handle(const Call& call, std::unique_ptr<Result> result);

  Win32Window* host_;
  HWND window_;
  bool ready_ = false;
  Camera camera_;
  std::vector<std::wstring> waiting_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  // The sound being played. Windows reads it while playing, so it has to stay.
  std::vector<uint8_t> sound_;
};

#endif  // RUNNER_PLATFORM_CHANNEL_H_
