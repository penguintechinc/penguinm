package io.waddlebot.gazer.pipeline

import android.view.Surface
import io.waddlebot.gazer.pipeline.sources.isUvcDeviceId

internal const val PIP_CAMERA_FRONT_ID = "camera:front"
internal const val PIP_CAMERA_BACK_ID = "camera:back"

private const val PIP_WIDTH_FRACTION = 0.25f
private const val PIP_MAX_HEIGHT_FRACTION = 0.30f
private const val PIP_MARGIN_X_FRACTION = 0.03f
private const val PIP_MAX_MARGIN_Y_FRACTION = 0.08f
private const val PIP_DEFAULT_WIDTH = 640
private const val PIP_DEFAULT_HEIGHT = 360
private const val PIP_MIN_WIDTH = 160
private const val PIP_MIN_HEIGHT = 120

/** Active PiP overlay session parameters stored across GL restarts while prepared. */
data class PipOverlayConfig(
    val deviceId: String,
    val streamWidth: Int,
    val streamHeight: Int,
    val fps: Int,
)

/**
 * Normalized screen rectangle in `[0f, 1f]`, using OpenGL bottom-left origin (`x: 0..1` left to
 * right, `y: 0..1` bottom to top).
 */
data class PipRect(
    val left: Float,
    val bottom: Float,
    val right: Float,
    val top: Float,
)

/**
 * True only when [deviceId] addresses one built-in device camera (`"camera:front"` or
 * `"camera:back"`). Never accepts both cameras or external UVC devices as a PiP source.
 */
fun isSupportedPipDeviceId(deviceId: String?): Boolean = deviceId == PIP_CAMERA_FRONT_ID || deviceId == PIP_CAMERA_BACK_ID

/**
 * Validates that [pipVideoDeviceId] is either `null` or a supported single built-in camera paired
 * with an external UVC primary [videoDeviceId]. Returns a diagnostic message on violation, or
 * `null` when valid.
 */
fun validatePipCombination(
    videoDeviceId: String,
    pipVideoDeviceId: String?,
): String? {
    if (pipVideoDeviceId == null) return null
    if (!isSupportedPipDeviceId(pipVideoDeviceId)) {
        return "unsupported pipVideoDeviceId: $pipVideoDeviceId"
    }
    if (!isUvcDeviceId(videoDeviceId)) {
        return "pipVideoDeviceId requires a UVC primary videoDeviceId"
    }
    return null
}

/**
 * Maps an Android [android.view.Display] rotation constant (`Surface.ROTATION_*`) to clockwise
 * degrees needed to orient Camera2 frames upright, matching RootEncoder's `CameraHelper`.
 */
fun cameraClockwiseRotation(displayRotation: Int): Int =
    when (displayRotation) {
        Surface.ROTATION_0 -> 90
        Surface.ROTATION_90 -> 0
        Surface.ROTATION_180 -> 270
        Surface.ROTATION_270 -> 180
        else -> 0
    }

/**
 * Chooses an even Camera2 capture resolution bounded to `640x360` (and within the primary stream's
 * dimensions) so the corner PiP avoids wasting ISP/memory bandwidth on full-sensor frames.
 */
fun choosePipCaptureResolution(
    streamWidth: Int,
    streamHeight: Int,
): Pair<Int, Int> {
    val safeW = streamWidth.coerceAtLeast(PIP_MIN_WIDTH)
    val safeH = streamHeight.coerceAtLeast(PIP_MIN_HEIGHT)
    val w = (minOf(safeW, PIP_DEFAULT_WIDTH) / 2) * 2
    val h = (minOf(safeH, PIP_DEFAULT_HEIGHT) / 2) * 2
    return w.coerceAtLeast(PIP_MIN_WIDTH) to h.coerceAtLeast(PIP_MIN_HEIGHT)
}

/**
 * Computes a bottom-left [PipRect] on a [streamWidth]x[streamHeight] canvas for a camera buffer
 * sized [cameraWidth]x[cameraHeight] rotated [clockwiseDegrees], preserving aspect ratio without
 * clipping or stretching.
 */
fun computeBottomLeftPipRect(
    streamWidth: Int,
    streamHeight: Int,
    cameraWidth: Int,
    cameraHeight: Int,
    clockwiseDegrees: Int,
): PipRect {
    val safeStreamW = streamWidth.coerceAtLeast(1).toFloat()
    val safeStreamH = streamHeight.coerceAtLeast(1).toFloat()
    val rotated90 = clockwiseDegrees == 90 || clockwiseDegrees == 270
    val displayCamW = (if (rotated90) cameraHeight else cameraWidth).coerceAtLeast(1).toFloat()
    val displayCamH = (if (rotated90) cameraWidth else cameraHeight).coerceAtLeast(1).toFloat()

    val marginX = PIP_MARGIN_X_FRACTION
    val marginY = ((marginX * safeStreamW) / safeStreamH).coerceAtMost(PIP_MAX_MARGIN_Y_FRACTION)

    var targetW = safeStreamW * PIP_WIDTH_FRACTION
    var targetH = targetW * (displayCamH / displayCamW)
    val maxH = safeStreamH * PIP_MAX_HEIGHT_FRACTION
    if (targetH > maxH) {
        targetH = maxH
        targetW = targetH * (displayCamW / displayCamH)
    }

    val normW = (targetW / safeStreamW).coerceIn(0.05f, 1f - marginX)
    val normH = (targetH / safeStreamH).coerceIn(0.05f, 1f - marginY)
    return PipRect(
        left = marginX,
        bottom = marginY,
        right = marginX + normW,
        top = marginY + normH,
    )
}

/** Rotates unit UV coordinates `(u, v)` around `(0.5f, 0.5f)` clockwise by [clockwiseDegrees]. */
fun rotateUnitUv(
    u: Float,
    v: Float,
    clockwiseDegrees: Int,
): Pair<Float, Float> =
    when (((clockwiseDegrees % 360) + 360) % 360) {
        90 -> (1f - v) to u
        180 -> (1f - u) to (1f - v)
        270 -> v to (1f - u)
        else -> u to v
    }

/**
 * Builds the 4-vertex `GL_TRIANGLE_STRIP` interleaved attribute array (`28` floats = `4` vertices x
 * `[posX, posY, posZ, bgU, bgV, objU, objV]`) positioning the PiP camera inside [rect].
 */
fun buildPipQuadVertices(
    rect: PipRect,
    clockwiseDegrees: Int,
): FloatArray {
    val boxW = (rect.right - rect.left).coerceAtLeast(1e-4f)
    val boxH = (rect.top - rect.bottom).coerceAtLeast(1e-4f)
    val corners =
        arrayOf(
            floatArrayOf(-1f, -1f, 0f, 0f, 0f),
            floatArrayOf(1f, -1f, 0f, 1f, 0f),
            floatArrayOf(-1f, 1f, 0f, 0f, 1f),
            floatArrayOf(1f, 1f, 0f, 1f, 1f),
        )
    val out = FloatArray(corners.size * 7)
    var idx = 0
    for (c in corners) {
        val sx = c[3]
        val sy = c[4]
        val uBox = (sx - rect.left) / boxW
        val vBox = (sy - rect.bottom) / boxH
        val (objU, objV) = rotateUnitUv(uBox, vBox, clockwiseDegrees)
        out[idx++] = c[0]
        out[idx++] = c[1]
        out[idx++] = c[2]
        out[idx++] = sx
        out[idx++] = sy
        out[idx++] = objU
        out[idx++] = objV
    }
    return out
}
