package io.waddlebot.gazer.pipeline.sources

import kotlin.math.abs

/** One capture mode a camera id advertises: a supported output size and the fastest fps it runs at. */
data class CameraStreamOption(
    val width: Int,
    val height: Int,
    val maxFps: Int,
)

/**
 * Resolves a requested width/height/fps against the modes a Camera2 device (in practice: a
 * `LENS_FACING_EXTERNAL` UVC card) actually advertises, per the spec's M2 note ("resolution/fps
 * negotiation against the device's supported stream configurations ... mapped to the nearest
 * supported"). Pure and Android-free so it is testable with fabricated option lists -- the real
 * `CameraCharacteristics` query lives in `CameraManagerIds.streamOptions` (Task 3).
 */
object Camera2FormatNegotiator {
    /**
     * Picks the [CameraStreamOption] closest to the request: nearest total pixel area for
     * resolution, then — among options at that exact resolution — the highest fps that does not
     * exceed [requestedFps], falling back to the lowest available fps if every option at that
     * resolution exceeds the request. Returns null only when [options] is empty.
     */
    fun negotiate(
        options: List<CameraStreamOption>,
        requestedWidth: Int,
        requestedHeight: Int,
        requestedFps: Int,
    ): CameraStreamOption? {
        if (options.isEmpty()) return null
        val requestedArea = requestedWidth.toLong() * requestedHeight.toLong()
        val bestResolution =
            options.minBy { option ->
                val area = option.width.toLong() * option.height.toLong()
                abs(area - requestedArea)
            }
        val sameResolution = options.filter { it.width == bestResolution.width && it.height == bestResolution.height }
        val atOrBelowRequest = sameResolution.filter { it.maxFps <= requestedFps }
        return if (atOrBelowRequest.isNotEmpty()) {
            atOrBelowRequest.maxBy { it.maxFps }
        } else {
            sameResolution.minBy { it.maxFps }
        }
    }
}
