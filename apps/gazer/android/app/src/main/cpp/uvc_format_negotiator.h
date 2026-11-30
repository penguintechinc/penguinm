#ifndef GAZER_UVC_FORMAT_NEGOTIATOR_H_
#define GAZER_UVC_FORMAT_NEGOTIATOR_H_

#include <cstdint>
#include <optional>
#include <vector>

namespace gazer::uvc {

/**
 * Pixel format codes returned across the JNI boundary.
 * Values match JniUvcNativeBridge's locked contract (1 = MJPEG, 2 = YUY2).
 */
enum class UvcPixelFormat : int32_t {
  kMjpeg = 1,
  kYuy2 = 2,
};

/**
 * One streamable video mode advertised by a UVC capture device.
 * Pure value type decoupled from libuvc/Android headers for host testing.
 */
struct UvcModeCandidate {
  UvcPixelFormat format;
  int32_t width;
  int32_t height;
  int32_t fps;
};

/**
 * Result of UVC format negotiation against a requested resolution and FPS.
 * Reports whether the selected mode was an exact match or a fallback mode.
 */
struct UvcNegotiatedMode {
  UvcPixelFormat format;
  int32_t width;
  int32_t height;
  int32_t fps;
  bool exact_match;
};

/**
 * Returns true if width x height is within ~2% of a 16:9 landscape aspect ratio.
 * Rejects non-positive dimensions and non-16:9 modes such as 4:3 or 16:10.
 */
bool isAspect16By9(int32_t width, int32_t height);

/**
 * Extracts integer frame rates (in fps) from UVC frame interval fields (100ns units).
 * Supports discrete zero-terminated interval arrays, continuous min/max/step ranges,
 * and default_interval fallback while matching libuvc's (10000000 / interval) formula.
 */
std::vector<int32_t> extractFpsFromIntervals(const uint32_t* intervals,
                                             uint32_t default_interval,
                                             uint32_t min_interval,
                                             uint32_t max_interval,
                                             uint32_t step_interval,
                                             int32_t requested_fps);

/**
 * Ranks all valid candidate modes in priority order for a given request:
 * exact MJPEG first, exact YUY2 second, then nearest supported fallback
 * (16:9 preferred, size <= requested preferred, nearest area, highest fps <= requested,
 * MJPEG preferred over YUY2 on ties).
 */
std::vector<UvcNegotiatedMode> rankUvcCandidates(
    const std::vector<UvcModeCandidate>& candidates,
    int32_t requested_width,
    int32_t requested_height,
    int32_t requested_fps);

/**
 * Selects the single highest-priority usable UVC mode for the requested geometry/fps.
 * Returns std::nullopt if the request is invalid or no valid candidates exist.
 */
std::optional<UvcNegotiatedMode> negotiateUvcFormat(
    const std::vector<UvcModeCandidate>& candidates,
    int32_t requested_width,
    int32_t requested_height,
    int32_t requested_fps);

}  // namespace gazer::uvc

#endif  // GAZER_UVC_FORMAT_NEGOTIATOR_H_
