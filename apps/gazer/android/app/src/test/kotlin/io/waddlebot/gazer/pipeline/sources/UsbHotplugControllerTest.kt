package io.waddlebot.gazer.pipeline.sources

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbManager
import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import io.waddlebot.gazer.pigeon.GazerErrorCode
import io.waddlebot.gazer.pigeon.VideoDevice
import io.waddlebot.gazer.pigeon.VideoDeviceKind
import io.waddlebot.gazer.pipeline.GazerPipeline
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.BeforeEach
import org.junit.jupiter.api.Test

class UsbHotplugControllerTest {
    private val backCamera = VideoDevice(id = "camera:back", kind = VideoDeviceKind.BACK_CAMERA, name = "Back camera")
    private val uvcDevice = VideoDevice(id = "camera:uvc:2", kind = VideoDeviceKind.UVC_CAMERA2, name = "USB capture card")
    private val libuvcDevice =
        VideoDevice(
            id = "usb:uvc:1002",
            kind = VideoDeviceKind.UVC_LIBUVC,
            name = "UGREEN Capture",
            vendorId = 1817L,
            productId = 55L,
        )

    private var currentDevices: List<VideoDevice> = listOf(backCamera)
    private lateinit var registeredReceiver: BroadcastReceiver
    private val attached = mutableListOf<VideoDevice>()
    private val detached = mutableListOf<String>()
    private var pipeline: GazerPipeline? = null

    private val registrar =
        object : ReceiverRegistrar {
            override fun register(
                receiver: BroadcastReceiver,
                filter: IntentFilter,
            ) {
                registeredReceiver = receiver
            }

            override fun unregister(receiver: BroadcastReceiver) = Unit
        }

    private lateinit var controller: UsbHotplugController

    @BeforeEach
    fun setUp() {
        currentDevices = listOf(backCamera)
        attached.clear()
        detached.clear()
        pipeline = null
        controller =
            UsbHotplugController(
                registrar = registrar,
                listVideoDevices = { currentDevices },
                pipeline = { pipeline },
                onAttached = { attached.add(it) },
                onDetached = { detached.add(it) },
                // Runs the delayed action immediately -- deterministic on the JVM, no real Handler.
                postDelayed = { _, action -> action() },
            )
        controller.start()
    }

    private fun intentFor(action: String): Intent {
        val intent = mockk<Intent>()
        every { intent.action } returns action
        return intent
    }

    @Test
    fun `an attach that adds a new UVC device is reported once settled`() {
        currentDevices = listOf(backCamera, uvcDevice)

        registeredReceiver.onReceive(mockk<Context>(), intentFor(UsbManager.ACTION_USB_DEVICE_ATTACHED))

        assertEquals(listOf(uvcDevice), attached)
    }

    @Test
    fun `an attach broadcast with no new UVC device reports nothing`() {
        registeredReceiver.onReceive(mockk<Context>(), intentFor(UsbManager.ACTION_USB_DEVICE_ATTACHED))

        assertEquals(emptyList<VideoDevice>(), attached)
    }

    @Test
    fun `a detach that removes a known UVC device is reported`() {
        currentDevices = listOf(backCamera, uvcDevice)
        registeredReceiver.onReceive(mockk<Context>(), intentFor(UsbManager.ACTION_USB_DEVICE_ATTACHED))
        currentDevices = listOf(backCamera)

        registeredReceiver.onReceive(mockk<Context>(), intentFor(UsbManager.ACTION_USB_DEVICE_DETACHED))

        assertEquals(listOf("camera:uvc:2"), detached)
    }

    @Test
    fun `a detach of the pipeline's active video device reports a USB_DETACHED pipeline error`() {
        currentDevices = listOf(backCamera, uvcDevice)
        registeredReceiver.onReceive(mockk<Context>(), intentFor(UsbManager.ACTION_USB_DEVICE_ATTACHED))
        val fakePipeline = mockk<GazerPipeline>(relaxed = true)
        every { fakePipeline.activeVideoDeviceId } returns "camera:uvc:2"
        pipeline = fakePipeline
        currentDevices = listOf(backCamera)

        registeredReceiver.onReceive(mockk<Context>(), intentFor(UsbManager.ACTION_USB_DEVICE_DETACHED))

        verify { fakePipeline.reportExternalFailure(GazerErrorCode.USB_DETACHED, any()) }
    }

    @Test
    fun `a detach that is not the pipeline's active device does not report a pipeline error`() {
        currentDevices = listOf(backCamera, uvcDevice)
        registeredReceiver.onReceive(mockk<Context>(), intentFor(UsbManager.ACTION_USB_DEVICE_ATTACHED))
        val fakePipeline = mockk<GazerPipeline>(relaxed = true)
        every { fakePipeline.activeVideoDeviceId } returns "camera:back"
        pipeline = fakePipeline
        currentDevices = listOf(backCamera)

        registeredReceiver.onReceive(mockk<Context>(), intentFor(UsbManager.ACTION_USB_DEVICE_DETACHED))

        verify(exactly = 0) { fakePipeline.reportExternalFailure(any(), any()) }
        assertEquals(listOf("camera:uvc:2"), detached)
    }

    @Test
    fun `an unrelated broadcast action is ignored`() {
        registeredReceiver.onReceive(mockk<Context>(), intentFor("some.other.action"))

        assertEquals(emptyList<VideoDevice>(), attached)
        assertEquals(emptyList<String>(), detached)
    }

    @Test
    fun `stop unregisters the receiver`() {
        var unregistered = false
        val trackingRegistrar =
            object : ReceiverRegistrar {
                override fun register(
                    receiver: BroadcastReceiver,
                    filter: IntentFilter,
                ) = Unit

                override fun unregister(receiver: BroadcastReceiver) {
                    unregistered = true
                }
            }
        val c =
            UsbHotplugController(
                registrar = trackingRegistrar,
                listVideoDevices = { emptyList() },
                pipeline = { null },
                onAttached = {},
                onDetached = {},
                postDelayed = { _, action -> action() },
            )
        c.start()

        c.stop()

        assertEquals(true, unregistered)
    }

    @Test
    fun `a delayed attach callback firing after stop is ignored`() {
        var pendingAction: (() -> Unit)? = null
        var registered: BroadcastReceiver? = null
        val deferredController =
            UsbHotplugController(
                registrar =
                    object : ReceiverRegistrar {
                        override fun register(
                            receiver: BroadcastReceiver,
                            filter: IntentFilter,
                        ) {
                            registered = receiver
                        }

                        override fun unregister(receiver: BroadcastReceiver) = Unit
                    },
                listVideoDevices = { currentDevices },
                pipeline = { null },
                onAttached = { attached.add(it) },
                onDetached = { detached.add(it) },
                postDelayed = { _, action -> pendingAction = action },
            )
        deferredController.start()
        currentDevices = listOf(backCamera, uvcDevice)
        registered!!.onReceive(mockk<Context>(), intentFor(UsbManager.ACTION_USB_DEVICE_ATTACHED))
        deferredController.stop()

        pendingAction!!.invoke()

        assertEquals(emptyList<VideoDevice>(), attached)
    }

    @Test
    fun `an attach immediately reports a new UVC_LIBUVC device without waiting for the Camera2 settle delay`() {
        var pendingAction: (() -> Unit)? = null
        var registered: BroadcastReceiver? = null
        val deferredController =
            UsbHotplugController(
                registrar =
                    object : ReceiverRegistrar {
                        override fun register(
                            receiver: BroadcastReceiver,
                            filter: IntentFilter,
                        ) {
                            registered = receiver
                        }

                        override fun unregister(receiver: BroadcastReceiver) = Unit
                    },
                listVideoDevices = { currentDevices },
                pipeline = { null },
                onAttached = { attached.add(it) },
                onDetached = { detached.add(it) },
                postDelayed = { _, action -> pendingAction = action },
            )
        deferredController.start()
        currentDevices = listOf(backCamera, libuvcDevice)

        registered!!.onReceive(mockk<Context>(), intentFor(UsbManager.ACTION_USB_DEVICE_ATTACHED))

        // Reported immediately before the delayed Camera2 settle callback ever runs.
        assertEquals(listOf(libuvcDevice), attached)

        // Running the settle pass later does not duplicate the already-reported libuvc device.
        pendingAction!!.invoke()
        assertEquals(listOf(libuvcDevice), attached)
    }

    @Test
    fun `an attach emits UVC_LIBUVC immediately and UVC_CAMERA2 once Camera2 settles without duplicating`() {
        var pendingAction: (() -> Unit)? = null
        var registered: BroadcastReceiver? = null
        val deferredController =
            UsbHotplugController(
                registrar =
                    object : ReceiverRegistrar {
                        override fun register(
                            receiver: BroadcastReceiver,
                            filter: IntentFilter,
                        ) {
                            registered = receiver
                        }

                        override fun unregister(receiver: BroadcastReceiver) = Unit
                    },
                listVideoDevices = { currentDevices },
                pipeline = { null },
                onAttached = { attached.add(it) },
                onDetached = { detached.add(it) },
                postDelayed = { _, action -> pendingAction = action },
            )
        deferredController.start()
        currentDevices = listOf(backCamera, libuvcDevice)

        registered!!.onReceive(mockk<Context>(), intentFor(UsbManager.ACTION_USB_DEVICE_ATTACHED))
        assertEquals(listOf(libuvcDevice), attached)

        // Camera2 HAL surfaces the external camera during the settle window.
        currentDevices = listOf(backCamera, uvcDevice, libuvcDevice)
        pendingAction!!.invoke()

        assertEquals(listOf(libuvcDevice, uvcDevice), attached)
    }

    @Test
    fun `a detach of an active UVC_LIBUVC streaming device reports USB_DETACHED and calls onDetached`() {
        currentDevices = listOf(backCamera, libuvcDevice)
        registeredReceiver.onReceive(mockk<Context>(), intentFor(UsbManager.ACTION_USB_DEVICE_ATTACHED))
        val fakePipeline = mockk<GazerPipeline>(relaxed = true)
        every { fakePipeline.activeVideoDeviceId } returns "usb:uvc:1002"
        pipeline = fakePipeline
        currentDevices = listOf(backCamera)

        registeredReceiver.onReceive(mockk<Context>(), intentFor(UsbManager.ACTION_USB_DEVICE_DETACHED))

        verify { fakePipeline.reportExternalFailure(GazerErrorCode.USB_DETACHED, "USB capture device detached: usb:uvc:1002") }
        assertEquals(listOf("usb:uvc:1002"), detached)
    }

    @Test
    fun `a pre-attached UVC_LIBUVC device present at start is tracked and triggers USB_DETACHED on detach`() {
        currentDevices = listOf(backCamera, libuvcDevice)
        val preAttachedController =
            UsbHotplugController(
                registrar = registrar,
                listVideoDevices = { currentDevices },
                pipeline = { pipeline },
                onAttached = { attached.add(it) },
                onDetached = { detached.add(it) },
                postDelayed = { _, action -> action() },
            )
        preAttachedController.start()
        val fakePipeline = mockk<GazerPipeline>(relaxed = true)
        every { fakePipeline.activeVideoDeviceId } returns "usb:uvc:1002"
        pipeline = fakePipeline
        currentDevices = listOf(backCamera)

        registeredReceiver.onReceive(mockk<Context>(), intentFor(UsbManager.ACTION_USB_DEVICE_DETACHED))

        verify { fakePipeline.reportExternalFailure(GazerErrorCode.USB_DETACHED, any()) }
        assertEquals(listOf("usb:uvc:1002"), detached)
    }

    @Test
    fun `ContextReceiverRegistrar forwards register and unregister to Context`() {
        val context = mockk<Context>(relaxed = true)
        val receiver = mockk<BroadcastReceiver>(relaxed = true)
        val filter = IntentFilter(UsbManager.ACTION_USB_DEVICE_ATTACHED)
        val contextRegistrar = ContextReceiverRegistrar(context)

        contextRegistrar.register(receiver, filter)
        contextRegistrar.unregister(receiver)

        verify { context.registerReceiver(receiver, filter) }
        verify { context.unregisterReceiver(receiver) }
    }
}
