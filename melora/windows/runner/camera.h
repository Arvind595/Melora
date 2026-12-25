#ifndef RUNNER_CAMERA_H_
#define RUNNER_CAMERA_H_

#include <mfidl.h>
#include <mfreadwrite.h>
#include <windows.h>
#include <wrl/client.h>

#include <atomic>
#include <cstdint>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

// Reads pictures from the webcam, for scanning codes. Pictures stay in memory:
// the newest replaces the one before. Everything happens on a thread of its own,
// since switching a camera on can take a second or two.
class Camera {
 public:
  Camera() = default;
  ~Camera();
  Camera(const Camera&) = delete;
  Camera& operator=(const Camera&) = delete;

  // Starts switching the camera on.
  void Open();

  // Switches it off again, and with it the light beside the lens.
  void Close();

  // The newest picture since the last call, as RGBA from top to bottom. Returns
  // false when there is none yet.
  bool Take(std::vector<uint8_t>* pixels, int* width, int* height);

  // Why the camera can't be used: "none", "denied", "busy" or "failed". Empty
  // while all is well.
  std::string problem();

 private:
  void Run();
  HRESULT Prepare();
  void Store(const BYTE* data, DWORD length);

  Microsoft::WRL::ComPtr<IMFMediaSource> source_;
  Microsoft::WRL::ComPtr<IMFSourceReader> reader_;
  int width_ = 0, height_ = 0;
  LONG stride_ = 0;

  std::thread thread_;
  std::atomic<bool> running_{false};

  // What both threads touch.
  std::mutex lock_;
  std::vector<uint8_t> newest_;
  bool fresh_ = false;
  std::string problem_;
};

#endif  // RUNNER_CAMERA_H_
