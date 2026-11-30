#include <android/log.h>
#include <android/native_window.h>
#include <android/native_window_jni.h>
#include <jni.h>
#include <libusb.h>
#include <libuvc/libuvc.h>
extern "C" {
#include <libuvc/libuvc_internal.h>
}
#include <sys/time.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <memory>
#include <mutex>
#include <optional>
#include <thread>
#include <unordered_map>
#include <vector>

#include "uvc_format_negotiator.h"
#include "uvc_frame_decoder.h"

namespace {

constexpr const char* kLogTag = "GazerUvc";

constexpr jlong kStatusOk = 0;
constexpr jlong kStatusOpenFailed = -1;
constexpr jlong kStatusNoUsableFormat = -2;

constexpr uint8_t kYuy2Guid[16] = {
    'Y',  'U',  'Y',  '2',  0x00, 0x00, 0x10, 0x00,
    0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71,
};

using gazer::uvc::UvcFrameDecoder;
using gazer::uvc::UvcModeCandidate;
using gazer::uvc::UvcNegotiatedMode;
using gazer::uvc::UvcPixelFormat;

std::optional<UvcPixelFormat> mapDescriptorToFormat(const uvc_format_desc_t* desc) {
  if (desc == nullptr) {
    return std::nullopt;
  }
  if (desc->bDescriptorSubtype == UVC_VS_FORMAT_MJPEG) {
    return UvcPixelFormat::kMjpeg;
  }
  if (desc->bDescriptorSubtype == UVC_VS_FORMAT_UNCOMPRESSED &&
      std::memcmp(desc->guidFormat, kYuy2Guid, sizeof(kYuy2Guid)) == 0) {
    return UvcPixelFormat::kYuy2;
  }
  return std::nullopt;
}

enum uvc_frame_format toLibuvcFrameFormat(UvcPixelFormat format) {
  return format == UvcPixelFormat::kMjpeg ? UVC_FRAME_FORMAT_MJPEG : UVC_FRAME_FORMAT_YUYV;
}

std::vector<UvcModeCandidate> collectCandidates(uvc_device_handle_t* devh, int32_t requested_fps) {
  std::vector<UvcModeCandidate> candidates;
  if (devh == nullptr || devh->info == nullptr) {
    return candidates;
  }
  // Iterate every VideoStreaming interface safely (avoids uvc_get_format_descs()'s
  // unchecked NULL dereference when stream_ifs is empty and supports multi-interface cards).
  for (const uvc_streaming_interface_t* stream_if = devh->info->stream_ifs;
       stream_if != nullptr;
       stream_if = stream_if->next) {
    for (const uvc_format_desc_t* fmt_desc = stream_if->format_descs;
         fmt_desc != nullptr;
         fmt_desc = fmt_desc->next) {
      const std::optional<UvcPixelFormat> mapped = mapDescriptorToFormat(fmt_desc);
      if (!mapped.has_value()) {
        continue;
      }
      for (const uvc_frame_desc_t* frame_desc = fmt_desc->frame_descs; frame_desc != nullptr;
           frame_desc = frame_desc->next) {
        const std::vector<int32_t> fps_list = gazer::uvc::extractFpsFromIntervals(
            frame_desc->intervals,
            frame_desc->dwDefaultFrameInterval,
            frame_desc->dwMinFrameInterval,
            frame_desc->dwMaxFrameInterval,
            frame_desc->dwFrameIntervalStep,
            requested_fps);
        for (int32_t fps : fps_list) {
          candidates.push_back(UvcModeCandidate{
              *mapped,
              static_cast<int32_t>(frame_desc->wWidth),
              static_cast<int32_t>(frame_desc->wHeight),
              fps,
          });
        }
      }
    }
  }
  return candidates;
}

jlongArray fillOpenResult(JNIEnv* env,
                          jlongArray arr,
                          jlong status_code,
                          jlong native_handle,
                          jlong width,
                          jlong height,
                          jlong fps,
                          jlong format_code) {
  if (arr == nullptr || env->ExceptionCheck()) {
    return nullptr;
  }
  const jlong values[6] = {
      status_code,
      native_handle,
      width,
      height,
      fps,
      format_code,
  };
  env->SetLongArrayRegion(arr, 0, 6, values);
  return arr;
}

jlongArray makeOpenResult(JNIEnv* env,
                          jlong status_code,
                          jlong native_handle,
                          jlong width,
                          jlong height,
                          jlong fps,
                          jlong format_code) {
  jlongArray arr = env->NewLongArray(6);
  return fillOpenResult(
      env, arr, status_code, native_handle, width, height, fps, format_code);
}

/**
 * Owns one open libusb + libuvc session, its USB event-loop thread, frame decoder,
 * and active ANativeWindow target with lock-safe teardown.
 */
struct UvcSession {
  libusb_context* usb_ctx = nullptr;
  uvc_context_t* uvc_ctx = nullptr;
  uvc_device_handle_t* devh = nullptr;
  uvc_stream_ctrl_t stream_ctrl{};
  UvcNegotiatedMode mode{UvcPixelFormat::kMjpeg, 0, 0, 0, false};

  UvcFrameDecoder decoder;
  std::vector<uint8_t> staging_rgba;

  std::mutex lifecycle_mutex;
  std::mutex window_mutex;
  ANativeWindow* window = nullptr;
  bool is_streaming = false;
  std::atomic<bool> streaming_active{false};

  std::atomic<bool> event_thread_stop{false};
  std::thread event_thread;

  /** Starts the libusb event pump required when uvc_init uses an external usb_ctx. */
  void startEventThread() {
    event_thread_stop.store(false, std::memory_order_release);
    event_thread = std::thread([this]() {
      while (!event_thread_stop.load(std::memory_order_acquire)) {
        struct timeval tv {};
        tv.tv_sec = 0;
        tv.tv_usec = 100000;  // 100 ms poll window; interrupted early on teardown.
        int completed = 0;
        const int r = libusb_handle_events_timeout_completed(usb_ctx, &tv, &completed);
        if (r < 0 && r != LIBUSB_ERROR_INTERRUPTED) {
          std::this_thread::sleep_for(std::chrono::milliseconds(10));
        }
      }
    });
  }

  /** Stops the libusb event pump and joins its thread cleanly. */
  void stopEventThread() {
    event_thread_stop.store(true, std::memory_order_release);
    if (usb_ctx != nullptr) {
      libusb_interrupt_event_handler(usb_ctx);
    }
    if (event_thread.joinable()) {
      event_thread.join();
    }
  }

  /** Stops active UVC streaming and releases the bound ANativeWindow idempotently. */
  void stopStreamingLocked() {
    streaming_active.store(false, std::memory_order_release);
    if (is_streaming && devh != nullptr) {
      // uvc_stop_streaming cancels USB transfers (completed by event_thread) and joins
      // libuvc's callback thread before returning. window_mutex is NOT held here.
      uvc_stop_streaming(devh);
      is_streaming = false;
    }
    std::lock_guard<std::mutex> win_lock(window_mutex);
    if (window != nullptr) {
      ANativeWindow_release(window);
      window = nullptr;
    }
  }

  /** Tears down streaming, USB event pump, libuvc, and libusb handles cleanly. */
  void closeAll() {
    std::lock_guard<std::mutex> lock(lifecycle_mutex);
    stopStreamingLocked();
    stopEventThread();
    if (devh != nullptr) {
      uvc_close(devh);
      devh = nullptr;
    }
    if (uvc_ctx != nullptr) {
      uvc_exit(uvc_ctx);
      uvc_ctx = nullptr;
    }
    if (usb_ctx != nullptr) {
      libusb_exit(usb_ctx);
      usb_ctx = nullptr;
    }
  }

  ~UvcSession() { closeAll(); }
};

std::mutex g_sessions_mutex;
std::atomic<int64_t> g_next_handle{1};
std::unordered_map<int64_t, std::shared_ptr<UvcSession>> g_sessions;

std::shared_ptr<UvcSession> findSession(jlong handle) {
  if (handle <= 0) {
    return nullptr;
  }
  std::lock_guard<std::mutex> lock(g_sessions_mutex);
  auto it = g_sessions.find(static_cast<int64_t>(handle));
  if (it == g_sessions.end()) {
    return nullptr;
  }
  return it->second;
}

void onUvcFrame(uvc_frame_t* frame, void* user_ptr) {
  auto* session = static_cast<UvcSession*>(user_ptr);
  if (session == nullptr || frame == nullptr || frame->data == nullptr ||
      frame->data_bytes == 0) {
    return;
  }
  if (!session->streaming_active.load(std::memory_order_acquire)) {
    return;
  }

  const int32_t target_w = session->mode.width;
  const int32_t target_h = session->mode.height;
  if (target_w <= 0 || target_h <= 0 || target_w > 16384 || target_h > 16384) {
    return;
  }
  if ((frame->width > 0U && static_cast<int32_t>(frame->width) != target_w) ||
      (frame->height > 0U && static_cast<int32_t>(frame->height) != target_h)) {
    return;
  }

  const int32_t staging_stride = target_w * 4;
  const size_t staging_bytes =
      static_cast<size_t>(staging_stride) * static_cast<size_t>(target_h);
  if (session->staging_rgba.size() < staging_bytes) {
    session->staging_rgba.resize(staging_bytes);
  }

  UvcPixelFormat frame_fmt = session->mode.format;
  if (frame->frame_format == UVC_FRAME_FORMAT_MJPEG) {
    frame_fmt = UvcPixelFormat::kMjpeg;
  } else if (frame->frame_format == UVC_FRAME_FORMAT_YUYV) {
    frame_fmt = UvcPixelFormat::kYuy2;
  }

  const int32_t src_stride = static_cast<int32_t>(frame->step);
  const bool decoded = session->decoder.decodeFrameToRgba(
      frame_fmt,
      static_cast<const uint8_t*>(frame->data),
      frame->data_bytes,
      target_w,
      target_h,
      src_stride,
      session->staging_rgba.data(),
      staging_stride,
      staging_bytes);
  if (!decoded) {
    return;
  }

  std::lock_guard<std::mutex> win_lock(session->window_mutex);
  if (session->window == nullptr || !session->streaming_active.load(std::memory_order_acquire)) {
    return;
  }

  ANativeWindow_Buffer out_buffer{};
  if (ANativeWindow_lock(session->window, &out_buffer, nullptr) != 0) {
    return;
  }

  const bool format_is_rgba32 = out_buffer.format == WINDOW_FORMAT_RGBA_8888 ||
                                out_buffer.format == WINDOW_FORMAT_RGBX_8888;
  if (format_is_rgba32 && out_buffer.bits != nullptr && out_buffer.width > 0 &&
      out_buffer.height > 0 && out_buffer.stride > 0) {
    const int32_t copy_w = std::min({target_w, out_buffer.width, out_buffer.stride});
    const int32_t copy_h = std::min(target_h, out_buffer.height);
    const size_t row_bytes = static_cast<size_t>(copy_w) * 4U;
    const size_t dst_stride_bytes = static_cast<size_t>(out_buffer.stride) * 4U;
    auto* dst = static_cast<uint8_t*>(out_buffer.bits);
    const uint8_t* src = session->staging_rgba.data();
    for (int32_t y = 0; y < copy_h; ++y) {
      std::memcpy(dst + static_cast<size_t>(y) * dst_stride_bytes,
                  src + static_cast<size_t>(y) * static_cast<size_t>(staging_stride),
                  row_bytes);
    }
  }

  ANativeWindow_unlockAndPost(session->window);
}

}  // namespace

extern "C" {

JNIEXPORT jlongArray JNICALL
Java_io_waddlebot_gazer_pipeline_sources_JniUvcNativeBridge_nativeOpen(
    JNIEnv* env,
    jobject /*thiz*/,
    jint fd,
    jint width,
    jint height,
    jint fps) {
  if (fd < 0) {
    __android_log_print(ANDROID_LOG_WARN, kLogTag, "nativeOpen rejected invalid fd=%d", fd);
    return makeOpenResult(env, kStatusOpenFailed, 0, 0, 0, 0, 0);
  }

  // Disable sysfs/usbfs enumeration on Android where only UsbManager-granted fds are accessible.
  libusb_set_option(nullptr, LIBUSB_OPTION_NO_DEVICE_DISCOVERY);

  libusb_context* usb_ctx = nullptr;
  const int usb_err = libusb_init(&usb_ctx);
  if (usb_err != LIBUSB_SUCCESS || usb_ctx == nullptr) {
    __android_log_print(ANDROID_LOG_ERROR, kLogTag, "libusb_init failed: %d", usb_err);
    return makeOpenResult(env, kStatusOpenFailed, 0, 0, 0, 0, 0);
  }

  uvc_context_t* uvc_ctx = nullptr;
  const uvc_error_t uvc_init_err = uvc_init(&uvc_ctx, usb_ctx);
  if (uvc_init_err != UVC_SUCCESS || uvc_ctx == nullptr) {
    __android_log_print(ANDROID_LOG_ERROR, kLogTag, "uvc_init failed: %d", uvc_init_err);
    libusb_exit(usb_ctx);
    return makeOpenResult(env, kStatusOpenFailed, 0, 0, 0, 0, 0);
  }

  uvc_device_handle_t* devh = nullptr;
  const uvc_error_t wrap_err = uvc_wrap(static_cast<int>(fd), uvc_ctx, &devh);
  if (wrap_err != UVC_SUCCESS || devh == nullptr) {
    __android_log_print(ANDROID_LOG_ERROR, kLogTag, "uvc_wrap failed: %d", wrap_err);
    uvc_exit(uvc_ctx);
    libusb_exit(usb_ctx);
    return makeOpenResult(env, kStatusOpenFailed, 0, 0, 0, 0, 0);
  }

  const std::vector<UvcModeCandidate> candidates =
      collectCandidates(devh, static_cast<int32_t>(fps));
  const std::vector<UvcNegotiatedMode> ranked = gazer::uvc::rankUvcCandidates(
      candidates,
      static_cast<int32_t>(width),
      static_cast<int32_t>(height),
      static_cast<int32_t>(fps));

  uvc_stream_ctrl_t ctrl{};
  std::optional<UvcNegotiatedMode> selected;
  for (const UvcNegotiatedMode& candidate : ranked) {
    uvc_stream_ctrl_t probe_ctrl{};
    const uvc_error_t ctrl_err = uvc_get_stream_ctrl_format_size(
        devh,
        &probe_ctrl,
        toLibuvcFrameFormat(candidate.format),
        candidate.width,
        candidate.height,
        candidate.fps);
    if (ctrl_err == UVC_SUCCESS) {
      ctrl = probe_ctrl;
      selected = candidate;
      break;
    }
  }

  if (!selected.has_value()) {
    __android_log_print(ANDROID_LOG_WARN,
                        kLogTag,
                        "no usable UVC mode negotiated for %dx%d@%d (candidates=%zu)",
                        static_cast<int>(width),
                        static_cast<int>(height),
                        static_cast<int>(fps),
                        candidates.size());
    uvc_close(devh);
    uvc_exit(uvc_ctx);
    libusb_exit(usb_ctx);
    return makeOpenResult(env, kStatusNoUsableFormat, 0, 0, 0, 0, 0);
  }

  auto session = std::make_shared<UvcSession>();
  if (!session->decoder.isInitialized()) {
    __android_log_print(ANDROID_LOG_ERROR, kLogTag, "TurboJPEG decompressor init failed");
    uvc_close(devh);
    uvc_exit(uvc_ctx);
    libusb_exit(usb_ctx);
    return makeOpenResult(env, kStatusOpenFailed, 0, 0, 0, 0, 0);
  }

  // Allocate JNI result array BEFORE publishing the session or starting its thread so
  // an OutOfMemoryError here cannot leak a live USB session or background event thread.
  jlongArray result = env->NewLongArray(6);
  if (result == nullptr || env->ExceptionCheck()) {
    uvc_close(devh);
    uvc_exit(uvc_ctx);
    libusb_exit(usb_ctx);
    return nullptr;
  }

  session->usb_ctx = usb_ctx;
  session->uvc_ctx = uvc_ctx;
  session->devh = devh;
  session->stream_ctrl = ctrl;
  session->mode = *selected;
  session->startEventThread();

  const int64_t handle = g_next_handle.fetch_add(1, std::memory_order_relaxed);
  {
    std::lock_guard<std::mutex> lock(g_sessions_mutex);
    g_sessions.emplace(handle, session);
  }

  __android_log_print(ANDROID_LOG_INFO,
                      kLogTag,
                      "nativeOpen negotiated %dx%d@%d fmt=%d (exact=%d)",
                      selected->width,
                      selected->height,
                      selected->fps,
                      static_cast<int>(selected->format),
                      selected->exact_match ? 1 : 0);

  return fillOpenResult(env,
                        result,
                        kStatusOk,
                        static_cast<jlong>(handle),
                        static_cast<jlong>(selected->width),
                        static_cast<jlong>(selected->height),
                        static_cast<jlong>(selected->fps),
                        static_cast<jlong>(selected->format));
}

JNIEXPORT jint JNICALL
Java_io_waddlebot_gazer_pipeline_sources_JniUvcNativeBridge_nativeStartStreaming(
    JNIEnv* env,
    jobject /*thiz*/,
    jlong handle,
    jobject surface) {
  if (handle <= 0 || surface == nullptr) {
    return -1;
  }

  const std::shared_ptr<UvcSession> session = findSession(handle);
  if (!session) {
    return -1;
  }

  ANativeWindow* window = ANativeWindow_fromSurface(env, surface);
  if (window == nullptr) {
    __android_log_print(ANDROID_LOG_ERROR, kLogTag, "ANativeWindow_fromSurface failed");
    return -1;
  }

  std::lock_guard<std::mutex> lock(session->lifecycle_mutex);
  if (session->devh == nullptr) {
    ANativeWindow_release(window);
    return -1;
  }

  if (session->is_streaming) {
    session->stopStreamingLocked();
  }

  if (ANativeWindow_setBuffersGeometry(
          window, session->mode.width, session->mode.height, WINDOW_FORMAT_RGBA_8888) != 0) {
    __android_log_print(ANDROID_LOG_ERROR, kLogTag, "ANativeWindow_setBuffersGeometry failed");
    ANativeWindow_release(window);
    return -1;
  }

  {
    std::lock_guard<std::mutex> win_lock(session->window_mutex);
    session->window = window;
  }
  session->streaming_active.store(true, std::memory_order_release);

  const uvc_error_t start_err =
      uvc_start_streaming(session->devh, &session->stream_ctrl, &onUvcFrame, session.get(), 0);
  if (start_err != UVC_SUCCESS) {
    __android_log_print(ANDROID_LOG_ERROR, kLogTag, "uvc_start_streaming failed: %d", start_err);
    session->streaming_active.store(false, std::memory_order_release);
    std::lock_guard<std::mutex> win_lock(session->window_mutex);
    if (session->window != nullptr) {
      ANativeWindow_release(session->window);
      session->window = nullptr;
    }
    return -1;
  }

  session->is_streaming = true;
  return 0;
}

JNIEXPORT void JNICALL
Java_io_waddlebot_gazer_pipeline_sources_JniUvcNativeBridge_nativeStopStreaming(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  const std::shared_ptr<UvcSession> session = findSession(handle);
  if (!session) {
    return;
  }
  std::lock_guard<std::mutex> lock(session->lifecycle_mutex);
  session->stopStreamingLocked();
}

JNIEXPORT void JNICALL
Java_io_waddlebot_gazer_pipeline_sources_JniUvcNativeBridge_nativeClose(
    JNIEnv* /*env*/,
    jobject /*thiz*/,
    jlong handle) {
  if (handle <= 0) {
    return;
  }
  std::shared_ptr<UvcSession> session;
  {
    std::lock_guard<std::mutex> lock(g_sessions_mutex);
    auto it = g_sessions.find(static_cast<int64_t>(handle));
    if (it == g_sessions.end()) {
      return;
    }
    session = std::move(it->second);
    g_sessions.erase(it);
  }
  session->closeAll();
}

}  // extern "C"
