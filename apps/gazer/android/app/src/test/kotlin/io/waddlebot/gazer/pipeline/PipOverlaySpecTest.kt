package io.waddlebot.gazer.pipeline

import android.view.Surface
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class PipOverlaySpecTest {
    @Test
    fun `isSupportedPipDeviceId accepts only camera front or camera back`() {
        assertTrue(isSupportedPipDeviceId("camera:front"))
        assertTrue(isSupportedPipDeviceId("camera:back"))
        assertFalse(isSupportedPipDeviceId(null))
        assertFalse(isSupportedPipDeviceId(""))
        assertFalse(isSupportedPipDeviceId("camera:both"))
        assertFalse(isSupportedPipDeviceId("usb:uvc:1"))
        assertFalse(isSupportedPipDeviceId("camera:uvc:2"))
    }

    @Test
    fun `validatePipCombination enforces UVC primary and single built-in PiP camera`() {
        assertNull(validatePipCombination("camera:back", null))
        assertNull(validatePipCombination("usb:uvc:1", null))
        assertNull(validatePipCombination("usb:uvc:1", "camera:front"))
        assertNull(validatePipCombination("camera:uvc:2", "camera:back"))

        assertNotNull(validatePipCombination("camera:back", "camera:front"))
        assertNotNull(validatePipCombination("camera:front", "camera:back"))
        assertNotNull(validatePipCombination("usb:uvc:1", "usb:uvc:2"))
        assertNotNull(validatePipCombination("usb:uvc:1", "camera:both"))
    }

    @Test
    fun `cameraClockwiseRotation maps Android display rotations accurately`() {
        assertEquals(90, cameraClockwiseRotation(Surface.ROTATION_0))
        assertEquals(0, cameraClockwiseRotation(Surface.ROTATION_90))
        assertEquals(270, cameraClockwiseRotation(Surface.ROTATION_180))
        assertEquals(180, cameraClockwiseRotation(Surface.ROTATION_270))
        assertEquals(0, cameraClockwiseRotation(-1))
    }

    @Test
    fun `choosePipCaptureResolution bounds to 640x360 and stays even`() {
        assertEquals(640 to 360, choosePipCaptureResolution(1920, 1080))
        assertEquals(640 to 360, choosePipCaptureResolution(1280, 720))
        assertEquals(320 to 240, choosePipCaptureResolution(321, 241))
        assertEquals(160 to 120, choosePipCaptureResolution(100, 80))
    }

    @Test
    fun `computeBottomLeftPipRect preserves landscape aspect ratio and caps height on portrait`() {
        val landscape16x9 = computeBottomLeftPipRect(1280, 720, 640, 360, 0)
        assertEquals(0.03f, landscape16x9.left, 1e-4f)
        assertEquals(0.28f, landscape16x9.right, 1e-4f)
        assertEquals(0.25f, landscape16x9.top - landscape16x9.bottom, 1e-4f)
        assertTrue(landscape16x9.bottom > 0f && landscape16x9.top < 0.5f)

        // 4:3 camera would exceed 30% height at 25% width, so height is capped at 0.30 and width shrinks.
        val landscape4x3 = computeBottomLeftPipRect(1280, 720, 640, 480, 180)
        assertEquals(0.30f, landscape4x3.top - landscape4x3.bottom, 1e-4f)
        assertEquals(0.225f, landscape4x3.right - landscape4x3.left, 1e-4f)

        // Portrait (90deg) swaps width/height so 640x480 sensor renders upright as 3:4.
        val portrait3x4 = computeBottomLeftPipRect(1280, 720, 640, 480, 90)
        assertEquals(0.30f, portrait3x4.top - portrait3x4.bottom, 1e-4f)
        val pxW = (portrait3x4.right - portrait3x4.left) * 1280f
        val pxH = (portrait3x4.top - portrait3x4.bottom) * 720f
        assertEquals(3f / 4f, pxW / pxH, 1e-3f)

        // Reverse portrait (270deg) swaps dimensions too, and tiny stream clamps marginY safely.
        val tiny = computeBottomLeftPipRect(1280, 100, 640, 480, 270)
        assertEquals(0.08f, tiny.bottom, 1e-4f)
    }

    @Test
    fun `rotateUnitUv and buildPipQuadVertices handle all four quadrant rotations`() {
        assertEquals(0.2f to 0.8f, rotateUnitUv(0.2f, 0.8f, 0))
        val r90 = rotateUnitUv(0.2f, 0.8f, 90)
        assertEquals(0.2f, r90.first, 1e-5f)
        assertEquals(0.2f, r90.second, 1e-5f)
        val r180 = rotateUnitUv(0.2f, 0.8f, 180)
        assertEquals(0.8f, r180.first, 1e-5f)
        assertEquals(0.2f, r180.second, 1e-5f)
        val r270 = rotateUnitUv(0.2f, 0.8f, 270)
        assertEquals(0.8f, r270.first, 1e-5f)
        assertEquals(0.8f, r270.second, 1e-5f)

        val rect = PipRect(left = 0.05f, bottom = 0.05f, right = 0.30f, top = 0.30f)
        val verts = buildPipQuadVertices(rect, 0)
        assertEquals(28, verts.size)
        // Evaluate interpolated objU/objV at bottom-left corner of PiP (sx=0.05, sy=0.05): must be (0, 0).
        val blObjU = lerpBilinear(verts, 5, 0.05f, 0.05f)
        val blObjV = lerpBilinear(verts, 6, 0.05f, 0.05f)
        assertEquals(0f, blObjU, 1e-4f)
        assertEquals(0f, blObjV, 1e-4f)
        // At top-right corner of PiP (sx=0.30, sy=0.30): must be (1, 1).
        val trObjU = lerpBilinear(verts, 5, 0.30f, 0.30f)
        val trObjV = lerpBilinear(verts, 6, 0.30f, 0.30f)
        assertEquals(1f, trObjU, 1e-4f)
        assertEquals(1f, trObjV, 1e-4f)
    }

    private fun lerpBilinear(
        verts: FloatArray,
        offset: Int,
        sx: Float,
        sy: Float,
    ): Float {
        val v00 = verts[offset]
        val v10 = verts[7 + offset]
        val v01 = verts[14 + offset]
        val v11 = verts[21 + offset]
        val bottom = v00 + (v10 - v00) * sx
        val top = v01 + (v11 - v01) * sx
        return bottom + (top - bottom) * sy
    }
}
