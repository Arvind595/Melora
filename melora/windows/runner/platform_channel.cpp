#include "platform_channel.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <mmsystem.h>
#include <shellapi.h>
#include <shlwapi.h>
#include <shobjidl.h>
#include <wincrypt.h>
#include <wrl/client.h>

#include <cstdlib>
#include <optional>
#include <string>
#include <utility>
#include <variant>

namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
using Bytes = std::vector<uint8_t>;
using Microsoft::WRL::ComPtr;

constexpr int64_t kMaxFile = 64 * 1024 * 1024;

std::wstring Widen(const std::string& text) {
  if (text.empty()) return {};
  const int size = static_cast<int>(text.size());
  std::wstring wide(::MultiByteToWideChar(CP_UTF8, 0, text.data(), size, nullptr, 0), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.data(), size, wide.data(), static_cast<int>(wide.size()));
  return wide;
}

template <typename T>
const T* Argument(const flutter::MethodCall<EncodableValue>& call, const char* name) {
  const auto* map = std::get_if<EncodableMap>(call.arguments());
  if (!map) return nullptr;
  const auto found = map->find(EncodableValue(name));
  return found == map->end() ? nullptr : std::get_if<T>(&found->second);
}

int64_t Integer(const flutter::MethodCall<EncodableValue>& call, const char* name) {
  if (const auto* narrow = Argument<int32_t>(call, name)) return *narrow;
  if (const auto* wide = Argument<int64_t>(call, name)) return *wide;
  return 0;
}

// 0xAARRGGBB to the 0x00BBGGRR that Windows uses.
COLORREF ToColorRef(int64_t argb) {
  return RGB((argb >> 16) & 0xff, (argb >> 8) & 0xff, argb & 0xff);
}

// Without this check Windows answers an unknown scheme with a dialog that
// offers the Microsoft Store, instead of letting the app fall back to the web.
bool HasHandler(const std::wstring& scheme) {
  wchar_t name[256];
  DWORD size = ARRAYSIZE(name);
  if (SUCCEEDED(::AssocQueryStringW(ASSOCF_IS_PROTOCOL, ASSOCSTR_COMMAND, scheme.c_str(), nullptr, name, &size))) {
    return true;
  }
  return ::RegGetValueW(HKEY_CLASSES_ROOT, scheme.c_str(), L"URL Protocol", RRF_RT_REG_SZ, nullptr, nullptr,
                        nullptr) == ERROR_SUCCESS;
}

bool OpenUrl(HWND window, const std::string& url) {
  const std::wstring wide = Widen(url);
  const std::wstring scheme = wide.substr(0, wide.find(L':'));
  const bool web = scheme == L"https" || scheme == L"http";
  if (!web && !(scheme == L"spotify" && HasHandler(scheme))) return false;
  const auto code = reinterpret_cast<INT_PTR>(
      ::ShellExecuteW(window, L"open", wide.c_str(), nullptr, nullptr, SW_SHOWNORMAL));
  return code > 32;
}

std::optional<std::wstring> ChosenPath(IFileDialog* dialog, HWND window) {
  ComPtr<IShellItem> item;
  if (FAILED(dialog->Show(window)) || FAILED(dialog->GetResult(&item))) return std::nullopt;
  PWSTR path = nullptr;
  if (FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &path))) return std::nullopt;
  std::wstring chosen(path);
  ::CoTaskMemFree(path);
  return chosen;
}

std::optional<std::wstring> AskWhereToSave(HWND window, const std::wstring& name) {
  ComPtr<IFileSaveDialog> dialog;
  if (FAILED(::CoCreateInstance(CLSID_FileSaveDialog, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog)))) {
    return std::nullopt;
  }
  const auto dot = name.find_last_of(L'.');
  const std::wstring extension = dot == std::wstring::npos ? L"*" : name.substr(dot + 1);
  const std::wstring pattern = L"*." + extension;
  const COMDLG_FILTERSPEC filters[] = {{pattern.c_str(), pattern.c_str()}, {L"All files", L"*.*"}};
  dialog->SetFileTypes(ARRAYSIZE(filters), filters);
  dialog->SetDefaultExtension(extension.c_str());
  dialog->SetFileName(name.c_str());
  return ChosenPath(dialog.Get(), window);
}

std::string Narrow(const std::wstring& text) {
  if (text.empty()) return {};
  const int size = static_cast<int>(text.size());
  std::string utf8(::WideCharToMultiByte(CP_UTF8, 0, text.data(), size, nullptr, 0, nullptr, nullptr), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, text.data(), size, utf8.data(), static_cast<int>(utf8.size()), nullptr, nullptr);
  return utf8;
}

std::optional<std::wstring> AskWhatToOpen(HWND window, const std::string& kind, const EncodableList* extensions) {
  ComPtr<IFileOpenDialog> dialog;
  if (FAILED(::CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog)))) {
    return std::nullopt;
  }
  std::wstring pattern;
  if (extensions) {
    for (const auto& extension : *extensions) {
      if (const auto* text = std::get_if<std::string>(&extension)) {
        pattern += (pattern.empty() ? L"*." : L";*.") + Widen(*text);
      }
    }
  }
  const std::wstring name = Widen(kind);
  const COMDLG_FILTERSPEC filters[] = {{name.c_str(), pattern.empty() ? L"*.*" : pattern.c_str()},
                                       {L"All files", L"*.*"}};
  dialog->SetFileTypes(ARRAYSIZE(filters), filters);
  return ChosenPath(dialog.Get(), window);
}

bool WriteBytes(const std::wstring& path, const Bytes& bytes) {
  const HANDLE file = ::CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return false;
  DWORD written = 0;
  const bool ok = ::WriteFile(file, bytes.data(), static_cast<DWORD>(bytes.size()), &written, nullptr) &&
                  written == bytes.size();
  ::CloseHandle(file);
  return ok;
}

std::optional<Bytes> ReadBytes(const std::wstring& path) {
  const HANDLE file = ::CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return std::nullopt;
  std::optional<Bytes> content;
  LARGE_INTEGER size;
  if (::GetFileSizeEx(file, &size) && size.QuadPart <= kMaxFile) {
    Bytes bytes(static_cast<size_t>(size.QuadPart));
    DWORD read = 0;
    if (::ReadFile(file, bytes.data(), static_cast<DWORD>(bytes.size()), &read, nullptr) && read == bytes.size()) {
      content = std::move(bytes);
    }
  }
  ::CloseHandle(file);
  return content;
}

// A file as the Dart side expects it: its name and what is in it.
std::optional<EncodableValue> ReadNamed(const std::wstring& path) {
  auto content = ReadBytes(path);
  if (!content) return std::nullopt;
  const auto slash = path.find_last_of(L"\\/");
  return EncodableValue(EncodableMap{
      {EncodableValue("name"), EncodableValue(Narrow(slash == std::wstring::npos ? path : path.substr(slash + 1)))},
      {EncodableValue("bytes"), EncodableValue(std::move(*content))},
  });
}

EncodableValue Picture(Bytes pixels, int width, int height) {
  return EncodableValue(EncodableMap{
      {EncodableValue("pixels"), EncodableValue(std::move(pixels))},
      {EncodableValue("width"), EncodableValue(width)},
      {EncodableValue("height"), EncodableValue(height)},
  });
}

// A picture that was copied, such as a screenshot of a code, as RGBA.
std::optional<EncodableValue> CopiedPicture(HWND window) {
  if (!::IsClipboardFormatAvailable(CF_DIB) || !::OpenClipboard(window)) return std::nullopt;
  std::optional<EncodableValue> picture;
  const HANDLE handle = ::GetClipboardData(CF_DIB);
  const auto* info = handle ? static_cast<const BITMAPINFOHEADER*>(::GlobalLock(handle)) : nullptr;
  if (info) {
    const size_t available = ::GlobalSize(handle);
    const int width = info->biWidth, height = std::abs(info->biHeight);
    const int size = info->biBitCount / 8;
    const bool readable = (size == 3 || size == 4) && width > 0 && width <= 16384 && height > 0 && height <= 16384 &&
                          (info->biCompression == BI_RGB || info->biCompression == BI_BITFIELDS);
    const size_t row = readable ? (static_cast<size_t>(width) * size + 3) / 4 * 4 : 0;
    const size_t start = info->biSize + (info->biCompression == BI_BITFIELDS && info->biSize == 40 ? 12 : 0);
    if (readable && start + row * height <= available) {
      const auto* data = reinterpret_cast<const uint8_t*>(info) + start;
      Bytes pixels(static_cast<size_t>(width) * height * 4);
      for (int y = 0; y < height; y++) {
        const uint8_t* from = data + row * (info->biHeight > 0 ? height - 1 - y : y);
        uint8_t* to = pixels.data() + static_cast<size_t>(y) * width * 4;
        for (int x = 0; x < width; x++, from += size, to += 4) {
          to[0] = from[2];
          to[1] = from[1];
          to[2] = from[0];
          to[3] = 255;
        }
      }
      picture = Picture(std::move(pixels), width, height);
    }
    ::GlobalUnlock(handle);
  }
  ::CloseClipboard();
  return picture;
}

// Encrypts for, or decrypts as, the current Windows user.
std::optional<Bytes> Protect(const Bytes& bytes, bool seal) {
  DATA_BLOB in{static_cast<DWORD>(bytes.size()), const_cast<BYTE*>(bytes.data())};
  DATA_BLOB out{};
  const BOOL ok = seal ? ::CryptProtectData(&in, L"Melora", nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &out)
                       : ::CryptUnprotectData(&in, nullptr, nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &out);
  if (!ok) return std::nullopt;
  Bytes result(out.pbData, out.pbData + out.cbData);
  ::SecureZeroMemory(out.pbData, out.cbData);
  ::LocalFree(out.pbData);
  return result;
}

// Returns whether Windows now draws Mica or Acrylic behind the window. It can
// since Windows 11 22H2. Older versions ignore most of what is set here.
bool StyleWindow(HWND window, int64_t background, int64_t text, bool dark, const std::string& backdrop) {
  const BOOL dark_mode = dark;
  ::DwmSetWindowAttribute(window, 20 /* DWMWA_USE_IMMERSIVE_DARK_MODE */, &dark_mode, sizeof(dark_mode));

  const int type = backdrop == "mica" ? 2 : backdrop == "acrylic" ? 3 : 1;
  const bool drawn =
      SUCCEEDED(::DwmSetWindowAttribute(window, 38 /* DWMWA_SYSTEMBACKDROP_TYPE */, &type, sizeof(type))) && type != 1;
  // The backdrop shows wherever the frame reaches and the app paints nothing.
  const MARGINS margins = drawn ? MARGINS{-1, -1, -1, -1} : MARGINS{0, 0, 0, 0};
  ::DwmExtendFrameIntoClientArea(window, &margins);

  const COLORREF caption = drawn ? 0xffffffff /* DWMWA_COLOR_DEFAULT */ : ToColorRef(background);
  const COLORREF title = ToColorRef(text);
  ::DwmSetWindowAttribute(window, 35 /* DWMWA_CAPTION_COLOR */, &caption, sizeof(caption));
  ::DwmSetWindowAttribute(window, 36 /* DWMWA_TEXT_COLOR */, &title, sizeof(title));
  return drawn;
}

// Runs the setup of a newer version. It waits for the app to close and starts it
// again afterwards.
bool RunSetup(HWND window, const std::wstring& path) {
  const std::wstring ending = L"-windows-setup.exe";
  if (path.size() < ending.size() || path.compare(path.size() - ending.size(), ending.size(), ending) != 0) {
    return false;
  }
  const auto code = reinterpret_cast<INT_PTR>(::ShellExecuteW(
      window, L"open", path.c_str(), L"/SILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS /FORCECLOSEAPPLICATIONS", nullptr,
      SW_SHOWNORMAL));
  return code > 32;
}

void FocusWindow(HWND window) {
  if (::IsIconic(window)) ::ShowWindow(window, SW_RESTORE);
  if (!::SetForegroundWindow(window)) {
    // Windows may refuse to let an app come forward by itself. Flash instead.
    FLASHWINFO flash{sizeof(flash), window, FLASHW_TRAY | FLASHW_TIMERNOFG, 0, 0};
    ::FlashWindowEx(&flash);
  }
}

}  // namespace

PlatformChannel::PlatformChannel(flutter::BinaryMessenger* messenger, Win32Window* host)
    : host_(host),
      window_(host->GetHandle()),
      channel_(std::make_unique<flutter::MethodChannel<EncodableValue>>(
          messenger, "melora/platform", &flutter::StandardMethodCodec::GetInstance())) {
  channel_->SetMethodCallHandler(
      [this](const Call& call, std::unique_ptr<Result> result) { Handle(call, std::move(result)); });
  ::DragAcceptFiles(window_, TRUE);
}

bool PlatformChannel::HandleMessage(UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == WM_COPYDATA) {
    // A second copy of the app was started with a file.
    const auto* data = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
    if (!data || data->dwData != kFileMessage) return false;
    HandOverFile(std::wstring(static_cast<const wchar_t*>(data->lpData), data->cbData / sizeof(wchar_t)));
    return true;
  }
  if (message != WM_DROPFILES) return false;
  const HDROP drop = reinterpret_cast<HDROP>(wparam);
  // One import at a time, so only the first of several files counts.
  std::wstring path(::DragQueryFileW(drop, 0, nullptr, 0), L'\0');
  ::DragQueryFileW(drop, 0, path.data(), static_cast<UINT>(path.size() + 1));
  ::DragFinish(drop);
  FocusWindow(window_);
  HandOverFile(path);
  return true;
}

void PlatformChannel::Handle(const Call& call, std::unique_ptr<Result> result) {
  const std::string& method = call.method_name();
  const auto* bytes = Argument<Bytes>(call, "bytes");

  if (method == "openUrl") {
    const auto* url = Argument<std::string>(call, "url");
    result->Success(EncodableValue(url && OpenUrl(window_, *url)));
  } else if (method == "saveFile") {
    const auto* name = Argument<std::string>(call, "name");
    const auto path = name && bytes ? AskWhereToSave(window_, Widen(*name)) : std::nullopt;
    if (path && !WriteBytes(*path, *bytes)) {
      result->Error("file", "The file couldn't be written there.");
    } else {
      result->Success(EncodableValue(path.has_value()));
    }
  } else if (method == "openFile") {
    const auto* kind = Argument<std::string>(call, "kind");
    const auto path = AskWhatToOpen(window_, kind ? *kind : "Files", Argument<EncodableList>(call, "extensions"));
    if (!path) {
      result->Success();
    } else if (auto file = ReadNamed(*path)) {
      result->Success(std::move(*file));
    } else {
      result->Error("file", "The file couldn't be opened.");
    }
  } else if (method == "ready") {
    ready_ = true;
    for (const auto& path : std::exchange(waiting_, {})) HandOverFile(path);
    result->Success(EncodableValue(true));
  } else if (method == "protect" || method == "unprotect") {
    auto output = bytes ? Protect(*bytes, method == "protect") : std::nullopt;
    if (output) {
      result->Success(EncodableValue(std::move(*output)));
    } else {
      result->Error("crypto", "Windows couldn't process the saved sign-in.");
    }
  } else if (method == "playSound") {
    if (bytes) {
      ::PlaySoundW(nullptr, nullptr, 0);
      sound_ = *bytes;
      ::PlaySoundW(reinterpret_cast<LPCWSTR>(sound_.data()), nullptr, SND_MEMORY | SND_ASYNC | SND_NODEFAULT);
    }
    result->Success(EncodableValue(true));
  } else if (method == "styleWindow") {
    const auto* dark = Argument<bool>(call, "dark");
    const auto* backdrop = Argument<std::string>(call, "backdrop");
    result->Success(EncodableValue(StyleWindow(window_, Integer(call, "background"), Integer(call, "text"),
                                               dark && *dark, backdrop ? *backdrop : "none")));
  } else if (method == "install") {
    const auto* path = Argument<std::string>(call, "path");
    result->Success(EncodableValue(path && RunSetup(window_, Widen(*path)) ? "started" : "failed"));
  } else if (method == "copiedPicture") {
    auto picture = CopiedPicture(window_);
    picture ? result->Success(std::move(*picture)) : result->Success();
  } else if (method == "openCamera") {
    camera_.Open();
    result->Success(EncodableValue(true));
  } else if (method == "cameraPicture") {
    Bytes pixels;
    int width = 0, height = 0;
    if (camera_.Take(&pixels, &width, &height)) {
      result->Success(Picture(std::move(pixels), width, height));
    } else if (const std::string problem = camera_.problem(); !problem.empty()) {
      result->Error(problem, "The camera can't be used.");
    } else {
      result->Success();
    }
  } else if (method == "closeCamera") {
    camera_.Close();
    result->Success(EncodableValue(true));
  } else if (method == "miniWindow") {
    const auto* on = Argument<bool>(call, "on");
    host_->SetMini(on && *on, static_cast<int>(Integer(call, "width")), static_cast<int>(Integer(call, "height")));
    result->Success(EncodableValue(true));
  } else if (method == "dragWindow") {
    host_->StartDrag();
    result->Success(EncodableValue(true));
  } else if (method == "closeWindow") {
    ::PostMessage(window_, WM_CLOSE, 0, 0);
    result->Success(EncodableValue(true));
  } else if (method == "focusWindow") {
    FocusWindow(window_);
    result->Success(EncodableValue(true));
  } else {
    result->NotImplemented();
  }
}

void PlatformChannel::HandOverFile(const std::wstring& path) {
  if (!ready_) {
    waiting_.push_back(path);
    return;
  }
  if (auto file = ReadNamed(path)) {
    channel_->InvokeMethod("incoming", std::make_unique<EncodableValue>(EncodableMap{
                                           {EncodableValue("file"), std::move(*file)},
                                       }));
  }
}
