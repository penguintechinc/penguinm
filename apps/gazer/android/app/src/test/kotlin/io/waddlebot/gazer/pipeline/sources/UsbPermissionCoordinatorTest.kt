package io.waddlebot.gazer.pipeline.sources

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertSame
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class UsbPermissionCoordinatorTest {
    private class FakeGateway(
        private val device: UsbDevice? = null,
        private val devicesByUsbId: Map<Int, UsbDevice> = emptyMap(),
        var granted: Boolean = false,
        private val onRequest: (() -> Unit)? = null,
    ) : UsbDevicesGateway {
        var requestPermissionCallCount = 0
            private set

        override fun deviceFor(cameraId: String): UsbDevice? = device

        override fun deviceByUsbId(usbDeviceId: Int): UsbDevice? = devicesByUsbId[usbDeviceId]

        override fun hasPermission(device: UsbDevice): Boolean = granted

        override fun requestPermission(
            device: UsbDevice,
            pendingIntent: PendingIntent,
        ) {
            requestPermissionCallCount += 1
            onRequest?.invoke()
        }
    }

    private fun coordinator(
        gateway: UsbDevicesGateway,
        timeoutMs: Long = 5_000L,
        onRegister: (BroadcastReceiver) -> Unit = {},
        onUnregister: (BroadcastReceiver) -> Unit = {},
    ): UsbPermissionCoordinator =
        UsbPermissionCoordinator(
            gateway = gateway,
            buildPendingIntent = { mockk(relaxed = true) },
            registerReceiver = { receiver, _ -> onRegister(receiver) },
            unregisterReceiver = { receiver -> onUnregister(receiver) },
            timeoutMs = timeoutMs,
        )

    @Test
    fun `a non-UVC device id is rejected without touching the gateway`() =
        runBlocking {
            val gateway = FakeGateway(device = null, granted = false)

            val result = coordinator(gateway).request("camera:back")

            assertFalse(result)
            assertEquals(0, gateway.requestPermissionCallCount)
        }

    @Test
    fun `an unresolvable UVC device id is denied`() =
        runBlocking {
            val result = coordinator(FakeGateway(device = null, granted = false)).request("camera:uvc:2")
            assertFalse(result)
        }

    @Test
    fun `already-granted permission short-circuits to true without showing the dialog`() =
        runBlocking {
            val gateway = FakeGateway(device = mockk(relaxed = true), granted = true)

            val result = coordinator(gateway).request("camera:uvc:2")

            assertTrue(result)
            assertEquals(0, gateway.requestPermissionCallCount)
        }

    @Test
    fun `a granted broadcast result resolves to true and unregisters the receiver`() =
        runBlocking {
            val gateway = FakeGateway(device = mockk(relaxed = true), granted = false)
            var captured: BroadcastReceiver? = null
            var unregistered: BroadcastReceiver? = null
            val deferred =
                async {
                    coordinator(
                        gateway,
                        onRegister = { captured = it },
                        onUnregister = { unregistered = it },
                    ).request("camera:uvc:2")
                }
            while (captured == null) yield()

            val intent = mockk<Intent>()
            every { intent.action } returns UsbPermissionCoordinator.ACTION_USB_PERMISSION
            every { intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false) } returns true
            captured.onReceive(mockk<Context>(), intent)

            assertTrue(deferred.await())
            assertEquals(1, gateway.requestPermissionCallCount)
            assertSame(captured, unregistered)
        }

    @Test
    fun `a denied broadcast result resolves to false`() =
        runBlocking {
            val gateway = FakeGateway(device = mockk(relaxed = true), granted = false)
            var captured: BroadcastReceiver? = null
            val deferred = async { coordinator(gateway, onRegister = { captured = it }).request("camera:uvc:2") }
            while (captured == null) yield()

            val intent = mockk<Intent>()
            every { intent.action } returns UsbPermissionCoordinator.ACTION_USB_PERMISSION
            every { intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false) } returns false
            captured.onReceive(mockk<Context>(), intent)

            assertFalse(deferred.await())
        }

    @Test
    fun `no broadcast arriving before the timeout resolves to false`() =
        runBlocking {
            val gateway = FakeGateway(device = mockk(relaxed = true), granted = false)

            val result = coordinator(gateway, timeoutMs = 50L).request("camera:uvc:2")

            assertFalse(result)
        }

    @Test
    fun `an unrelated broadcast action is ignored, not mistaken for the permission result`() =
        runBlocking {
            val gateway = FakeGateway(device = mockk(relaxed = true), granted = false)
            var captured: BroadcastReceiver? = null
            val deferred =
                async {
                    coordinator(gateway, timeoutMs = 200L, onRegister = { captured = it }).request("camera:uvc:2")
                }
            while (captured == null) yield()

            val unrelated = mockk<Intent>()
            every { unrelated.action } returns "some.other.action"
            captured.onReceive(mockk<Context>(), unrelated)

            assertFalse(deferred.await())
        }

    @Test
    fun `receiver is still unregistered when requestPermission throws`() {
        val gateway =
            FakeGateway(
                device = mockk(relaxed = true),
                granted = false,
                onRequest = { throw IllegalStateException("usb service failed") },
            )
        var captured: BroadcastReceiver? = null
        var unregistered: BroadcastReceiver? = null

        assertThrows(IllegalStateException::class.java) {
            runBlocking {
                coordinator(
                    gateway,
                    onRegister = { captured = it },
                    onUnregister = { unregistered = it },
                ).request("camera:uvc:2")
            }
        }

        assertSame(captured, unregistered)
    }

    @Test
    fun `a usb-uvc device id resolves directly by USB deviceId and short-circuits when granted`() =
        runBlocking {
            val usbDevice = mockk<UsbDevice>(relaxed = true)
            val gateway = FakeGateway(devicesByUsbId = mapOf(1002 to usbDevice), granted = true)

            val result = coordinator(gateway).request("usb:uvc:1002")

            assertTrue(result)
            assertEquals(0, gateway.requestPermissionCallCount)
        }

    @Test
    fun `a usb-uvc device id requests permission and resolves to true on granted broadcast`() =
        runBlocking {
            val usbDevice = mockk<UsbDevice>(relaxed = true)
            val gateway = FakeGateway(devicesByUsbId = mapOf(42 to usbDevice), granted = false)
            var captured: BroadcastReceiver? = null
            val deferred = async { coordinator(gateway, onRegister = { captured = it }).request("usb:uvc:42") }
            while (captured == null) yield()

            val intent = mockk<Intent>()
            every { intent.action } returns UsbPermissionCoordinator.ACTION_USB_PERMISSION
            every { intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false) } returns true
            captured.onReceive(mockk<Context>(), intent)

            assertTrue(deferred.await())
            assertEquals(1, gateway.requestPermissionCallCount)
        }

    @Test
    fun `a usb-uvc device id with a non-numeric suffix is rejected without touching the gateway`() =
        runBlocking {
            val gateway = FakeGateway(devicesByUsbId = mapOf(42 to mockk(relaxed = true)), granted = true)

            val result = coordinator(gateway).request("usb:uvc:not-a-number")

            assertFalse(result)
            assertEquals(0, gateway.requestPermissionCallCount)
        }

    @Test
    fun `a usb-uvc device id with no matching USB device is denied`() =
        runBlocking {
            val gateway = FakeGateway(devicesByUsbId = mapOf(42 to mockk(relaxed = true)), granted = true)

            val result = coordinator(gateway).request("usb:uvc:99")

            assertFalse(result)
            assertEquals(0, gateway.requestPermissionCallCount)
        }

    @Test
    fun `a broadcast missing EXTRA_PERMISSION_GRANTED still succeeds when UsbManager reports hasPermission`() =
        runBlocking {
            val usbDevice = mockk<UsbDevice>(relaxed = true)
            val gateway = FakeGateway(devicesByUsbId = mapOf(42 to usbDevice), granted = false)
            var captured: BroadcastReceiver? = null
            val deferred = async { coordinator(gateway, onRegister = { captured = it }).request("usb:uvc:42") }
            while (captured == null) yield()

            // Simulate an OEM PendingIntent quirk where the permission was recorded by UsbService
            // but the fill-in boolean extra did not propagate to onReceive.
            gateway.granted = true
            val intent = mockk<Intent>()
            every { intent.action } returns UsbPermissionCoordinator.ACTION_USB_PERMISSION
            every { intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false) } returns false
            captured.onReceive(mockk<Context>(), intent)

            assertTrue(deferred.await())
        }

    @Test
    fun `AndroidUsbDevicesGateway delegates device lookup by camera and USB deviceId, permission check, and request`() {
        val device =
            mockk<UsbDevice> {
                every { deviceId } returns 1002
                every { deviceClass } returns 14
                every { interfaceCount } returns 0
                every { vendorId } returns 1817
                every { productId } returns 55
                every { productName } returns "Capture Card"
            }
        val otherDevice =
            mockk<UsbDevice> {
                every { deviceId } returns 2005
            }
        val usbManager = mockk<UsbManager>(relaxed = true)
        every { usbManager.deviceList } returns hashMapOf("/dev/bus/usb/001/002" to otherDevice, "/dev/bus/usb/001/003" to device)
        every { usbManager.hasPermission(device) } returns true
        val pendingIntent = mockk<PendingIntent>(relaxed = true)

        val gateway = AndroidUsbDevicesGateway(usbManager, UsbCaptureDeviceNames(UsbDeviceLister { listOf(device) }))
        assertSame(device, gateway.deviceFor("2"))
        assertSame(device, gateway.deviceByUsbId(1002))
        assertNull(gateway.deviceByUsbId(9999))
        assertTrue(gateway.hasPermission(device))
        gateway.requestPermission(device, pendingIntent)
        verify { usbManager.requestPermission(device, pendingIntent) }

        val emptyGateway = AndroidUsbDevicesGateway(usbManager, UsbCaptureDeviceNames(UsbDeviceLister { emptyList() }))
        assertNull(emptyGateway.deviceFor("2"))
    }
}
