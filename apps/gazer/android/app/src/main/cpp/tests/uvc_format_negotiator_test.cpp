#include "uvc_format_negotiator.h"

#include <gtest/gtest.h>

#include <algorithm>
#include <cstdint>
#include <vector>

namespace gazer::uvc {
namespace {

TEST(UvcFormatNegotiatorTest, Detects16By9AspectRatios) {
  EXPECT_TRUE(isAspect16By9(1920, 1080));
  EXPECT_TRUE(isAspect16By9(1280, 720));
  EXPECT_TRUE(isAspect16By9(960, 540));
  EXPECT_TRUE(isAspect16By9(854, 480));
  EXPECT_TRUE(isAspect16By9(640, 360));
  EXPECT_TRUE(isAspect16By9(320, 180));

  EXPECT_FALSE(isAspect16By9(640, 480));
  EXPECT_FALSE(isAspect16By9(1280, 800));
  EXPECT_FALSE(isAspect16By9(1080, 1920));
  EXPECT_FALSE(isAspect16By9(0, 720));
  EXPECT_FALSE(isAspect16By9(1280, 0));
  EXPECT_FALSE(isAspect16By9(-1280, 720));
}

TEST(UvcFormatNegotiatorTest, ExtractsDiscreteIntervalsDeduplicated) {
  // Both 333333 and 333332 yield 30 fps under libuvc's (10000000 / interval) formula.
  const uint32_t intervals[] = {333333U, 166666U, 333332U, 666666U, 0U};
  const std::vector<int32_t> fps =
      extractFpsFromIntervals(intervals, 333333U, 0U, 0U, 0U, 30);
  ASSERT_EQ(fps.size(), 3U);
  EXPECT_EQ(fps[0], 30);
  EXPECT_EQ(fps[1], 60);
  EXPECT_EQ(fps[2], 15);
}

TEST(UvcFormatNegotiatorTest, EmptyDiscreteArrayFallsBackToDefaultInterval) {
  const uint32_t empty_intervals[] = {0U};
  const std::vector<int32_t> fps =
      extractFpsFromIntervals(empty_intervals, 200000U, 0U, 0U, 0U, 30);
  ASSERT_EQ(fps.size(), 1U);
  EXPECT_EQ(fps[0], 50);
}

TEST(UvcFormatNegotiatorTest, ExtractsContinuousIntervalRangeWithAndWithoutStep) {
  // Fine 100ns step (step_interval = 1): 166666 (60 fps) to 666666 (15 fps).
  const std::vector<int32_t> fps =
      extractFpsFromIntervals(nullptr, 333333U, 166666U, 666666U, 1U, 40);
  EXPECT_NE(std::find(fps.begin(), fps.end(), 40), fps.end());
  EXPECT_NE(std::find(fps.begin(), fps.end(), 60), fps.end());
  EXPECT_NE(std::find(fps.begin(), fps.end(), 30), fps.end());
  EXPECT_NE(std::find(fps.begin(), fps.end(), 15), fps.end());

  // Constrained step interval: 200000 (50 fps) to 400000 (25 fps) step 200000.
  const std::vector<int32_t> stepped =
      extractFpsFromIntervals(nullptr, 0U, 200000U, 400000U, 200000U, 0);
  EXPECT_NE(std::find(stepped.begin(), stepped.end(), 50), stepped.end());
  EXPECT_NE(std::find(stepped.begin(), stepped.end(), 25), stepped.end());
  EXPECT_EQ(std::find(stepped.begin(), stepped.end(), 30), stepped.end());

  // Broken firmware continuous range with step_interval == 0: only min_interval is safe
  // against libuvc's (interval_offset % dwFrameIntervalStep) divide-by-zero.
  const std::vector<int32_t> zero_step =
      extractFpsFromIntervals(nullptr, 0U, 166666U, 666666U, 0U, 30);
  ASSERT_EQ(zero_step.size(), 1U);
  EXPECT_EQ(zero_step[0], 60);
}

TEST(UvcFormatNegotiatorTest, ReturnsEmptyWhenNoIntervalsPresent) {
  const std::vector<int32_t> fps =
      extractFpsFromIntervals(nullptr, 0U, 0U, 0U, 0U, 30);
  EXPECT_TRUE(fps.empty());
}

TEST(UvcFormatNegotiatorTest, RejectsInvalidRequestsAndEmptyOrInvalidCandidates) {
  const std::vector<UvcModeCandidate> valid = {
      {UvcPixelFormat::kMjpeg, 1280, 720, 30},
  };
  EXPECT_FALSE(negotiateUvcFormat(valid, 0, 720, 30).has_value());
  EXPECT_FALSE(negotiateUvcFormat(valid, 1280, -1, 30).has_value());
  EXPECT_FALSE(negotiateUvcFormat(valid, 1280, 720, 0).has_value());
  EXPECT_FALSE(negotiateUvcFormat({}, 1280, 720, 30).has_value());

  const std::vector<UvcModeCandidate> invalid = {
      {UvcPixelFormat::kMjpeg, 0, 720, 30},
      {UvcPixelFormat::kYuy2, 1280, 0, 30},
      {UvcPixelFormat::kMjpeg, 1280, 720, 0},
      {static_cast<UvcPixelFormat>(99), 1280, 720, 30},
  };
  EXPECT_FALSE(negotiateUvcFormat(invalid, 1280, 720, 30).has_value());
}

TEST(UvcFormatNegotiatorTest, PrefersExactMjpegOverExactYuy2AndDeduplicates) {
  const std::vector<UvcModeCandidate> candidates = {
      {UvcPixelFormat::kYuy2, 1280, 720, 30},
      {UvcPixelFormat::kMjpeg, 1280, 720, 30},
      {UvcPixelFormat::kMjpeg, 1280, 720, 30},
      {UvcPixelFormat::kMjpeg, 1920, 1080, 60},
  };
  const std::vector<UvcNegotiatedMode> ranked =
      rankUvcCandidates(candidates, 1280, 720, 30);
  ASSERT_EQ(ranked.size(), 3U);
  EXPECT_EQ(ranked[0].format, UvcPixelFormat::kMjpeg);
  EXPECT_EQ(ranked[0].width, 1280);
  EXPECT_EQ(ranked[0].height, 720);
  EXPECT_EQ(ranked[0].fps, 30);
  EXPECT_TRUE(ranked[0].exact_match);

  EXPECT_EQ(ranked[1].format, UvcPixelFormat::kYuy2);
  EXPECT_TRUE(ranked[1].exact_match);
  EXPECT_FALSE(ranked[2].exact_match);
}

TEST(UvcFormatNegotiatorTest, FallsBackToExactYuy2WhenExactMjpegMissing) {
  const std::vector<UvcModeCandidate> candidates = {
      {UvcPixelFormat::kMjpeg, 640, 360, 30},
      {UvcPixelFormat::kYuy2, 1280, 720, 30},
  };
  const std::optional<UvcNegotiatedMode> chosen =
      negotiateUvcFormat(candidates, 1280, 720, 30);
  ASSERT_TRUE(chosen.has_value());
  EXPECT_EQ(chosen->format, UvcPixelFormat::kYuy2);
  EXPECT_EQ(chosen->width, 1280);
  EXPECT_EQ(chosen->height, 720);
  EXPECT_EQ(chosen->fps, 30);
  EXPECT_TRUE(chosen->exact_match);
}

TEST(UvcFormatNegotiatorTest, FallbackPrefers16By9AndAtOrBelowRequestedSize) {
  const std::vector<UvcModeCandidate> candidates = {
      {UvcPixelFormat::kMjpeg, 1280, 800, 30},   // 16:10, larger height
      {UvcPixelFormat::kMjpeg, 1024, 768, 30},   // 4:3
      {UvcPixelFormat::kMjpeg, 1920, 1080, 30},  // 16:9, larger than requested
      {UvcPixelFormat::kMjpeg, 960, 540, 30},    // 16:9, <= requested
      {UvcPixelFormat::kMjpeg, 640, 360, 30},    // 16:9, smaller
  };
  const std::optional<UvcNegotiatedMode> chosen =
      negotiateUvcFormat(candidates, 1280, 720, 60);
  ASSERT_TRUE(chosen.has_value());
  EXPECT_FALSE(chosen->exact_match);
  EXPECT_EQ(chosen->width, 960);
  EXPECT_EQ(chosen->height, 540);
  EXPECT_EQ(chosen->fps, 30);
}

TEST(UvcFormatNegotiatorTest, FallbackSelectsSmallestAboveRequestedIfNoneFitBelow) {
  const std::vector<UvcModeCandidate> candidates = {
      {UvcPixelFormat::kMjpeg, 3840, 2160, 30},
      {UvcPixelFormat::kMjpeg, 1920, 1080, 30},
  };
  const std::optional<UvcNegotiatedMode> chosen =
      negotiateUvcFormat(candidates, 1280, 720, 30);
  ASSERT_TRUE(chosen.has_value());
  EXPECT_FALSE(chosen->exact_match);
  EXPECT_EQ(chosen->width, 1920);
  EXPECT_EQ(chosen->height, 1080);
}

TEST(UvcFormatNegotiatorTest, FallbackPicksHighestFpsAtOrBelowAndLowestFpsAbove) {
  const std::vector<UvcModeCandidate> below_candidates = {
      {UvcPixelFormat::kMjpeg, 1280, 720, 15},
      {UvcPixelFormat::kMjpeg, 1280, 720, 30},
      {UvcPixelFormat::kMjpeg, 1280, 720, 60},
  };
  const std::optional<UvcNegotiatedMode> below =
      negotiateUvcFormat(below_candidates, 1280, 720, 50);
  ASSERT_TRUE(below.has_value());
  EXPECT_EQ(below->fps, 30);

  const std::vector<UvcModeCandidate> above_candidates = {
      {UvcPixelFormat::kMjpeg, 1280, 720, 60},
      {UvcPixelFormat::kMjpeg, 1280, 720, 50},
  };
  const std::optional<UvcNegotiatedMode> above =
      negotiateUvcFormat(above_candidates, 1280, 720, 30);
  ASSERT_TRUE(above.has_value());
  EXPECT_EQ(above->fps, 50);
}

TEST(UvcFormatNegotiatorTest, FallbackPrefersMjpegOverYuy2OnTieAndBreaksDimTies) {
  const std::vector<UvcModeCandidate> format_tie = {
      {UvcPixelFormat::kYuy2, 1280, 720, 30},
      {UvcPixelFormat::kMjpeg, 1280, 720, 30},
  };
  const std::optional<UvcNegotiatedMode> chosen =
      negotiateUvcFormat(format_tie, 1280, 720, 60);
  ASSERT_TRUE(chosen.has_value());
  EXPECT_EQ(chosen->format, UvcPixelFormat::kMjpeg);

  // Equal area (480000 px), both non-16:9 and <= 1280x720: 800x600 is closer in L1 to 1280x720
  // than 1200x400 (|800-1280|+|600-720|=600 vs |1200-1280|+|400-720|=400 -> 1200x400 wins).
  const std::vector<UvcModeCandidate> area_tie = {
      {UvcPixelFormat::kMjpeg, 800, 600, 30},
      {UvcPixelFormat::kMjpeg, 1200, 400, 30},
  };
  const std::optional<UvcNegotiatedMode> area_pick =
      negotiateUvcFormat(area_tie, 1280, 720, 60);
  ASSERT_TRUE(area_pick.has_value());
  EXPECT_EQ(area_pick->width, 1200);
  EXPECT_EQ(area_pick->height, 400);

  // Symmetric square-area & L1-distance tie (600x400 vs 400x600 against 500x500):
  // deterministic tie-break prefers wider landscape width (600x400).
  const std::vector<UvcModeCandidate> sym_tie = {
      {UvcPixelFormat::kMjpeg, 400, 600, 30},
      {UvcPixelFormat::kMjpeg, 600, 400, 30},
  };
  const std::optional<UvcNegotiatedMode> sym_pick =
      negotiateUvcFormat(sym_tie, 500, 500, 60);
  ASSERT_TRUE(sym_pick.has_value());
  EXPECT_EQ(sym_pick->width, 600);
  EXPECT_EQ(sym_pick->height, 400);
}

}  // namespace
}  // namespace gazer::uvc
