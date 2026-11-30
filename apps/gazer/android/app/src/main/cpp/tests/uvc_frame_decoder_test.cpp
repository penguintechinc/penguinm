#include "uvc_frame_decoder.h"

#include <gtest/gtest.h>
#include <turbojpeg.h>

#include <cstdint>
#include <utility>
#include <vector>

namespace gazer::uvc {
namespace {

/** Compresses a solid [R, G, B, A] image into a real JPEG byte buffer via TurboJPEG 3. */
std::vector<uint8_t> encodeSolidRgbaToJpeg(int32_t width,
                                           int32_t height,
                                           uint8_t r,
                                           uint8_t g,
                                           uint8_t b) {
  std::vector<uint8_t> rgba(static_cast<size_t>(width) * static_cast<size_t>(height) * 4U);
  for (size_t i = 0; i < rgba.size(); i += 4U) {
    rgba[i + 0] = r;
    rgba[i + 1] = g;
    rgba[i + 2] = b;
    rgba[i + 3] = 255;
  }

  tjhandle compressor = tj3Init(TJINIT_COMPRESS);
  EXPECT_NE(compressor, nullptr);
  EXPECT_EQ(tj3Set(compressor, TJPARAM_SUBSAMP, TJSAMP_422), 0);
  EXPECT_EQ(tj3Set(compressor, TJPARAM_QUALITY, 95), 0);

  unsigned char* jpeg_buf = nullptr;
  size_t jpeg_size = 0;
  EXPECT_EQ(tj3Compress8(compressor,
                         rgba.data(),
                         width,
                         width * 4,
                         height,
                         TJPF_RGBA,
                         &jpeg_buf,
                         &jpeg_size),
            0);

  std::vector<uint8_t> out;
  if (jpeg_buf != nullptr && jpeg_size > 0) {
    out.assign(jpeg_buf, jpeg_buf + jpeg_size);
    tj3Free(jpeg_buf);
  }
  tj3Destroy(compressor);
  return out;
}

/** Builds a solid packed YUY2 (Y0 U Y1 V) buffer with optional row stride padding. */
std::vector<uint8_t> makeSolidYuy2(int32_t width,
                                   int32_t height,
                                   int32_t src_stride_bytes,
                                   uint8_t y_val,
                                   uint8_t u_val,
                                   uint8_t v_val) {
  const int32_t min_stride = ((width + 1) / 2) * 4;
  const int32_t stride = src_stride_bytes > 0 ? src_stride_bytes : min_stride;
  std::vector<uint8_t> buf(static_cast<size_t>(stride) * static_cast<size_t>(height), 0x00);
  for (int32_t row = 0; row < height; ++row) {
    uint8_t* row_ptr = buf.data() + static_cast<size_t>(row) * static_cast<size_t>(stride);
    for (int32_t x = 0; x < min_stride; x += 4) {
      row_ptr[x + 0] = y_val;
      row_ptr[x + 1] = u_val;
      row_ptr[x + 2] = y_val;
      row_ptr[x + 3] = v_val;
    }
  }
  return buf;
}

TEST(UvcFrameDecoderTest, MoveSemanticsAndMovedFromGuard) {
  UvcFrameDecoder first;
  ASSERT_TRUE(first.isInitialized());

  UvcFrameDecoder moved_ctor(std::move(first));
  EXPECT_TRUE(moved_ctor.isInitialized());
  EXPECT_FALSE(first.isInitialized());

  UvcFrameDecoder moved_assign;
  ASSERT_TRUE(moved_assign.isInitialized());
  moved_assign = std::move(moved_ctor);
  EXPECT_TRUE(moved_assign.isInitialized());
  EXPECT_FALSE(moved_ctor.isInitialized());

  // Self-move guard leaves the decoder intact.
  UvcFrameDecoder* self_ptr = &moved_assign;
  moved_assign = std::move(*self_ptr);
  EXPECT_TRUE(moved_assign.isInitialized());

  // Moved-from decoder fails cleanly rather than crashing.
  const std::vector<uint8_t> jpeg = encodeSolidRgbaToJpeg(16, 16, 255, 0, 0);
  std::vector<uint8_t> out(16U * 16U * 4U, 0);
  EXPECT_FALSE(first.decodeMjpegToRgba(
      jpeg.data(), jpeg.size(), 16, 16, out.data(), 16 * 4, out.size()));
}

TEST(UvcFrameDecoderTest, DecodesMjpegExactRgbaByteOrderForPrimaryColors) {
  UvcFrameDecoder decoder;
  ASSERT_TRUE(decoder.isInitialized());

  constexpr int32_t kWidth = 16;
  constexpr int32_t kHeight = 16;
  constexpr int32_t kStride = kWidth * 4;
  std::vector<uint8_t> out(static_cast<size_t>(kStride) * kHeight, 0);

  // Pure Red -> memory layout [R>220, G<30, B<30, A==255].
  const std::vector<uint8_t> red_jpeg = encodeSolidRgbaToJpeg(kWidth, kHeight, 255, 0, 0);
  ASSERT_TRUE(decoder.decodeFrameToRgba(UvcPixelFormat::kMjpeg,
                                        red_jpeg.data(),
                                        red_jpeg.size(),
                                        kWidth,
                                        kHeight,
                                        0,
                                        out.data(),
                                        kStride,
                                        out.size()));
  EXPECT_GT(out[0], 220);
  EXPECT_LT(out[1], 30);
  EXPECT_LT(out[2], 30);
  EXPECT_EQ(out[3], 255);

  // Pure Green -> memory layout [R<30, G>220, B<30, A==255].
  const std::vector<uint8_t> green_jpeg = encodeSolidRgbaToJpeg(kWidth, kHeight, 0, 255, 0);
  ASSERT_TRUE(decoder.decodeMjpegToRgba(
      green_jpeg.data(), green_jpeg.size(), kWidth, kHeight, out.data(), kStride, out.size()));
  EXPECT_LT(out[0], 30);
  EXPECT_GT(out[1], 220);
  EXPECT_LT(out[2], 30);
  EXPECT_EQ(out[3], 255);

  // Pure Blue -> memory layout [R<30, G<30, B>220, A==255].
  const std::vector<uint8_t> blue_jpeg = encodeSolidRgbaToJpeg(kWidth, kHeight, 0, 0, 255);
  ASSERT_TRUE(decoder.decodeMjpegToRgba(
      blue_jpeg.data(), blue_jpeg.size(), kWidth, kHeight, out.data(), kStride, out.size()));
  EXPECT_LT(out[0], 30);
  EXPECT_LT(out[1], 30);
  EXPECT_GT(out[2], 220);
  EXPECT_EQ(out[3], 255);
}

TEST(UvcFrameDecoderTest, DecodesMjpegWithPaddedStridePreservingCanaries) {
  UvcFrameDecoder decoder;
  constexpr int32_t kWidth = 16;
  constexpr int32_t kHeight = 8;
  constexpr int32_t kStride = kWidth * 4 + 32;  // 8-pixel GPU alignment padding.
  constexpr uint8_t kCanary = 0xAB;

  const std::vector<uint8_t> red_jpeg = encodeSolidRgbaToJpeg(kWidth, kHeight, 255, 0, 0);
  std::vector<uint8_t> out(static_cast<size_t>(kStride) * kHeight, kCanary);

  ASSERT_TRUE(decoder.decodeMjpegToRgba(
      red_jpeg.data(), red_jpeg.size(), kWidth, kHeight, out.data(), kStride, out.size()));

  for (int32_t row = 0; row < kHeight; ++row) {
    const size_t row_off = static_cast<size_t>(row) * static_cast<size_t>(kStride);
    EXPECT_GT(out[row_off + 0], 220);
    EXPECT_LT(out[row_off + 1], 30);
    EXPECT_LT(out[row_off + 2], 30);
    EXPECT_EQ(out[row_off + 3], 255);
    for (int32_t pad = kWidth * 4; pad < kStride; ++pad) {
      EXPECT_EQ(out[row_off + static_cast<size_t>(pad)], kCanary);
    }
  }
}

TEST(UvcFrameDecoderTest, RejectsInvalidAndCorruptMjpegInputs) {
  UvcFrameDecoder decoder;
  const std::vector<uint8_t> valid_jpeg = encodeSolidRgbaToJpeg(16, 16, 255, 0, 0);
  std::vector<uint8_t> out(16U * 16U * 4U, 0);

  // Null / zero inputs.
  EXPECT_FALSE(decoder.decodeMjpegToRgba(nullptr, 10, 16, 16, out.data(), 64, out.size()));
  EXPECT_FALSE(decoder.decodeMjpegToRgba(valid_jpeg.data(), 0, 16, 16, out.data(), 64, out.size()));
  EXPECT_FALSE(decoder.decodeMjpegToRgba(valid_jpeg.data(), valid_jpeg.size(), 16, 16, nullptr, 64, out.size()));
  EXPECT_FALSE(decoder.decodeMjpegToRgba(valid_jpeg.data(), valid_jpeg.size(), 0, 16, out.data(), 64, out.size()));
  EXPECT_FALSE(decoder.decodeMjpegToRgba(valid_jpeg.data(), valid_jpeg.size(), 16, 16, out.data(), 32, out.size()));
  EXPECT_FALSE(decoder.decodeMjpegToRgba(valid_jpeg.data(), valid_jpeg.size(), 16, 16, out.data(), 64, 16));

  // Dimension mismatch against JPEG header.
  std::vector<uint8_t> large_out(32U * 32U * 4U, 0);
  EXPECT_FALSE(decoder.decodeMjpegToRgba(
      valid_jpeg.data(), valid_jpeg.size(), 32, 16, large_out.data(), 32 * 4, large_out.size()));
  EXPECT_FALSE(decoder.decodeMjpegToRgba(
      valid_jpeg.data(), valid_jpeg.size(), 16, 32, large_out.data(), 16 * 4, large_out.size()));

  // Garbage bytes (header failure).
  const std::vector<uint8_t> garbage = {0x00, 0x01, 0x02, 0x03, 0x04, 0x05};
  EXPECT_FALSE(decoder.decodeMjpegToRgba(
      garbage.data(), garbage.size(), 16, 16, out.data(), 64, out.size()));

  // Valid header but truncated scan payload (JWRN_JPEG_EOF -> still rejected fail-closed).
  ASSERT_GT(valid_jpeg.size(), 24U);
  std::vector<uint8_t> truncated(valid_jpeg.begin(), valid_jpeg.end() - 16);
  EXPECT_FALSE(decoder.decodeMjpegToRgba(
      truncated.data(), truncated.size(), 16, 16, out.data(), 64, out.size()));
}

TEST(UvcFrameDecoderTest, ToleratesBenignHardwareMjpegExtraneousMarkerPadding) {
  UvcFrameDecoder decoder;
  constexpr int32_t kWidth = 16;
  constexpr int32_t kHeight = 16;
  constexpr int32_t kStride = kWidth * 4;

  // Inject extraneous zero bytes right after SOI (FF D8) before the next marker,
  // reproducing MacroSilicon MS2109/MS2130 UVC hardware MJPEG frames (JWRN_EXTRANEOUS_DATA).
  const std::vector<uint8_t> clean_jpeg = encodeSolidRgbaToJpeg(kWidth, kHeight, 255, 0, 0);
  ASSERT_GT(clean_jpeg.size(), 4U);
  ASSERT_EQ(clean_jpeg[0], 0xFF);
  ASSERT_EQ(clean_jpeg[1], 0xD8);

  std::vector<uint8_t> padded_jpeg;
  padded_jpeg.reserve(clean_jpeg.size() + 4U);
  padded_jpeg.push_back(clean_jpeg[0]);
  padded_jpeg.push_back(clean_jpeg[1]);
  padded_jpeg.push_back(0x00);
  padded_jpeg.push_back(0x00);
  padded_jpeg.push_back(0x00);
  padded_jpeg.push_back(0x00);
  padded_jpeg.insert(padded_jpeg.end(), clean_jpeg.begin() + 2, clean_jpeg.end());

  std::vector<uint8_t> out(static_cast<size_t>(kStride) * kHeight, 0);
  ASSERT_TRUE(decoder.decodeMjpegToRgba(
      padded_jpeg.data(), padded_jpeg.size(), kWidth, kHeight, out.data(), kStride, out.size()));
  EXPECT_GT(out[0], 220);
  EXPECT_LT(out[1], 30);
  EXPECT_LT(out[2], 30);
  EXPECT_EQ(out[3], 255);
}

TEST(UvcFrameDecoderTest, DecodesYuy2ExactRgbaByteOrderMatchingMjpeg) {
  UvcFrameDecoder decoder;
  constexpr int32_t kWidth = 8;
  constexpr int32_t kHeight = 4;
  constexpr int32_t kStride = kWidth * 4;
  std::vector<uint8_t> out(static_cast<size_t>(kStride) * kHeight, 0);

  // BT.601 studio-swing Red: Y=82, U=90, V=240 -> [R>220, G<30, B<30, A==255].
  const std::vector<uint8_t> red_yuy2 = makeSolidYuy2(kWidth, kHeight, 0, 82, 90, 240);
  ASSERT_TRUE(decoder.decodeFrameToRgba(UvcPixelFormat::kYuy2,
                                        red_yuy2.data(),
                                        red_yuy2.size(),
                                        kWidth,
                                        kHeight,
                                        0,
                                        out.data(),
                                        kStride,
                                        out.size()));
  EXPECT_GT(out[0], 220);
  EXPECT_LT(out[1], 30);
  EXPECT_LT(out[2], 30);
  EXPECT_EQ(out[3], 255);

  // BT.601 Green: Y=145, U=54, V=34 -> [R<30, G>220, B<30, A==255].
  const std::vector<uint8_t> green_yuy2 = makeSolidYuy2(kWidth, kHeight, 0, 145, 54, 34);
  ASSERT_TRUE(decoder.decodeYuy2ToRgba(
      green_yuy2.data(), green_yuy2.size(), kWidth, kHeight, 0, out.data(), kStride, out.size()));
  EXPECT_LT(out[0], 30);
  EXPECT_GT(out[1], 220);
  EXPECT_LT(out[2], 30);
  EXPECT_EQ(out[3], 255);

  // BT.601 Blue: Y=41, U=240, V=110 -> [R<30, G<30, B>220, A==255].
  const std::vector<uint8_t> blue_yuy2 = makeSolidYuy2(kWidth, kHeight, 0, 41, 240, 110);
  ASSERT_TRUE(decoder.decodeYuy2ToRgba(
      blue_yuy2.data(), blue_yuy2.size(), kWidth, kHeight, 0, out.data(), kStride, out.size()));
  EXPECT_LT(out[0], 30);
  EXPECT_LT(out[1], 30);
  EXPECT_GT(out[2], 220);
  EXPECT_EQ(out[3], 255);

  // White & Black checks.
  const std::vector<uint8_t> white_yuy2 = makeSolidYuy2(kWidth, kHeight, 0, 235, 128, 128);
  ASSERT_TRUE(decoder.decodeYuy2ToRgba(
      white_yuy2.data(), white_yuy2.size(), kWidth, kHeight, 0, out.data(), kStride, out.size()));
  EXPECT_GT(out[0], 245);
  EXPECT_GT(out[1], 245);
  EXPECT_GT(out[2], 245);
  EXPECT_EQ(out[3], 255);
}

TEST(UvcFrameDecoderTest, DecodesYuy2WithPaddedSourceAndDestinationStrides) {
  UvcFrameDecoder decoder;
  constexpr int32_t kWidth = 6;
  constexpr int32_t kHeight = 4;
  constexpr int32_t kSrcStride = kWidth * 2 + 8;
  constexpr int32_t kDstStride = kWidth * 4 + 16;
  constexpr uint8_t kCanary = 0xCD;

  const std::vector<uint8_t> red_yuy2 = makeSolidYuy2(kWidth, kHeight, kSrcStride, 82, 90, 240);
  std::vector<uint8_t> out(static_cast<size_t>(kDstStride) * kHeight, kCanary);

  ASSERT_TRUE(decoder.decodeYuy2ToRgba(red_yuy2.data(),
                                       red_yuy2.size(),
                                       kWidth,
                                       kHeight,
                                       kSrcStride,
                                       out.data(),
                                       kDstStride,
                                       out.size()));
  for (int32_t row = 0; row < kHeight; ++row) {
    const size_t row_off = static_cast<size_t>(row) * static_cast<size_t>(kDstStride);
    EXPECT_GT(out[row_off + 0], 220);
    EXPECT_LT(out[row_off + 1], 30);
    EXPECT_LT(out[row_off + 2], 30);
    EXPECT_EQ(out[row_off + 3], 255);
    for (int32_t pad = kWidth * 4; pad < kDstStride; ++pad) {
      EXPECT_EQ(out[row_off + static_cast<size_t>(pad)], kCanary);
    }
  }
}

TEST(UvcFrameDecoderTest, RejectsInvalidYuy2AndUnknownFormatDispatch) {
  UvcFrameDecoder decoder;
  const std::vector<uint8_t> red_yuy2 = makeSolidYuy2(8, 4, 0, 82, 90, 240);
  std::vector<uint8_t> out(8U * 4U * 4U, 0);

  EXPECT_FALSE(decoder.decodeYuy2ToRgba(nullptr, 64, 8, 4, 16, out.data(), 32, out.size()));
  EXPECT_FALSE(decoder.decodeYuy2ToRgba(red_yuy2.data(), 0, 8, 4, 16, out.data(), 32, out.size()));
  EXPECT_FALSE(decoder.decodeYuy2ToRgba(red_yuy2.data(), red_yuy2.size(), 8, 4, 16, nullptr, 32, out.size()));
  EXPECT_FALSE(decoder.decodeYuy2ToRgba(red_yuy2.data(), red_yuy2.size(), 0, 4, 16, out.data(), 32, out.size()));
  EXPECT_FALSE(decoder.decodeYuy2ToRgba(red_yuy2.data(), red_yuy2.size(), 8, 4, 8, out.data(), 32, out.size()));
  EXPECT_FALSE(decoder.decodeYuy2ToRgba(red_yuy2.data(), 16, 8, 4, 16, out.data(), 32, out.size()));
  EXPECT_FALSE(decoder.decodeYuy2ToRgba(red_yuy2.data(), red_yuy2.size(), 8, 4, 16, out.data(), 16, out.size()));
  EXPECT_FALSE(decoder.decodeYuy2ToRgba(red_yuy2.data(), red_yuy2.size(), 8, 4, 16, out.data(), 32, 16));

  EXPECT_FALSE(decoder.decodeFrameToRgba(static_cast<UvcPixelFormat>(99),
                                         red_yuy2.data(),
                                         red_yuy2.size(),
                                         8,
                                         4,
                                         16,
                                         out.data(),
                                         32,
                                         out.size()));
}

}  // namespace
}  // namespace gazer::uvc
