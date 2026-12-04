package io.waddlebot.gazer.pipeline.sources

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test

class Camera2FormatNegotiatorTest {
    @Test
    fun `exact match is returned unchanged`() {
        val options = listOf(CameraStreamOption(1920, 1080, 30), CameraStreamOption(1280, 720, 30))
        val result =
            Camera2FormatNegotiator.negotiate(
                options,
                requestedWidth = 1920,
                requestedHeight = 1080,
                requestedFps = 30,
            )
        assertEquals(CameraStreamOption(1920, 1080, 30), result)
    }

    @Test
    fun `no options returns null`() {
        assertNull(Camera2FormatNegotiator.negotiate(emptyList(), 1920, 1080, 30))
    }

    @Test
    fun `nearest resolution by area is chosen when the exact size is unsupported`() {
        // Requested 1920x1080 (area 2,073,600); 1600x900 (1,440,000) is closer than 1280x720
        // (921,600) or 2560x1440 (3,686,400).
        val options =
            listOf(
                CameraStreamOption(1280, 720, 30),
                CameraStreamOption(1600, 900, 30),
                CameraStreamOption(2560, 1440, 30),
            )
        val result = Camera2FormatNegotiator.negotiate(options, 1920, 1080, 30)
        assertEquals(CameraStreamOption(1600, 900, 30), result)
    }

    @Test
    fun `fps selection only considers options with the exact chosen width and height`() {
        val options =
            listOf(
                CameraStreamOption(1920, 1080, 24),
                CameraStreamOption(1920, 1200, 30),
                CameraStreamOption(1280, 720, 30),
            )
        val result = Camera2FormatNegotiator.negotiate(options, 1920, 1080, 30)
        assertEquals(CameraStreamOption(1920, 1080, 24), result)
    }

    @Test
    fun `fps at or below the request is preferred at the chosen resolution - highest such fps wins`() {
        val options =
            listOf(
                CameraStreamOption(1920, 1080, 15),
                CameraStreamOption(1920, 1080, 24),
                CameraStreamOption(1920, 1080, 60),
            )
        // Requested 30fps: 24 (<=30) beats 15 (<=30, lower) and beats 60 (>30).
        val result = Camera2FormatNegotiator.negotiate(options, 1920, 1080, 30)
        assertEquals(CameraStreamOption(1920, 1080, 24), result)
    }

    @Test
    fun `when every option at the chosen resolution exceeds the request, the lowest is used`() {
        val options = listOf(CameraStreamOption(1920, 1080, 60), CameraStreamOption(1920, 1080, 50))
        val result = Camera2FormatNegotiator.negotiate(options, 1920, 1080, 30)
        assertEquals(CameraStreamOption(1920, 1080, 50), result)
    }

    @Test
    fun `single option is always returned regardless of how far it is from the request`() {
        val options = listOf(CameraStreamOption(640, 480, 15))
        val result = Camera2FormatNegotiator.negotiate(options, 1920, 1080, 60)
        assertEquals(CameraStreamOption(640, 480, 15), result)
    }
}
