package io.waddlebot.gazer.pipeline.sources

import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import io.mockk.every
import io.mockk.mockk
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertSame
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class UsbCaptureDeviceNamesTest {
    private fun fakeDevice(
        deviceClass: Int = 0,
        vendorId: Int = 0,
        productId: Int = 0,
        productName: String? = "Capture Card X1",
        interfaceClasses: List<Int> = emptyList(),
    ): UsbDevice {
        val device = mockk<UsbDevice>()
        every { device.deviceClass } returns deviceClass
        every { device.vendorId } returns vendorId
        every { device.productId } returns productId
        every { device.productName } returns productName
        every { device.interfaceCount } returns interfaceClasses.size
        interfaceClasses.forEachIndexed { index, ifaceClass ->
            val iface = mockk<UsbInterface>()
            every { iface.interfaceClass } returns ifaceClass
            every { device.getInterface(index) } returns iface
        }
        return device
    }

    @Test
    fun `device-class 14 is recognized as a capture device`() {
        val device = fakeDevice(deviceClass = 14)
        assertTrue(UsbCaptureDeviceNames(UsbDeviceLister { listOf(device) }).isCaptureDevice(device))
    }

    @Test
    fun `an interface of class 14 is recognized even when the device class itself is not`() {
        val device = fakeDevice(deviceClass = 0, interfaceClasses = listOf(1, 14))
        assertTrue(UsbCaptureDeviceNames(UsbDeviceLister { listOf(device) }).isCaptureDevice(device))
    }

    @Test
    fun `a known vendor id is recognized even with an unrelated device class`() {
        val device = fakeDevice(deviceClass = 0, vendorId = 1817) // AVerMedia
        assertTrue(UsbCaptureDeviceNames(UsbDeviceLister { listOf(device) }).isCaptureDevice(device))
    }

    @Test
    fun `an unrelated device is not recognized`() {
        val device = fakeDevice(deviceClass = 9, vendorId = 1, interfaceClasses = listOf(3))
        assertFalse(UsbCaptureDeviceNames(UsbDeviceLister { listOf(device) }).isCaptureDevice(device))
    }

    @Test
    fun `primary returns info when exactly one capture device is attached`() {
        val device = fakeDevice(deviceClass = 14, vendorId = 1817, productId = 42, productName = "AVerMedia Live Gamer")
        val names = UsbCaptureDeviceNames(UsbDeviceLister { listOf(device) })

        val info = names.primary()

        assertEquals("AVerMedia Live Gamer", info?.name)
        assertEquals(1817, info?.vendorId)
        assertEquals(42, info?.productId)
        assertSame(device, info?.device)
    }

    @Test
    fun `primary falls back to a generic name when productName is null or blank`() {
        val nullName = fakeDevice(deviceClass = 14, productName = null)
        assertEquals("USB capture card", UsbCaptureDeviceNames(UsbDeviceLister { listOf(nullName) }).primary()?.name)

        val blankName = fakeDevice(deviceClass = 14, productName = "   ")
        assertEquals("USB capture card", UsbCaptureDeviceNames(UsbDeviceLister { listOf(blankName) }).primary()?.name)
    }

    @Test
    fun `primary returns null when no capture device is attached`() {
        val nonCapture = fakeDevice(deviceClass = 9)
        assertNull(UsbCaptureDeviceNames(UsbDeviceLister { listOf(nonCapture) }).primary())
    }

    @Test
    fun `primary returns null when more than one capture device is attached (ambiguous)`() {
        val a = fakeDevice(deviceClass = 14, productName = "Card A")
        val b = fakeDevice(deviceClass = 14, productName = "Card B")
        assertNull(UsbCaptureDeviceNames(UsbDeviceLister { listOf(a, b) }).primary())
    }

    @Test
    fun `all returns every recognized capture device and omits unrelated USB devices`() {
        val a = fakeDevice(deviceClass = 14, vendorId = 1817, productId = 1, productName = "Card A")
        val hub = fakeDevice(deviceClass = 9, vendorId = 999, productId = 2, productName = "USB Hub")
        val b = fakeDevice(deviceClass = 0, vendorId = 2893, productId = 3, productName = null)

        val infos = UsbCaptureDeviceNames(UsbDeviceLister { listOf(a, hub, b) }).all()

        assertEquals(2, infos.size)
        assertEquals("Card A", infos[0].name)
        assertSame(a, infos[0].device)
        assertEquals("USB capture card", infos[1].name)
        assertSame(b, infos[1].device)
    }

    @Test
    fun `UsbManagerDeviceLister delegates to UsbManager deviceList values`() {
        val device = fakeDevice(deviceClass = 14, productName = "Cam Link")
        val usbManager = mockk<UsbManager>()
        every { usbManager.deviceList } returns hashMapOf("/dev/bus/usb/001/002" to device)

        val devices = UsbManagerDeviceLister(usbManager).devices()

        assertEquals(listOf(device), devices.toList())
    }
}
