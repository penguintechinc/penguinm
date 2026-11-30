#include "uvc_format_negotiator.h"

#include <algorithm>
#include <array>
#include <cstdlib>

namespace gazer::uvc {

namespace {

constexpr uint32_t kIntervalsPerSecond = 10000000U;

bool isValidFormat(UvcPixelFormat format) {
  return format == UvcPixelFormat::kMjpeg || format == UvcPixelFormat::kYuy2;
}

bool isValidCandidate(const UvcModeCandidate& c) {
  return isValidFormat(c.format) && c.width > 0 && c.height > 0 && c.fps > 0;
}

bool isExactMatch(const UvcModeCandidate& c,
                  int32_t req_w,
                  int32_t req_h,
                  int32_t req_fps) {
  return c.width == req_w && c.height == req_h && c.fps == req_fps;
}

int32_t formatPriority(UvcPixelFormat format) {
  return format == UvcPixelFormat::kMjpeg ? 0 : 1;
}

void pushUniquePositive(std::vector<int32_t>& out, int32_t fps) {
  if (fps <= 0) {
    return;
  }
  if (std::find(out.begin(), out.end(), fps) == out.end()) {
    out.push_back(fps);
  }
}

}  // namespace

bool isAspect16By9(int32_t width, int32_t height) {
  if (width <= 0 || height <= 0) {
    return false;
  }
  const int64_t lhs = static_cast<int64_t>(width) * 9;
  const int64_t rhs = static_cast<int64_t>(height) * 16;
  const int64_t diff = std::llabs(lhs - rhs);
  // Allow <= 2% deviation so common 16:9 modes like 854x480 qualify while 4:3/16:10 do not.
  return diff * 50 <= rhs;
}

std::vector<int32_t> extractFpsFromIntervals(const uint32_t* intervals,
                                             uint32_t default_interval,
                                             uint32_t min_interval,
                                             uint32_t max_interval,
                                             uint32_t step_interval,
                                             int32_t requested_fps) {
  std::vector<int32_t> result;

  if (intervals != nullptr) {
    for (const uint32_t* p = intervals; *p != 0U; ++p) {
      const int32_t fps = static_cast<int32_t>(kIntervalsPerSecond / *p);
      pushUniquePositive(result, fps);
    }
    if (!result.empty()) {
      return result;
    }
  }

  if (min_interval > 0U && max_interval >= min_interval) {
    if (step_interval == 0U) {
      // Guard against libuvc's (interval_offset % dwFrameIntervalStep) divide-by-zero when
      // broken firmware reports step_interval == 0: only min_interval (offset == 0) is safe.
      pushUniquePositive(result, static_cast<int32_t>(kIntervalsPerSecond / min_interval));
    } else {
      constexpr std::array<int32_t, 6> kStandardFps = {60, 50, 30, 25, 24, 15};
      auto tryAddContinuousFps = [&](int32_t fps) {
        if (fps <= 0) {
          return;
        }
        const uint32_t interval = kIntervalsPerSecond / static_cast<uint32_t>(fps);
        if (interval < min_interval || interval > max_interval) {
          return;
        }
        if (((interval - min_interval) % step_interval) != 0U) {
          return;
        }
        pushUniquePositive(result, static_cast<int32_t>(kIntervalsPerSecond / interval));
      };

      tryAddContinuousFps(requested_fps);
      for (int32_t fps : kStandardFps) {
        tryAddContinuousFps(fps);
      }
      pushUniquePositive(result, static_cast<int32_t>(kIntervalsPerSecond / min_interval));
      if (((max_interval - min_interval) % step_interval) == 0U) {
        pushUniquePositive(result, static_cast<int32_t>(kIntervalsPerSecond / max_interval));
      }
    }
  }

  if (default_interval > 0U) {
    pushUniquePositive(result, static_cast<int32_t>(kIntervalsPerSecond / default_interval));
  }

  return result;
}

std::vector<UvcNegotiatedMode> rankUvcCandidates(
    const std::vector<UvcModeCandidate>& candidates,
    int32_t requested_width,
    int32_t requested_height,
    int32_t requested_fps) {
  if (requested_width <= 0 || requested_height <= 0 || requested_fps <= 0) {
    return {};
  }

  std::vector<UvcModeCandidate> valid;
  valid.reserve(candidates.size());
  for (const UvcModeCandidate& c : candidates) {
    if (!isValidCandidate(c)) {
      continue;
    }
    const bool duplicate = std::any_of(
        valid.begin(), valid.end(), [&](const UvcModeCandidate& existing) {
          return existing.format == c.format && existing.width == c.width &&
                 existing.height == c.height && existing.fps == c.fps;
        });
    if (!duplicate) {
      valid.push_back(c);
    }
  }

  if (valid.empty()) {
    return {};
  }

  const int64_t req_area =
      static_cast<int64_t>(requested_width) * static_cast<int64_t>(requested_height);

  auto fallbackBetter = [&](const UvcModeCandidate& a, const UvcModeCandidate& b) -> bool {
    const bool a_exact = isExactMatch(a, requested_width, requested_height, requested_fps);
    const bool b_exact = isExactMatch(b, requested_width, requested_height, requested_fps);
    if (a_exact != b_exact) {
      return a_exact;
    }
    if (a_exact && b_exact) {
      return formatPriority(a.format) < formatPriority(b.format);
    }

    // 1. Prefer 16:9 aspect ratio modes.
    const bool a_16_9 = isAspect16By9(a.width, a.height);
    const bool b_16_9 = isAspect16By9(b.width, b.height);
    if (a_16_9 != b_16_9) {
      return a_16_9;
    }

    // 2. Prefer modes that do not exceed requested dimensions.
    const bool a_fits_size = a.width <= requested_width && a.height <= requested_height;
    const bool b_fits_size = b.width <= requested_width && b.height <= requested_height;
    if (a_fits_size != b_fits_size) {
      return a_fits_size;
    }

    // 3. Nearest total pixel area (largest <= requested, or smallest > requested).
    const int64_t a_area = static_cast<int64_t>(a.width) * static_cast<int64_t>(a.height);
    const int64_t b_area = static_cast<int64_t>(b.width) * static_cast<int64_t>(b.height);
    const int64_t a_area_dist = std::llabs(a_area - req_area);
    const int64_t b_area_dist = std::llabs(b_area - req_area);
    if (a_area_dist != b_area_dist) {
      return a_area_dist < b_area_dist;
    }

    // 4. Tie-break resolution by L1 dimension distance.
    const int64_t a_dim_dist = std::llabs(static_cast<int64_t>(a.width) - requested_width) +
                               std::llabs(static_cast<int64_t>(a.height) - requested_height);
    const int64_t b_dim_dist = std::llabs(static_cast<int64_t>(b.width) - requested_width) +
                               std::llabs(static_cast<int64_t>(b.height) - requested_height);
    if (a_dim_dist != b_dim_dist) {
      return a_dim_dist < b_dim_dist;
    }

    // 5. Prefer highest fps <= requested; if all exceed requested, prefer lowest > requested.
    const bool a_fits_fps = a.fps <= requested_fps;
    const bool b_fits_fps = b.fps <= requested_fps;
    if (a_fits_fps != b_fits_fps) {
      return a_fits_fps;
    }
    const int64_t a_fps_dist = std::llabs(static_cast<int64_t>(a.fps) - requested_fps);
    const int64_t b_fps_dist = std::llabs(static_cast<int64_t>(b.fps) - requested_fps);
    if (a_fps_dist != b_fps_dist) {
      return a_fps_dist < b_fps_dist;
    }

    // 6. Prefer MJPEG over YUY2.
    if (a.format != b.format) {
      return formatPriority(a.format) < formatPriority(b.format);
    }

    // Deterministic final tie-break.
    if (a.width != b.width) {
      return a.width > b.width;
    }
    return a.height > b.height;
  };

  std::sort(valid.begin(), valid.end(), fallbackBetter);

  std::vector<UvcNegotiatedMode> ranked;
  ranked.reserve(valid.size());
  for (const UvcModeCandidate& c : valid) {
    ranked.push_back(UvcNegotiatedMode{
        c.format,
        c.width,
        c.height,
        c.fps,
        isExactMatch(c, requested_width, requested_height, requested_fps),
    });
  }
  return ranked;
}

std::optional<UvcNegotiatedMode> negotiateUvcFormat(
    const std::vector<UvcModeCandidate>& candidates,
    int32_t requested_width,
    int32_t requested_height,
    int32_t requested_fps) {
  std::vector<UvcNegotiatedMode> ranked =
      rankUvcCandidates(candidates, requested_width, requested_height, requested_fps);
  if (ranked.empty()) {
    return std::nullopt;
  }
  return ranked.front();
}

}  // namespace gazer::uvc
