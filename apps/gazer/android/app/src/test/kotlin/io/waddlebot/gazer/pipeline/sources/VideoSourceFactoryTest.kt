package io.waddlebot.gazer.pipeline.sources

import android.content.Context
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.hardware.usb.UsbDevice
import com.pedro.encoder.input.sources.video.Camera2Source
import com.pedro.encoder.input.sources.video.VideoSource
import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import io.waddlebot.gazer.pigeon.GazerErrorCode
import io.waddlebot.gazer.pigeon.VideoDeviceKind
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

/**
 * VideoSourceFactory covers list()/create()/negotiate()/onPrepared() using a fake CameraIds,
 * a fake UsbCaptureDeviceNames-backed lister, and fake libuvc seams, so no real CameraManager,
 * UsbManager, JNI library, or camera hardware is required.
 */
class VideoSourceFactoryTest {
    private class FakeCameraIds(
        private val byFacingMap: Map<Int, String> = emptyMap(),
        private val external: List<String> = emptyList(),
        private val options: Map<String, List<CameraStreamOption>> = emptyMap(),
    ) : CameraIds {
        override fun byFacing(facing: Int): String? = byFacingMap[facing]

        override fun externalIds(): List<String> = external

        override fun streamOptions(cameraId: String): List<CameraStreamOption> = options[cameraId] ?: emptyList()
    }

    /** Context stub satisfying Camera2Source's constructor (Context.getSystemService(CAMERA_SERVICE) as CameraManager). */
    private fun fakeContext(): Context {
        val context = mockk<Context>()
        val cameraManager = mockk<CameraManager>(relaxed = true)
        every { context.getSystemService(Context.CAMERA_SERVICE) } returns cameraManager
        return context
    }

    private fun noCaptureDeviceNames(): UsbCaptureDeviceNames = UsbCaptureDeviceNames(UsbDeviceLister { emptyList() })

    private fun fakeUsbCaptureDevice(
        deviceId: Int = 1002,
        vendorId: Int = 1817,
        productId: Int = 55,
        productName: String? = "AVerMedia Live Gamer",
    ): UsbDevice =
        mockk<UsbDevice>().apply {
            every { this@apply.deviceId } returns deviceId
            every { deviceClass } returns 14
            every { interfaceCount } returns 0
            every { this@apply.vendorId } returns vendorId
            every { this@apply.productId } returns productId
            every { this@apply.productName } returns productName
        }

    @Test
    fun `isUvcDeviceId recognizes both camera-uvc and usb-uvc prefixes`() {
        assertTrue(isUvcDeviceId("camera:uvc:2"))
        assertTrue(isUvcDeviceId("usb:uvc:1002"))
        assertFalse(isUvcDeviceId("camera:back"))
        assertFalse(isUvcDeviceId("camera:front"))
    }

    @Test
    fun `list returns both cameras when both facings exist`() {
        val ids =
            FakeCameraIds(
                byFacingMap =
                    mapOf(
                        CameraCharacteristics.LENS_FACING_BACK to "0",
                        CameraCharacteristics.LENS_FACING_FRONT to "1",
                    ),
            )
        val devices = VideoSourceFactory(fakeContext(), ids, noCaptureDeviceNames()).list()

        assertEquals(2, devices.size)
        assertEquals("camera:back", devices[0].id)
        assertEquals(VideoDeviceKind.BACK_CAMERA, devices[0].kind)
        assertEquals("camera:front", devices[1].id)
        assertEquals(VideoDeviceKind.FRONT_CAMERA, devices[1].kind)
    }

    @Test
    fun `list omits front camera when hardware lacks it`() {
        val ids = FakeCameraIds(byFacingMap = mapOf(CameraCharacteristics.LENS_FACING_BACK to "0"))
        val devices = VideoSourceFactory(fakeContext(), ids, noCaptureDeviceNames()).list()

        assertEquals(1, devices.size)
        assertEquals("camera:back", devices[0].id)
    }

    @Test
    fun `list returns empty when the device has no camera and no external id`() {
        val devices = VideoSourceFactory(fakeContext(), FakeCameraIds(), noCaptureDeviceNames()).list()

        assertEquals(0, devices.size)
    }

    @Test
    fun `default captureDeviceNames parameter yields generic UVC naming`() {
        val ids = FakeCameraIds(external = listOf("2"))
        val devices = VideoSourceFactory(fakeContext(), ids).list()

        assertEquals(1, devices.size)
        assertEquals("camera:uvc:2", devices[0].id)
        assertEquals("USB capture card", devices[0].name)
        assertNull(devices[0].vendorId)
        assertNull(devices[0].productId)
    }

    @Test
    fun `create builds a back camera source without throwing`() {
        val factory = VideoSourceFactory(fakeContext(), FakeCameraIds(), noCaptureDeviceNames())

        val source = factory.create("camera:back")

        assertEquals(false, source.isRunning())
    }

    @Test
    fun `create builds a front camera source without throwing`() {
        val factory = VideoSourceFactory(fakeContext(), FakeCameraIds(), noCaptureDeviceNames())

        val source = factory.create("camera:front")

        assertEquals(false, source.isRunning())
    }

    @Test
    fun `create rejects unknown and malformed device ids`() {
        val factory = VideoSourceFactory(fakeContext(), FakeCameraIds(), noCaptureDeviceNames())

        assertThrows(IllegalArgumentException::class.java) { factory.create("camera:external") }
        assertThrows(IllegalArgumentException::class.java) { factory.create("camera:uvc:") }
        assertThrows(IllegalArgumentException::class.java) { factory.create("usb:uvc:") }
        assertThrows(IllegalArgumentException::class.java) { factory.create("usb:uvc:not-a-number") }
    }

    @Test
    fun `list surfaces an external Camera2 id as a UVC_CAMERA2 device with a generic name when no USB match exists`() {
        val ids = FakeCameraIds(external = listOf("2"))
        val devices = VideoSourceFactory(fakeContext(), ids, noCaptureDeviceNames()).list()

        assertEquals(1, devices.size)
        assertEquals("camera:uvc:2", devices[0].id)
        assertEquals(VideoDeviceKind.UVC_CAMERA2, devices[0].kind)
        assertEquals("USB capture card", devices[0].name)
        assertNull(devices[0].vendorId)
        assertNull(devices[0].productId)
    }

    @Test
    fun `list names a Camera2 UVC device and emits matching libuvc entry when one USB capture card is attached`() {
        val ids = FakeCameraIds(external = listOf("2"))
        val device = fakeUsbCaptureDevice(deviceId = 1002, vendorId = 1817, productId = 55, productName = "AVerMedia Live Gamer")
        val names = UsbCaptureDeviceNames(UsbDeviceLister { listOf(device) })

        val devices = VideoSourceFactory(fakeContext(), ids, names).list()

        assertEquals(2, devices.size)
        assertEquals("camera:uvc:2", devices[0].id)
        assertEquals(VideoDeviceKind.UVC_CAMERA2, devices[0].kind)
        assertEquals("AVerMedia Live Gamer", devices[0].name)
        assertEquals(1817L, devices[0].vendorId)
        assertEquals(55L, devices[0].productId)

        assertEquals("usb:uvc:1002", devices[1].id)
        assertEquals(VideoDeviceKind.UVC_LIBUVC, devices[1].kind)
        assertEquals("AVerMedia Live Gamer", devices[1].name)
        assertEquals(1817L, devices[1].vendorId)
        assertEquals(55L, devices[1].productId)
    }

    @Test
    fun `list surfaces USB capture devices as UVC_LIBUVC even when Camera2 exposes no external camera`() {
        val d1 = fakeUsbCaptureDevice(deviceId = 1001, vendorId = 2893, productId = 10, productName = "Elgato Cam Link")
        val d2 = fakeUsbCaptureDevice(deviceId = 1002, vendorId = 4176, productId = 20, productName = null)
        val names = UsbCaptureDeviceNames(UsbDeviceLister { listOf(d1, d2) })

        val devices = VideoSourceFactory(fakeContext(), FakeCameraIds(), names).list()

        assertEquals(2, devices.size)
        assertEquals("usb:uvc:1001", devices[0].id)
        assertEquals(VideoDeviceKind.UVC_LIBUVC, devices[0].kind)
        assertEquals("Elgato Cam Link", devices[0].name)
        assertEquals(2893L, devices[0].vendorId)
        assertEquals(10L, devices[0].productId)

        assertEquals("usb:uvc:1002", devices[1].id)
        assertEquals(VideoDeviceKind.UVC_LIBUVC, devices[1].kind)
        assertEquals("USB capture card", devices[1].name)
        assertEquals(4176L, devices[1].vendorId)
        assertEquals(20L, devices[1].productId)
    }

    @Test
    fun `create for a UVC device id builds a plain unopened Camera2Source`() {
        val factory = VideoSourceFactory(fakeContext(), FakeCameraIds(external = listOf("2")), noCaptureDeviceNames())

        val source = factory.create("camera:uvc:2")

        assertTrue(source is Camera2Source)
        assertEquals(false, source.isRunning())
    }

    @Test
    fun `create for a libuvc device id builds an unopened LibuvcVideoSource`() {
        val factory = VideoSourceFactory(fakeContext(), FakeCameraIds(), noCaptureDeviceNames())

        val source = factory.create("usb:uvc:1002")

        assertTrue(source is LibuvcVideoSource)
        assertEquals(false, source.isRunning())
    }

    @Test
    fun `negotiate passes phone-camera requests through unchanged`() {
        val factory = VideoSourceFactory(fakeContext(), FakeCameraIds(), noCaptureDeviceNames())

        val result = factory.negotiate("camera:back", requestedWidth = 1280L, requestedHeight = 720L, requestedFps = 30L)

        assertEquals(NegotiatedFormat(1280L, 720L, 30L, "H264/AAC"), result)
    }

    @Test
    fun `negotiate maps a UVC request to the nearest supported option`() {
        val ids =
            FakeCameraIds(
                external = listOf("2"),
                options = mapOf("2" to listOf(CameraStreamOption(1280, 720, 30), CameraStreamOption(640, 480, 30))),
            )
        val factory = VideoSourceFactory(fakeContext(), ids, noCaptureDeviceNames())

        val result = factory.negotiate("camera:uvc:2", requestedWidth = 1920L, requestedHeight = 1080L, requestedFps = 30L)

        assertEquals(NegotiatedFormat(1280L, 720L, 30L, "H264/AAC"), result)
    }

    @Test
    fun `negotiate falls back to pass-through when the UVC device reports no options`() {
        val ids = FakeCameraIds(external = listOf("2"))
        val factory = VideoSourceFactory(fakeContext(), ids, noCaptureDeviceNames())

        val result = factory.negotiate("camera:uvc:2", requestedWidth = 1920L, requestedHeight = 1080L, requestedFps = 30L)

        assertEquals(NegotiatedFormat(1920L, 1080L, 30L, "H264/AAC"), result)
    }

    @Test
    fun `source-aware negotiate opens LibuvcVideoSource once and reports MJPEG, YUY2, or failure codes`() {
        val opened =
            mockk<OpenedUsbDevice>(relaxed = true).apply {
                every { fd } returns 88
            }
        val bridge = mockk<UvcNativeBridge>(relaxed = true)
        every { bridge.open(88, 1920, 1080, 60) } returns
            UvcOpenResult.Success(handle = 500L, width = 1280, height = 720, fps = 30, format = UvcPixelFormat.MJPEG)

        val factory =
            VideoSourceFactory(
                context = fakeContext(),
                cameraIds = FakeCameraIds(),
                captureDeviceNames = noCaptureDeviceNames(),
                usbDeviceOpener = UsbDeviceOpener { if (it == 1002) opened else null },
                uvcBridge = bridge,
            )

        val libuvcSource = factory.create("usb:uvc:1002")
        val ok = factory.negotiate("usb:uvc:1002", libuvcSource, 1920L, 1080L, 60L)
        assertEquals(VideoNegotiationResult.Success(NegotiatedFormat(1280L, 720L, 30L, "MJPEG")), ok)
        libuvcSource.release()

        every { bridge.open(88, 1920, 1080, 30) } returns
            UvcOpenResult.Failure(GazerErrorCode.UVC_NO_USABLE_FORMAT, "unsupported")
        val failingSource = factory.create("usb:uvc:1002")
        val noFmt = factory.negotiate("usb:uvc:1002", failingSource, 1920L, 1080L, 30L)
        assertEquals(VideoNegotiationResult.Failure(GazerErrorCode.UVC_NO_USABLE_FORMAT, "unsupported"), noFmt)

        val missingSource = factory.create("usb:uvc:9999")
        val openFailed = factory.negotiate("usb:uvc:9999", missingSource, 1280L, 720L, 30L)
        assertTrue(openFailed is VideoNegotiationResult.Failure)
        assertEquals(GazerErrorCode.UVC_OPEN_FAILED, (openFailed as VideoNegotiationResult.Failure).error)

        // Non-libuvc source delegates to the 4-arg negotiate().
        val phoneSource = factory.create("camera:back")
        val phoneResult = factory.negotiate("camera:back", phoneSource, 1280L, 720L, 30L)
        assertEquals(VideoNegotiationResult.Success(NegotiatedFormat(1280L, 720L, 30L, "H264/AAC")), phoneResult)
    }

    @Test
    fun `onPrepared opens the external camera id once the source is running`() {
        val factory = VideoSourceFactory(fakeContext(), FakeCameraIds(external = listOf("2")), noCaptureDeviceNames())
        val source = mockk<Camera2Source>(relaxed = true)

        factory.onPrepared("camera:uvc:2", source)

        verify { source.openCameraId("2") }
    }

    @Test
    fun `onPrepared is a no-op for non-UVC device ids`() {
        val factory = VideoSourceFactory(fakeContext(), FakeCameraIds(), noCaptureDeviceNames())
        val source = mockk<Camera2Source>(relaxed = true)

        factory.onPrepared("camera:back", source)

        verify(exactly = 0) { source.openCameraId(any()) }
    }

    @Test
    fun `onPrepared is a no-op when the video source is not a Camera2Source`() {
        val factory = VideoSourceFactory(fakeContext(), FakeCameraIds(external = listOf("2")), noCaptureDeviceNames())
        val source = mockk<VideoSource>(relaxed = true)

        factory.onPrepared("camera:uvc:2", source)
    }
}
