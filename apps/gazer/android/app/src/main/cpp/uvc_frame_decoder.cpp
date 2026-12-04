#include "uvc_frame_decoder.h"

#include <cstring>
#include <limits>

#include <libyuv/convert_argb.h>
#include <libyuv/convert_from_argb.h>
#include <turbojpeg.h>

namespace gazer::uvc {

namespace {

bool isBenignHardwareMjpegWarning(tjhandle handle) {
  if (tj3GetErrorCode(handle) != TJERR_WARNING) {
    return false;
  }
  const char* msg = tj3GetErrorStr(handle);
  if (msg == nullptr) {
    return false;
  }
  // Real UVC capture cards (e.g. MacroSilicon MS2109/MS2130) commonly emit extraneous
  // padding bytes before markers or non-standard JFIF/ICC/Adobe markers on valid frames.
  // Keep fail-closed rejection for truncated frames ("Premature end") and corrupt entropy
  // streams ("bad Huffman", "bad arithmetic", "resync", etc.).
  return std::strstr(msg, "extraneous bytes") != nullptr ||
         std::strstr(msg, "JFIF") != nullptr ||
         std::strstr(msg, "Adobe") != nullptr ||
         std::strstr(msg, "ICC") != nullptr;
}

bool validateDestinationBuffer(int32_t width,
                               int32_t height,
                               const uint8_t* dst_rgba,
                               int32_t dst_stride_bytes,
                               size_t dst_buffer_bytes) {
  if (dst_rgba == nullptr || width <= 0 || height <= 0 || dst_stride_bytes <= 0) {
    return false;
  }
  const int64_t min_stride = static_cast<int64_t>(width) * 4;
  if (static_cast<int64_t>(dst_stride_bytes) < min_stride) {
    return false;
  }
  const uint64_t required_bytes =
      static_cast<uint64_t>(dst_stride_bytes) * static_cast<uint64_t>(height);
  return required_bytes <= static_cast<uint64_t>(dst_buffer_bytes);
}

}  // namespace

UvcFrameDecoder::UvcFrameDecoder() : tj_handle_(tj3Init(TJINIT_DECOMPRESS)) {
  if (tj_handle_ != nullptr) {
    // Allow full decode on benign UVC hardware MJPEG warnings (e.g. extraneous marker
    // padding), then filter warning severity via isBenignHardwareMjpegWarning().
    tj3Set(static_cast<tjhandle>(tj_handle_), TJPARAM_STOPONWARNING, 0);
  }
}

UvcFrameDecoder::~UvcFrameDecoder() {
  if (tj_handle_ != nullptr) {
    tj3Destroy(static_cast<tjhandle>(tj_handle_));
    tj_handle_ = nullptr;
  }
}

UvcFrameDecoder::UvcFrameDecoder(UvcFrameDecoder&& other) noexcept
    : tj_handle_(other.tj_handle_) {
  other.tj_handle_ = nullptr;
}

UvcFrameDecoder& UvcFrameDecoder::operator=(UvcFrameDecoder&& other) noexcept {
  if (this != &other) {
    if (tj_handle_ != nullptr) {
      tj3Destroy(static_cast<tjhandle>(tj_handle_));
    }
    tj_handle_ = other.tj_handle_;
    other.tj_handle_ = nullptr;
  }
  return *this;
}

bool UvcFrameDecoder::isInitialized() const noexcept {
  return tj_handle_ != nullptr;
}

bool UvcFrameDecoder::decodeMjpegToRgba(const uint8_t* src,
                                        size_t src_bytes,
                                        int32_t expected_width,
                                        int32_t expected_height,
                                        uint8_t* dst_rgba,
                                        int32_t dst_stride_bytes,
                                        size_t dst_buffer_bytes) {
  if (tj_handle_ == nullptr || src == nullptr || src_bytes == 0) {
    return false;
  }
  if (!validateDestinationBuffer(
          expected_width, expected_height, dst_rgba, dst_stride_bytes, dst_buffer_bytes)) {
    return false;
  }

  tjhandle handle = static_cast<tjhandle>(tj_handle_);
  const int hdr_rc = tj3DecompressHeader(handle, src, src_bytes);
  if (hdr_rc != 0 && !isBenignHardwareMjpegWarning(handle)) {
    return false;
  }

  const int jpeg_width = tj3Get(handle, TJPARAM_JPEGWIDTH);
  const int jpeg_height = tj3Get(handle, TJPARAM_JPEGHEIGHT);
  if (jpeg_width != expected_width || jpeg_height != expected_height) {
    return false;
  }

  const int dec_rc =
      tj3Decompress8(handle, src, src_bytes, dst_rgba, dst_stride_bytes, TJPF_RGBA);
  return dec_rc == 0 || isBenignHardwareMjpegWarning(handle);
}

bool UvcFrameDecoder::decodeYuy2ToRgba(const uint8_t* src,
                                       size_t src_bytes,
                                       int32_t width,
                                       int32_t height,
                                       int32_t src_stride_bytes,
                                       uint8_t* dst_rgba,
                                       int32_t dst_stride_bytes,
                                       size_t dst_buffer_bytes) const {
  if (src == nullptr || src_bytes == 0) {
    return false;
  }
  if (!validateDestinationBuffer(width, height, dst_rgba, dst_stride_bytes, dst_buffer_bytes)) {
    return false;
  }

  // YUY2 packs pairs of pixels into 4 bytes (Y0 U Y1 V); guard odd widths safely.
  const int64_t min_src_stride = ((static_cast<int64_t>(width) + 1) / 2) * 4;
  if (min_src_stride > std::numeric_limits<int32_t>::max()) {
    return false;
  }
  const int32_t effective_src_stride =
      src_stride_bytes == 0 ? static_cast<int32_t>(min_src_stride) : src_stride_bytes;
  if (static_cast<int64_t>(effective_src_stride) < min_src_stride) {
    return false;
  }

  const uint64_t required_src_bytes =
      static_cast<uint64_t>(effective_src_stride) * static_cast<uint64_t>(height);
  if (required_src_bytes > static_cast<uint64_t>(src_bytes)) {
    return false;
  }

  // libyuv::YUY2ToARGB writes [B, G, R, A] in little-endian memory; convert in-place via
  // libyuv::ARGBToABGR to produce [R, G, B, A] matching TJPF_RGBA & WINDOW_FORMAT_RGBA_8888.
  if (libyuv::YUY2ToARGB(
          src, effective_src_stride, dst_rgba, dst_stride_bytes, width, height) != 0) {
    return false;
  }
  return libyuv::ARGBToABGR(
             dst_rgba, dst_stride_bytes, dst_rgba, dst_stride_bytes, width, height) == 0;
}

bool UvcFrameDecoder::decodeFrameToRgba(UvcPixelFormat format,
                                        const uint8_t* src,
                                        size_t src_bytes,
                                        int32_t width,
                                        int32_t height,
                                        int32_t src_stride_bytes,
                                        uint8_t* dst_rgba,
                                        int32_t dst_stride_bytes,
                                        size_t dst_buffer_bytes) {
  switch (format) {
    case UvcPixelFormat::kMjpeg:
      return decodeMjpegToRgba(
          src, src_bytes, width, height, dst_rgba, dst_stride_bytes, dst_buffer_bytes);
    case UvcPixelFormat::kYuy2:
      return decodeYuy2ToRgba(
          src, src_bytes, width, height, src_stride_bytes, dst_rgba, dst_stride_bytes,
          dst_buffer_bytes);
    default:
      return false;
  }
}

}  // namespace gazer::uvc
