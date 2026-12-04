package io.waddlebot.gazer.pipeline.sources

import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbManager
import android.view.Surface
import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import io.waddlebot.gazer.pigeon.GazerErrorCode
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class UvcNativeTest {
    @Test
    fun `UvcPixelFormat fromCode maps 1 to MJPEG, 2 to YUY2, and rejects unknown codes`() {
        assertEquals(UvcPixelFormat.MJPEG, UvcPixelFormat.fromCode(1))
        assertEquals("MJPEG", UvcPixelFormat.MJPEG.label)
        assertEquals(UvcPixelFormat.YUY2, UvcPixelFormat.fromCode(2))
        assertEquals("YUY2", UvcPixelFormat.YUY2.label)
        assertNull(UvcPixelFormat.fromCode(0))
        assertNull(UvcPixelFormat.fromCode(99))
    }

    @Test
    fun `fromNativeArray parses a valid MJPEG and YUY2 success result`() {
        val mjpeg = UvcOpenResult.fromNativeArray(longArrayOf(0L, 42L, 1920L, 1080L, 30L, 1L))
        assertEquals(UvcOpenResult.Success(42L, 1920, 1080, 30, UvcPixelFormat.MJPEG), mjpeg)

        val yuy2 = UvcOpenResult.fromNativeArray(longArrayOf(0L, 99L, 1280L, 720L, 60L, 2L))
        assertEquals(UvcOpenResult.Success(99L, 1280, 720, 60, UvcPixelFormat.YUY2), yuy2)
    }

    @Test
    fun `fromNativeArray maps open-failed, no-usable-format, and unexpected status codes`() {
        val openFailed =
            UvcOpenResult.fromNativeArray(longArrayOf(UvcOpenResult.STATUS_OPEN_FAILED, 0L, 0L, 0L, 0L, 0L))
        assertTrue(openFailed is UvcOpenResult.Failure)
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, (openFailed as UvcOpenResult.Failure).error)

        val noFormat =
            UvcOpenResult.fromNativeArray(longArrayOf(UvcOpenResult.STATUS_NO_USABLE_FORMAT, 0L, 0L, 0L, 0L, 0L))
        assertTrue(noFormat is UvcOpenResult.Failure)
        assertEquals(GazerErrorCode.UVC_NO_USABLE_FORMAT, (noFormat as UvcOpenResult.Failure).error)

        val unexpected = UvcOpenResult.fromNativeArray(longArrayOf(-99L, 0L, 0L, 0L, 0L, 0L))
        assertTrue(unexpected is UvcOpenResult.Failure)
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, (unexpected as UvcOpenResult.Failure).error)
    }

    @Test
    fun `fromNativeArray rejects short arrays and invalid success field combinations`() {
        val shortArray = UvcOpenResult.fromNativeArray(longArrayOf(0L, 1L))
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, (shortArray as UvcOpenResult.Failure).error)

        val zeroHandle = UvcOpenResult.fromNativeArray(longArrayOf(0L, 0L, 1280L, 720L, 30L, 1L))
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, (zeroHandle as UvcOpenResult.Failure).error)

        val zeroWidth = UvcOpenResult.fromNativeArray(longArrayOf(0L, 1L, 0L, 720L, 30L, 1L))
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, (zeroWidth as UvcOpenResult.Failure).error)

        val zeroHeight = UvcOpenResult.fromNativeArray(longArrayOf(0L, 1L, 1280L, 0L, 30L, 1L))
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, (zeroHeight as UvcOpenResult.Failure).error)

        val zeroFps = UvcOpenResult.fromNativeArray(longArrayOf(0L, 1L, 1280L, 720L, 0L, 1L))
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, (zeroFps as UvcOpenResult.Failure).error)

        val badFormat = UvcOpenResult.fromNativeArray(longArrayOf(0L, 1L, 1280L, 720L, 30L, 7L))
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, (badFormat as UvcOpenResult.Failure).error)
    }

    @Test
    fun `UnavailableUvcNativeBridge fails loudly on open and startStreaming`() {
        val result = UnavailableUvcNativeBridge.open(10, 1280, 720, 30)
        assertTrue(result is UvcOpenResult.Failure)
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, (result as UvcOpenResult.Failure).error)
        assertFalse(UnavailableUvcNativeBridge.startStreaming(1L, mockk<Surface>(relaxed = true)))
        UnavailableUvcNativeBridge.stopStreaming(1L)
        UnavailableUvcNativeBridge.close(1L)
    }

    @Test
    fun `UsbConnectionOpenedDevice exposes fileDescriptor and closes connection at most once`() {
        val connection = mockk<UsbDeviceConnection>(relaxed = true)
        every { connection.fileDescriptor } returns 77

        val opened = UsbConnectionOpenedDevice(connection)
        assertEquals(77, opened.fd)

        opened.close()
        opened.close()
        verify(exactly = 1) { connection.close() }
    }

    @Test
    fun `NoUsbDeviceOpener always returns null`() {
        assertNull(NoUsbDeviceOpener.open(1002))
    }

    @Test
    fun `UsbManagerDeviceOpener opens permitted device with valid fd and rejects absent or unpermitted devices`() {
        val device = mockk<UsbDevice>()
        every { device.deviceId } returns 1002
        val connection = mockk<UsbDeviceConnection>(relaxed = true)
        every { connection.fileDescriptor } returns 42

        val usbManager = mockk<UsbManager>()
        every { usbManager.deviceList } returns hashMapOf("/dev/bus/usb/001/002" to device)
        every { usbManager.hasPermission(device) } returns true
        every { usbManager.openDevice(device) } returns connection

        val opener = UsbManagerDeviceOpener(usbManager)
        assertNull(opener.open(9999))

        val opened = opener.open(1002)
        assertEquals(42, opened?.fd)
        opened?.close()
        verify(exactly = 1) { connection.close() }

        every { usbManager.hasPermission(device) } returns false
        assertNull(opener.open(1002))
    }

    @Test
    fun `UsbManagerDeviceOpener returns null when openDevice returns null or fd is negative and closes leaked connection`() {
        val device = mockk<UsbDevice>()
        every { device.deviceId } returns 1002
        val usbManager = mockk<UsbManager>()
        every { usbManager.deviceList } returns hashMapOf("/dev/bus/usb/001/002" to device)
        every { usbManager.hasPermission(device) } returns true
        every { usbManager.openDevice(device) } returns null

        val opener = UsbManagerDeviceOpener(usbManager)
        assertNull(opener.open(1002))

        val badConnection = mockk<UsbDeviceConnection>(relaxed = true)
        every { badConnection.fileDescriptor } returns -1
        every { usbManager.openDevice(device) } returns badConnection

        assertNull(opener.open(1002))
        verify(exactly = 1) { badConnection.close() }
    }
}
