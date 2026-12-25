#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>

#include <algorithm>

#include "resource.h"

namespace {

/// Window attribute that enables dark mode window decorations.
///
/// Redefined in case the developer's machine has a Windows SDK older than
/// version 10.0.22000.0.
/// See: https://docs.microsoft.com/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

/// Rounds the corners of a window that has no title bar. Windows 11 only, and
/// ignored by earlier versions.
void RoundCorners(HWND window, bool round) {
  const int preference = round ? 2 /* DWMWCP_ROUND */ : 0 /* DWMWCP_DEFAULT */;
  DwmSetWindowAttribute(window, 33 /* DWMWA_WINDOW_CORNER_PREFERENCE */, &preference, sizeof(preference));
}

constexpr const wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

/// Where the window position is kept between runs.
constexpr const wchar_t kPlacementRegKey[] = L"Software\\Melora";
constexpr const wchar_t kPlacementRegValue[] = L"WindowPlacement";
constexpr const wchar_t kMiniRegValue[] = L"MiniWindow";

/// The smallest window the layout is designed for, in logical pixels.
constexpr int kMinimumWidth = 400;
constexpr int kMinimumHeight = 560;

/// Registry key for app theme preference.
///
/// A value of 0 indicates apps should use dark mode. A non-zero or missing
/// value indicates apps should use light mode.
constexpr const wchar_t kGetPreferredBrightnessRegKey[] =
  L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr const wchar_t kGetPreferredBrightnessRegValue[] = L"AppsUseLightTheme";

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

// Dynamically loads the |EnableNonClientDpiScaling| from the User32 module.
// This API is only needed for PerMonitor V1 awareness mode.
void EnableFullDpiSupportIfAvailable(HWND hwnd) {
  HMODULE user32_module = LoadLibraryA("User32.dll");
  if (!user32_module) {
    return;
  }
  auto enable_non_client_dpi_scaling =
      reinterpret_cast<EnableNonClientDpiScaling*>(
          GetProcAddress(user32_module, "EnableNonClientDpiScaling"));
  if (enable_non_client_dpi_scaling != nullptr) {
    enable_non_client_dpi_scaling(hwnd);
  }
  FreeLibrary(user32_module);
}

}  // namespace

// Manages the Win32Window's window class registration.
class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  // Returns the singleton registrar instance.
  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  // Returns the name of the window class, registering the class if it hasn't
  // previously been registered.
  const wchar_t* GetWindowClass();

  // Unregisters the window class. Should only be called if there are no
  // instances of the window.
  void UnregisterWindowClass();

 private:
  WindowClassRegistrar() = default;

  static WindowClassRegistrar* instance_;

  bool class_registered_ = false;
};

WindowClassRegistrar* WindowClassRegistrar::instance_ = nullptr;

const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
    WNDCLASS window_class{};
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.lpszClassName = kWindowClassName;
    window_class.style = CS_HREDRAW | CS_VREDRAW;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hbrBackground = 0;
    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    RegisterClass(&window_class);
    class_registered_ = true;
  }
  return kWindowClassName;
}

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() {
  ++g_active_window_count;
}

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  Destroy();

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  const POINT target_point = {static_cast<LONG>(origin.x),
                              static_cast<LONG>(origin.y)};
  HMONITOR monitor = MonitorFromPoint(target_point, MONITOR_DEFAULTTONEAREST);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi / 96.0;

  HWND window = CreateWindow(
      window_class, title.c_str(), WS_OVERLAPPEDWINDOW,
      Scale(origin.x, scale_factor), Scale(origin.y, scale_factor),
      Scale(size.width, scale_factor), Scale(size.height, scale_factor),
      nullptr, nullptr, GetModuleHandle(nullptr), this);

  if (!window) {
    return false;
  }

  UpdateTheme(window);

  return OnCreate();
}

bool Win32Window::Show() {
  return ShowWindow(window_handle_, start_maximized_ ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL);
}

void Win32Window::RestorePlacement() {
  WINDOWPLACEMENT placement;
  DWORD size = sizeof(placement);
  const LSTATUS found = RegGetValue(HKEY_CURRENT_USER, kPlacementRegKey, kPlacementRegValue,
                                    RRF_RT_REG_BINARY, nullptr, &placement, &size);
  if (found != ERROR_SUCCESS || size != sizeof(placement) || placement.length != sizeof(placement)) {
    return;
  }
  start_maximized_ = placement.showCmd == SW_SHOWMAXIMIZED;
  // Stays hidden until the first frame is ready. Windows itself moves a window
  // that would land on a monitor that is no longer there.
  placement.showCmd = SW_HIDE;
  SetWindowPlacement(window_handle_, &placement);
}

void Win32Window::SavePlacement() {
  WINDOWPLACEMENT placement{};
  placement.length = sizeof(placement);
  if (mini_) {
    // The app starts with its full window again.
    SaveMiniPosition();
    placement = full_placement_;
  } else if (!window_handle_ || !GetWindowPlacement(window_handle_, &placement)) {
    return;
  }
  if (placement.showCmd == SW_SHOWMINIMIZED) {
    placement.showCmd = (placement.flags & WPF_RESTORETOMAXIMIZED) ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL;
  }
  RegSetKeyValue(HKEY_CURRENT_USER, kPlacementRegKey, kPlacementRegValue, REG_BINARY, &placement, sizeof(placement));
}

void Win32Window::SetMini(bool mini, int width, int height) {
  if (!window_handle_ || mini == mini_) {
    return;
  }
  if (mini) {
    full_placement_.length = sizeof(full_placement_);
    GetWindowPlacement(window_handle_, &full_placement_);
    if (IsZoomed(window_handle_)) {
      ShowWindow(window_handle_, SW_SHOWNORMAL);
    }
    mini_ = true;
    mini_width_ = width;
    mini_height_ = height;
    const RECT place = MiniPlace();
    // The sizing border brings the shadow.
    SetWindowLongPtr(window_handle_, GWL_STYLE, WS_POPUP | WS_THICKFRAME | WS_SYSMENU | WS_MINIMIZEBOX | WS_VISIBLE);
    RoundCorners(window_handle_, true);
    SetWindowPos(window_handle_, HWND_TOPMOST, place.left, place.top, place.right - place.left,
                 place.bottom - place.top, SWP_FRAMECHANGED);
  } else {
    SaveMiniPosition();
    mini_ = false;
    SetWindowLongPtr(window_handle_, GWL_STYLE, WS_OVERLAPPEDWINDOW | WS_VISIBLE);
    RoundCorners(window_handle_, false);
    // The frame has to be back before the old place means the same again.
    SetWindowPos(window_handle_, HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED);
    SetWindowPlacement(window_handle_, &full_placement_);
  }
}

RECT Win32Window::MiniPlace() {
  POINT at{};
  DWORD size = sizeof(at);
  const bool known = RegGetValue(HKEY_CURRENT_USER, kPlacementRegKey, kMiniRegValue, RRF_RT_REG_BINARY, nullptr, &at,
                                 &size) == ERROR_SUCCESS &&
                     size == sizeof(at);
  HMONITOR monitor = known ? MonitorFromPoint(at, MONITOR_DEFAULTTONULL) : nullptr;
  const bool found = monitor != nullptr;
  if (!found) {
    monitor = MonitorFromWindow(window_handle_, MONITOR_DEFAULTTONEAREST);
  }
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  GetMonitorInfo(monitor, &info);
  const RECT& work = info.rcWork;
  const double scale = FlutterDesktopGetDpiForMonitor(monitor) / 96.0;
  const LONG width = Scale(mini_width_, scale), height = Scale(mini_height_, scale), gap = Scale(16, scale);
  if (!found) {
    at = {work.right - width - gap, work.bottom - height - gap};
  }
  // All of it has to be on the screen.
  at.x = (std::max)(work.left, (std::min)(at.x, work.right - width));
  at.y = (std::max)(work.top, (std::min)(at.y, work.bottom - height));
  return {at.x, at.y, at.x + width, at.y + height};
}

void Win32Window::SaveMiniPosition() {
  RECT rect;
  if (!mini_ || !window_handle_ || IsIconic(window_handle_) || !GetWindowRect(window_handle_, &rect)) {
    return;
  }
  const POINT at{rect.left, rect.top};
  RegSetKeyValue(HKEY_CURRENT_USER, kPlacementRegKey, kMiniRegValue, REG_BINARY, &at, sizeof(at));
}

void Win32Window::StartDrag() {
  POINT mouse;
  GetCursorPos(&mouse);
  ScreenToClient(child_content_, &mouse);
  // From here on Windows moves the window, and Flutter would never hear that
  // the button was released.
  PostMessage(child_content_, WM_LBUTTONUP, 0, MAKELPARAM(mouse.x, mouse.y));
  PostMessage(window_handle_, WM_SYSCOMMAND, SC_MOVE | HTCAPTION, 0);
}

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));

    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableFullDpiSupportIfAvailable(window);
    that->window_handle_ = window;
  } else if (Win32Window* that = GetThisFromHandle(window)) {
    return that->MessageHandler(window, message, wparam, lparam);
  }

  return DefWindowProc(window, message, wparam, lparam);
}

LRESULT
Win32Window::MessageHandler(HWND hwnd,
                            UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  switch (message) {
    case WM_DESTROY:
      SavePlacement();
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_GETMINMAXINFO: {
      const double scale = FlutterDesktopGetDpiForHWND(hwnd) / 96.0;
      auto info = reinterpret_cast<MINMAXINFO*>(lparam);
      info->ptMinTrackSize.x = Scale(mini_ ? mini_width_ : kMinimumWidth, scale);
      info->ptMinTrackSize.y = Scale(mini_ ? mini_height_ : kMinimumHeight, scale);
      if (mini_) {
        info->ptMaxTrackSize = info->ptMinTrackSize;
      }
      return 0;
    }

    case WM_NCCALCSIZE:
      if (mini_ && wparam) {
        // The app covers all of the small window.
        return 0;
      }
      break;

    case WM_NCACTIVATE:
      if (mini_) {
        // Keeps Windows from painting a frame.
        return DefWindowProc(hwnd, message, wparam, -1);
      }
      break;

    case WM_DPICHANGED: {
      auto newRectSize = reinterpret_cast<RECT*>(lparam);
      LONG newWidth = newRectSize->right - newRectSize->left;
      LONG newHeight = newRectSize->bottom - newRectSize->top;

      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top, newWidth,
                   newHeight, SWP_NOZORDER | SWP_NOACTIVATE);

      return 0;
    }
    case WM_SIZE: {
      RECT rect = GetClientArea();
      if (child_content_ != nullptr) {
        // Size and position the child window.
        MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      return 0;
    }

    case WM_ACTIVATE:
      if (child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      return 0;

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      UpdateTheme(hwnd);
      return 0;
  }

  return DefWindowProc(window_handle_, message, wparam, lparam);
}

void Win32Window::Destroy() {
  OnDestroy();

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  SetFocus(child_content_);
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

HWND Win32Window::GetHandle() {
  return window_handle_;
}

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

bool Win32Window::OnCreate() {
  // No-op; provided for subclasses.
  return true;
}

void Win32Window::OnDestroy() {
  // No-op; provided for subclasses.
}

void Win32Window::UpdateTheme(HWND const window) {
  DWORD light_mode;
  DWORD light_mode_size = sizeof(light_mode);
  LSTATUS result = RegGetValue(HKEY_CURRENT_USER, kGetPreferredBrightnessRegKey,
                               kGetPreferredBrightnessRegValue,
                               RRF_RT_REG_DWORD, nullptr, &light_mode,
                               &light_mode_size);

  if (result == ERROR_SUCCESS) {
    BOOL enable_dark_mode = light_mode == 0;
    DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE,
                          &enable_dark_mode, sizeof(enable_dark_mode));
  }
}
