package io.waddlebot.gazer

import androidx.test.ext.junit.runners.AndroidJUnit4
import io.waddlebot.gazer.pigeon.GazerErrorCode
import io.waddlebot.gazer.pipeline.sources.JniUvcNativeBridge
import io.waddlebot.gazer.pipeline.sources.UvcOpenResult
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Instrumented coverage for `libgazer_uvc.so` JNI loading and defensive native error handling on
 * a real 16KB-page Android runtime. A physical UVC capture card cannot be attached to CI's
 * emulator, so real frame streaming stays on the manual device checklist (README); this test
 * proves the native library loads cleanly across JNI and handles invalid descriptors / zero
 * handles without crashing or leaking.
 */
@RunWith(AndroidJUnit4::class)
class LibuvcInstrumentedTest {
    @Test
    fun nativeLibraryLoadsAndInvalidFdReturnsUvcOpenFailed() {
        val bridge = JniUvcNativeBridge()

        val result = bridge.open(fd = -1, width = 1280, height = 720, fps = 30)

        assertTrue("expected UvcOpenResult.Failure, got $result", result is UvcOpenResult.Failure)
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, (result as UvcOpenResult.Failure).error)

        val raw = bridge.nativeOpen(-1, 1280, 720, 30)
        assertArrayEquals(
            longArrayOf(UvcOpenResult.STATUS_OPEN_FAILED, 0L, 0L, 0L, 0L, 0L),
            raw,
        )
    }

    @Test
    fun nativeStopStreamingAndCloseWithZeroHandleAreIdempotent() {
        val bridge = JniUvcNativeBridge()
        JniUvcNativeBridge.ensureLoaded()

        bridge.stopStreaming(0L)
        bridge.nativeStopStreaming(0L)
        bridge.close(0L)
        bridge.nativeClose(0L)
    }
}
