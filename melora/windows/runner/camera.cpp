#include "camera.h"

#include <mfapi.h>
#include <mferror.h>

#include <algorithm>
#include <cstdlib>

using Microsoft::WRL::ComPtr;

namespace {

// Enough for a code held up to the camera, and quick to go through.
constexpr UINT32 kWantedWidth = 1280;

std::string Reason(HRESULT error) {
  switch (error) {
    case E_ACCESSDENIED:
      return "denied";
    case HRESULT_FROM_WIN32(ERROR_SHARING_VIOLATION):
    case MF_E_HW_MFT_FAILED_START_STREAMING:
    case MF_E_VIDEO_RECORDING_DEVICE_PREEMPTED:
      return "busy";
    case MF_E_VIDEO_RECORDING_DEVICE_INVALIDATED:
      return "none";
    default:
      return "failed";
  }
}

HRESULT FirstCamera(IMFMediaSource** source) {
  ComPtr<IMFAttributes> wanted;
  HRESULT ok = ::MFCreateAttributes(&wanted, 1);
  if (SUCCEEDED(ok)) {
    ok = wanted->SetGUID(MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE, MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_GUID);
  }
  IMFActivate** devices = nullptr;
  UINT32 count = 0;
  if (SUCCEEDED(ok)) ok = ::MFEnumDeviceSources(wanted.Get(), &devices, &count);
  if (FAILED(ok)) return ok;
  ok = count == 0 ? MF_E_VIDEO_RECORDING_DEVICE_INVALIDATED : devices[0]->ActivateObject(IID_PPV_ARGS(source));
  for (UINT32 i = 0; i < count; i++) devices[i]->Release();
  ::CoTaskMemFree(devices);
  return ok;
}

// Picks the size nearest to what is wanted.
void ChooseSize(IMFSourceReader* reader) {
  ComPtr<IMFMediaType> best;
  UINT32 nearest = UINT32_MAX;
  for (DWORD i = 0;; i++) {
    ComPtr<IMFMediaType> type;
    if (FAILED(reader->GetNativeMediaType(static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM), i, &type))) break;
    UINT32 width = 0, height = 0;
    if (FAILED(::MFGetAttributeSize(type.Get(), MF_MT_FRAME_SIZE, &width, &height))) continue;
    const UINT32 off = width > kWantedWidth ? width - kWantedWidth : kWantedWidth - width;
    if (off < nearest) {
      nearest = off;
      best = type;
    }
  }
  if (best) {
    reader->SetCurrentMediaType(static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM), nullptr, best.Get());
  }
}

}  // namespace

Camera::~Camera() {
  Close();
  if (thread_.joinable()) thread_.join();
}

void Camera::Open() {
  Close();
  if (thread_.joinable()) thread_.join();
  {
    const std::lock_guard<std::mutex> hold(lock_);
    problem_.clear();
    fresh_ = false;
  }
  running_ = true;
  thread_ = std::thread([this] { Run(); });
}

void Camera::Close() {
  // The thread ends by itself. Waiting for it here would hold up the window while
  // a camera is still starting.
  running_ = false;
  const std::lock_guard<std::mutex> hold(lock_);
  newest_.clear();
  fresh_ = false;
}

HRESULT Camera::Prepare() {
  HRESULT ok = FirstCamera(&source_);
  ComPtr<IMFAttributes> options;
  if (SUCCEEDED(ok)) ok = ::MFCreateAttributes(&options, 1);
  // Cameras send all kinds of formats. This has Windows convert them.
  if (SUCCEEDED(ok)) ok = options->SetUINT32(MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING, TRUE);
  if (SUCCEEDED(ok)) ok = ::MFCreateSourceReaderFromMediaSource(source_.Get(), options.Get(), &reader_);
  if (FAILED(ok)) return ok;

  ChooseSize(reader_.Get());
  const DWORD video = static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM);
  ComPtr<IMFMediaType> type;
  ok = ::MFCreateMediaType(&type);
  if (SUCCEEDED(ok)) ok = type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
  if (SUCCEEDED(ok)) ok = type->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_RGB32);
  if (SUCCEEDED(ok)) ok = reader_->SetCurrentMediaType(video, nullptr, type.Get());
  ComPtr<IMFMediaType> chosen;
  if (SUCCEEDED(ok)) ok = reader_->GetCurrentMediaType(video, &chosen);
  UINT32 width = 0, height = 0;
  if (SUCCEEDED(ok)) ok = ::MFGetAttributeSize(chosen.Get(), MF_MT_FRAME_SIZE, &width, &height);
  if (FAILED(ok)) return ok;
  width_ = static_cast<int>(width);
  height_ = static_cast<int>(height);
  // Negative when the picture is stored from the bottom up.
  UINT32 stride = 0;
  stride_ = SUCCEEDED(chosen->GetUINT32(MF_MT_DEFAULT_STRIDE, &stride)) ? static_cast<LONG>(stride) : width_ * 4;
  return S_OK;
}

void Camera::Run() {
  ::CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  const bool started = SUCCEEDED(::MFStartup(MF_VERSION, MFSTARTUP_LITE));
  HRESULT ok = started ? Prepare() : E_FAIL;
  while (SUCCEEDED(ok) && running_) {
    DWORD flags = 0;
    ComPtr<IMFSample> sample;
    ok = reader_->ReadSample(static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM), 0, nullptr, &flags, nullptr,
                             &sample);
    if (flags & (MF_SOURCE_READERF_ERROR | MF_SOURCE_READERF_ENDOFSTREAM)) ok = MF_E_VIDEO_RECORDING_DEVICE_INVALIDATED;
    ComPtr<IMFMediaBuffer> buffer;
    BYTE* data = nullptr;
    DWORD length = 0;
    if (FAILED(ok) || !sample || FAILED(sample->ConvertToContiguousBuffer(&buffer)) ||
        FAILED(buffer->Lock(&data, nullptr, &length))) {
      continue;
    }
    Store(data, length);
    buffer->Unlock();
  }
  if (FAILED(ok)) {
    const std::lock_guard<std::mutex> hold(lock_);
    problem_ = Reason(ok);
  }
  reader_ = nullptr;
  if (source_) source_->Shutdown();
  source_ = nullptr;
  if (started) ::MFShutdown();
  ::CoUninitialize();
}

// Turns Windows' blue, green, red into the red, green, blue that Flutter wants.
void Camera::Store(const BYTE* data, DWORD length) {
  const size_t row = static_cast<size_t>(std::abs(stride_));
  if (length < row * height_ || row < static_cast<size_t>(width_) * 4) return;
  std::vector<uint8_t> picture(static_cast<size_t>(width_) * height_ * 4);
  for (int y = 0; y < height_; y++) {
    const BYTE* from = data + row * (stride_ < 0 ? height_ - 1 - y : y);
    uint8_t* to = picture.data() + static_cast<size_t>(y) * width_ * 4;
    for (int x = 0; x < width_; x++, from += 4, to += 4) {
      to[0] = from[2];
      to[1] = from[1];
      to[2] = from[0];
      to[3] = 255;
    }
  }
  const std::lock_guard<std::mutex> hold(lock_);
  newest_ = std::move(picture);
  fresh_ = true;
}

bool Camera::Take(std::vector<uint8_t>* pixels, int* width, int* height) {
  const std::lock_guard<std::mutex> hold(lock_);
  if (!fresh_) return false;
  fresh_ = false;
  *pixels = std::move(newest_);
  newest_.clear();
  *width = width_;
  *height = height_;
  return true;
}

std::string Camera::problem() {
  const std::lock_guard<std::mutex> hold(lock_);
  return problem_;
}
