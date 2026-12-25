#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <shellapi.h>

#include <string>

#include "flutter_window.h"
#include "utils.h"

namespace {

// A second copy would open the same library, so it hands over to the first.
// Debug builds may run side by side, to try syncing between two of them.
bool HandOverToRunningCopy(const std::wstring& file) {
#ifdef NDEBUG
  static const HANDLE mutex = ::CreateMutexW(nullptr, FALSE, L"Local\\MeloraIsRunning");
  if (mutex && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    if (const HWND window = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Melora")) {
      if (::IsIconic(window)) ::ShowWindow(window, SW_RESTORE);
      ::SetForegroundWindow(window);
      if (!file.empty()) {
        COPYDATASTRUCT data{PlatformChannel::kFileMessage, static_cast<DWORD>(file.size() * sizeof(wchar_t)),
                            const_cast<wchar_t*>(file.c_str())};
        ::SendMessageW(window, WM_COPYDATA, 0, reinterpret_cast<LPARAM>(&data));
      }
    }
    return true;
  }
#endif
  return false;
}

// The file Windows passes along for "Open with", if any.
std::wstring FileFromCommandLine() {
  int count = 0;
  wchar_t** arguments = ::CommandLineToArgvW(::GetCommandLineW(), &count);
  std::wstring file;
  for (int i = 1; arguments && i < count && file.empty(); i++) {
    const std::wstring argument = arguments[i];
    const DWORD kind = argument.rfind(L"--", 0) == 0 ? INVALID_FILE_ATTRIBUTES : ::GetFileAttributesW(argument.c_str());
    if (kind != INVALID_FILE_ATTRIBUTES && !(kind & FILE_ATTRIBUTE_DIRECTORY)) file = argument;
  }
  ::LocalFree(arguments);
  return file;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  const std::wstring file = FileFromCommandLine();
  if (HandOverToRunningCopy(file)) {
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  window.SetFileToOpen(file);
  Win32Window::Point origin(60, 40);
  Win32Window::Size size(1280, 860);
  if (!window.Create(L"Melora", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
