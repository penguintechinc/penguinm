#ifndef GAZER_UVC_FRAME_DECODER_H_
#define GAZER_UVC_FRAME_DECODER_H_

#include <cstddef>
#include <cstdint>

#include "uvc_format_negotiator.h"

namespace gazer::uvc {

/**
 * Decodes raw UVC frames (MJPEG via libjpeg-turbo TurboJPEG 3 and YUY2 via libyuv)
 * into packed 8-bit RGBA ([R, G, B, A] byte order in memory, matching Android
 * WINDOW_FORMAT_RGBA_8888) respecting destination row stride padding.
 */
class UvcFrameDecoder {
 public:
  /** Initializes a reusable TurboJPEG 3 decompressor instance. */
  UvcFrameDecoder();

  /** Releases the underlying TurboJPEG handle. */
  ~UvcFrameDecoder();

  UvcFrameDecoder(const UvcFrameDecoder&) = delete;
  UvcFrameDecoder& operator=(const UvcFrameDecoder&) = delete;

  /** Moves ownership of the underlying TurboJPEG decompressor handle. */
  UvcFrameDecoder(UvcFrameDecoder&& other) noexcept;

  /** Move-assigns ownership of the underlying TurboJPEG decompressor handle. */
  UvcFrameDecoder& operator=(UvcFrameDecoder&& other) noexcept;

  /** Returns true when the internal TurboJPEG decompressor is ready for use. */
  bool isInitialized() const noexcept;

  /**
   * Decodes an MJPEG buffer into [R, G, B, A] bytes using tj3DecompressHeader +
   * tj3Decompress8(..., TJPF_RGBA). Rejects dimension mismatches and corrupt inputs.
   */
  bool decodeMjpegToRgba(const uint8_t* src,
                         size_t src_bytes,
                         int32_t expected_width,
                         int32_t expected_height,
                         uint8_t* dst_rgba,
                         int32_t dst_stride_bytes,
                         size_t dst_buffer_bytes);

  /**
   * Decodes a packed YUY2 (Y0 U Y1 V) frame into [R, G, B, A] bytes using libyuv
   * YUY2ToARGB + in-place ARGBToABGR while respecting source and destination strides.
   */
  bool decodeYuy2ToRgba(const uint8_t* src,
                        size_t src_bytes,
                        int32_t width,
                        int32_t height,
                        int32_t src_stride_bytes,
                        uint8_t* dst_rgba,
                        int32_t dst_stride_bytes,
                        size_t dst_buffer_bytes) const;

  /**
   * Dispatches frame decoding for either MJPEG or YUY2 into [R, G, B, A] memory.
   * Returns false on invalid arguments, unsupported format, or decode failure.
   */
  bool decodeFrameToRgba(UvcPixelFormat format,
                         const uint8_t* src,
                         size_t src_bytes,
                         int32_t width,
                         int32_t height,
                         int32_t src_stride_bytes,
                         uint8_t* dst_rgba,
                         int32_t dst_stride_bytes,
                         size_t dst_buffer_bytes);

 private:
  void* tj_handle_;
};

}  // namespace gazer::uvc

#endif  // GAZER_UVC_FRAME_DECODER_H_
