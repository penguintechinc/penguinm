package io.waddlebot.gazer.pipeline.sources

import android.graphics.SurfaceTexture
import android.view.Surface
import com.pedro.encoder.input.sources.OrientationConfig
import com.pedro.encoder.input.sources.OrientationForced
import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import io.mockk.verifyOrder
import io.waddlebot.gazer.pigeon.GazerErrorCode
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class LibuvcVideoSourceTest {
    private fun fakeOpenedDevice(fd: Int = 55): OpenedUsbDevice =
        mockk<OpenedUsbDevice>(relaxed = true).apply {
            every { this@apply.fd } returns fd
        }

    @Test
    fun `open negotiates once, init reuses the pre-opened handle, and release closes native handle before USB fd`() {
        val opened = fakeOpenedDevice(fd = 55)
        val opener = UsbDeviceOpener { if (it == 1002) opened else null }
        val bridge = mockk<UvcNativeBridge>(relaxed = true)
        every { bridge.open(55, 1920, 1080, 30) } returns
            UvcOpenResult.Success(handle = 777L, width = 1280, height = 720, fps = 30, format = UvcPixelFormat.MJPEG)
        every { bridge.startStreaming(777L, any()) } returns true

        val surface = mockk<Surface>(relaxed = true)
        val texture = mockk<SurfaceTexture>(relaxed = true)
        val source = LibuvcVideoSource(1002, opener, bridge) { surface }

        val first = source.open(1920, 1080, 30)
        assertEquals(UvcOpenResult.Success(777L, 1280, 720, 30, UvcPixelFormat.MJPEG), first)
        // Second open is idempotent and never re-opens the USB device.
        assertEquals(first, source.open(1920, 1080, 30))
        assertEquals(1280, source.negotiatedWidth)
        assertEquals(720, source.negotiatedHeight)
        assertEquals(30, source.negotiatedFps)
        assertEquals(UvcPixelFormat.MJPEG, source.negotiatedFormat)

        assertTrue(source.init(1280, 720, 30, 0))
        verify(exactly = 1) { bridge.open(55, 1920, 1080, 30) }

        source.start(texture)
        assertTrue(source.isRunning())
        verify { texture.setDefaultBufferSize(1280, 720) }
        verify(exactly = 1) { bridge.startStreaming(777L, surface) }
        // Starting again while running is a no-op.
        source.start(texture)
        verify(exactly = 1) { bridge.startStreaming(777L, surface) }

        source.release()
        assertFalse(source.isRunning())
        // Idempotent second stop/release never double-closes native handle or USB fd.
        source.stop()
        source.release()

        verifyOrder {
            bridge.stopStreaming(777L)
            surface.release()
            bridge.close(777L)
            opened.close()
        }
        verify(exactly = 1) { bridge.stopStreaming(777L) }
        verify(exactly = 1) { surface.release() }
        verify(exactly = 1) { bridge.close(777L) }
        verify(exactly = 1) { opened.close() }
    }

    @Test
    fun `init lazily opens when open was not called beforehand`() {
        val opened = fakeOpenedDevice(fd = 61)
        val bridge = mockk<UvcNativeBridge>(relaxed = true)
        every { bridge.open(61, 1280, 720, 30) } returns
            UvcOpenResult.Success(handle = 88L, width = 1280, height = 720, fps = 30, format = UvcPixelFormat.YUY2)

        val source = LibuvcVideoSource(42, UsbDeviceOpener { opened }, bridge) { mockk(relaxed = true) }

        assertTrue(source.init(1280, 720, 30, 0))
        assertEquals(UvcPixelFormat.YUY2, source.negotiatedFormat)

        source.release()
        verify(exactly = 1) { bridge.close(88L) }
        verify(exactly = 1) { opened.close() }
    }

    @Test
    fun `open returns UVC_OPEN_FAILED when UsbDeviceOpener returns null or throws`() {
        val bridge = mockk<UvcNativeBridge>(relaxed = true)
        val missing = LibuvcVideoSource(1002, NoUsbDeviceOpener, bridge) { mockk(relaxed = true) }
        val r1 = missing.open(1280, 720, 30)
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, (r1 as UvcOpenResult.Failure).error)

        val throwing =
            LibuvcVideoSource(1002, UsbDeviceOpener { throw SecurityException("denied") }, bridge) {
                mockk(relaxed = true)
            }
        val r2 = throwing.open(1280, 720, 30)
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, (r2 as UvcOpenResult.Failure).error)
        verify(exactly = 0) { bridge.open(any(), any(), any(), any()) }
    }

    @Test
    fun `open closes USB fd immediately when native open fails or throws`() {
        val openedNoFmt = fakeOpenedDevice(fd = 12)
        val bridge = mockk<UvcNativeBridge>(relaxed = true)
        every { bridge.open(12, 1280, 720, 30) } returns
            UvcOpenResult.Failure(GazerErrorCode.UVC_NO_USABLE_FORMAT, "no format")

        val s1 = LibuvcVideoSource(1002, UsbDeviceOpener { openedNoFmt }, bridge) { mockk(relaxed = true) }
        val r1 = s1.open(1280, 720, 30)
        assertEquals(GazerErrorCode.UVC_NO_USABLE_FORMAT, (r1 as UvcOpenResult.Failure).error)
        verify(exactly = 1) { openedNoFmt.close() }

        val openedThrows = fakeOpenedDevice(fd = 13)
        every { bridge.open(13, 1280, 720, 30) } throws IllegalStateException("native crash")
        val s2 = LibuvcVideoSource(1002, UsbDeviceOpener { openedThrows }, bridge) { mockk(relaxed = true) }
        val r2 = s2.open(1280, 720, 30)
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, (r2 as UvcOpenResult.Failure).error)
        verify(exactly = 1) { openedThrows.close() }
    }

    @Test
    fun `open and init fail cleanly once released`() {
        val bridge = mockk<UvcNativeBridge>(relaxed = true)
        val source = LibuvcVideoSource(1002, UsbDeviceOpener { fakeOpenedDevice() }, bridge) { mockk(relaxed = true) }
        source.release()

        val result = source.open(1280, 720, 30)
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, (result as UvcOpenResult.Failure).error)
        assertFalse(source.init(1280, 720, 30, 0))
    }

    @Test
    fun `getOrientationConfig forces landscape so RootEncoder never applies phone camera sensor rotation`() {
        val source = LibuvcVideoSource(1002, NoUsbDeviceOpener, UnavailableUvcNativeBridge) { mockk(relaxed = true) }

        assertEquals(OrientationConfig(forced = OrientationForced.LANDSCAPE), source.getOrientationConfig())
    }

    @Test
    fun `start releases the created Surface and throws UvcStreamStartException when native startStreaming fails or throws`() {
        val opened = fakeOpenedDevice(fd = 21)
        val bridge = mockk<UvcNativeBridge>(relaxed = true)
        val surface = mockk<Surface>(relaxed = true)
        val texture = mockk<SurfaceTexture>(relaxed = true)
        val source = LibuvcVideoSource(1002, UsbDeviceOpener { opened }, bridge) { surface }

        // No-op before open.
        source.start(texture)
        assertFalse(source.isRunning())
        verify(exactly = 0) { bridge.startStreaming(any(), any()) }

        every { bridge.open(21, 1280, 720, 30) } returns
            UvcOpenResult.Success(handle = 50L, width = 1280, height = 720, fps = 30, format = UvcPixelFormat.MJPEG)
        every { bridge.startStreaming(50L, surface) } returns false
        source.open(1280, 720, 30)

        assertThrows(UvcStreamStartException::class.java) { source.start(texture) }
        assertFalse(source.isRunning())
        verify(exactly = 1) { surface.release() }

        every { bridge.startStreaming(50L, surface) } throws RuntimeException("surface error")
        assertThrows(UvcStreamStartException::class.java) { source.start(texture) }
        assertFalse(source.isRunning())
        verify(exactly = 2) { surface.release() }

        source.release()

        val opened2 = fakeOpenedDevice(fd = 22)
        every { bridge.open(22, 1280, 720, 30) } returns
            UvcOpenResult.Success(handle = 51L, width = 1280, height = 720, fps = 30, format = UvcPixelFormat.YUY2)
        val badSurfaceSource =
            LibuvcVideoSource(1002, UsbDeviceOpener { opened2 }, bridge) {
                throw IllegalStateException("surface alloc failed")
            }
        badSurfaceSource.open(1280, 720, 30)
        assertThrows(UvcStreamStartException::class.java) { badSurfaceSource.start(texture) }
        badSurfaceSource.release()
    }

    @Test
    fun `release still closes USB fd even when native close throws`() {
        val opened = fakeOpenedDevice(fd = 33)
        val bridge = mockk<UvcNativeBridge>(relaxed = true)
        every { bridge.open(33, 1280, 720, 30) } returns
            UvcOpenResult.Success(handle = 60L, width = 1280, height = 720, fps = 30, format = UvcPixelFormat.MJPEG)
        every { bridge.close(60L) } throws RuntimeException("close error")

        val source = LibuvcVideoSource(1002, UsbDeviceOpener { opened }, bridge) { mockk(relaxed = true) }
        source.open(1280, 720, 30)

        source.release()

        verify(exactly = 1) { bridge.close(60L) }
        verify(exactly = 1) { opened.close() }
    }

    @Test
    fun `open and start clean up immediately if release runs concurrently while they are in flight`() {
        val opened = fakeOpenedDevice(fd = 44)
        val bridge = mockk<UvcNativeBridge>(relaxed = true)
        lateinit var source: LibuvcVideoSource
        every { bridge.open(44, 1280, 720, 30) } answers {
            source.release()
            UvcOpenResult.Success(handle = 90L, width = 1280, height = 720, fps = 30, format = UvcPixelFormat.MJPEG)
        }
        source = LibuvcVideoSource(1002, UsbDeviceOpener { opened }, bridge) { mockk(relaxed = true) }

        val openResult = source.open(1280, 720, 30)
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, (openResult as UvcOpenResult.Failure).error)
        verifyOrder {
            bridge.close(90L)
            opened.close()
        }

        val opened2 = fakeOpenedDevice(fd = 45)
        val surface2 = mockk<Surface>(relaxed = true)
        val bridge2 = mockk<UvcNativeBridge>(relaxed = true)
        lateinit var source2: LibuvcVideoSource
        every { bridge2.open(45, 1280, 720, 30) } returns
            UvcOpenResult.Success(handle = 91L, width = 1280, height = 720, fps = 30, format = UvcPixelFormat.YUY2)
        every { bridge2.startStreaming(91L, surface2) } answers {
            source2.release()
            true
        }
        source2 = LibuvcVideoSource(1002, UsbDeviceOpener { opened2 }, bridge2) { surface2 }
        source2.open(1280, 720, 30)
        source2.start(mockk<SurfaceTexture>(relaxed = true))

        assertFalse(source2.isRunning())
        verify { bridge2.stopStreaming(91L) }
        verify { surface2.release() }
        verify { bridge2.close(91L) }
        verify { opened2.close() }
    }
}
