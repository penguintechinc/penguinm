package io.waddlebot.gazer.pipeline.sources

import android.content.Context
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import com.pedro.encoder.input.sources.video.Camera2Source
import com.pedro.encoder.input.sources.video.VideoSource
import io.waddlebot.gazer.pigeon.GazerErrorCode
import io.waddlebot.gazer.pigeon.VideoDevice
import io.waddlebot.gazer.pigeon.VideoDeviceKind

/** Prefix for a Camera2-external (UVC-via-Camera2) device id: `"camera:uvc:<cameraId>"`. */
const val UVC_DEVICE_PREFIX = "camera:uvc:"

/** Prefix for a libuvc (UVC-via-USB-fd) device id: `"usb:uvc:<usbDeviceId>"`. */
const val LIBUVC_DEVICE_PREFIX = "usb:uvc:"

/** True when [deviceId] addresses any external UVC capture card (Camera2 external or libuvc). */
fun isUvcDeviceId(deviceId: String): Boolean = deviceId.startsWith(UVC_DEVICE_PREFIX) || deviceId.startsWith(LIBUVC_DEVICE_PREFIX)

/**
 * Resolved capture geometry and wire format: identical to the request (`"H264/AAC"`) for phone
 * cameras (which scale digitally to any size); narrowed to the nearest mode a UVC/Camera2-external
 * device supports, or to the native `libuvc`-negotiated geometry and pixel format (`"MJPEG"` /
 * `"YUY2"`) for a `usb:uvc:*` device.
 */
data class NegotiatedFormat(
    val width: Long,
    val height: Long,
    val fps: Long,
    val format: String = "H264/AAC",
)

/** Outcome of negotiating geometry/format against a concrete [VideoSource]. */
sealed class VideoNegotiationResult {
    data class Success(
        val negotiated: NegotiatedFormat,
    ) : VideoNegotiationResult()

    data class Failure(
        val error: GazerErrorCode,
        val detail: String,
    ) : VideoNegotiationResult()
}

/**
 * Resolves a Pigeon video device id to a physical Android camera, indirected behind an interface
 * so tests can fake CameraManager without Robolectric.
 */
interface CameraIds {
    /** Returns the camera id for [facing] (a CameraCharacteristics.LENS_FACING_* constant), or null if absent. */
    fun byFacing(facing: Int): String?

    /** Every camera id whose LENS_FACING is LENS_FACING_EXTERNAL (M2: UVC-via-Camera2 devices). */
    fun externalIds(): List<String>

    /** Every (size, max fps) mode [cameraId] advertises, for Camera2FormatNegotiator to choose from. */
    fun streamOptions(cameraId: String): List<CameraStreamOption>
}

/**
 * Production [CameraIds] backed by the real [CameraManager].
 *
 * `cameraIdList`/`getCameraCharacteristics` throw `CameraAccessException` when the camera service
 * is unavailable or the camera is disabled by device policy. This feeds `listVideoDevices()`, a
 * non-suspend Pigeon method, so an escaping throw would reach Dart as a PlatformException on a
 * plain device-list query; "this device has no usable camera right now" is exactly a null/empty
 * answer, so it is reported as one.
 */
class CameraManagerIds(
    private val cameraManager: CameraManager,
) : CameraIds {
    override fun byFacing(facing: Int): String? {
        try {
            for (id in cameraManager.cameraIdList) {
                val characteristics = cameraManager.getCameraCharacteristics(id)
                if (characteristics.get(CameraCharacteristics.LENS_FACING) == facing) {
                    return id
                }
            }
        } catch (_: CameraAccessException) {
            return null
        }
        return null
    }

    override fun externalIds(): List<String> =
        try {
            cameraManager.cameraIdList.filter { id ->
                cameraManager.getCameraCharacteristics(id).get(CameraCharacteristics.LENS_FACING) ==
                    CameraCharacteristics.LENS_FACING_EXTERNAL
            }
        } catch (_: CameraAccessException) {
            emptyList()
        }

    override fun streamOptions(cameraId: String): List<CameraStreamOption> {
        return try {
            val characteristics = cameraManager.getCameraCharacteristics(cameraId)
            val configMap =
                characteristics.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
                    ?: return emptyList()
            val sizes = configMap.getOutputSizes(SurfaceTexture::class.java) ?: return emptyList()
            val fpsRanges = characteristics.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
            val maxFps = fpsRanges?.maxOfOrNull { it.upper } ?: DEFAULT_MAX_FPS
            sizes.map { CameraStreamOption(width = it.width, height = it.height, maxFps = maxFps) }
        } catch (_: CameraAccessException) {
            emptyList()
        }
    }

    private companion object {
        const val DEFAULT_MAX_FPS = 30
    }
}

/**
 * Lists and creates RootEncoder [VideoSource]s: M1's back/front phone camera, M2's
 * Camera2-external ("`camera:uvc:<id>`") devices, and M3's `libuvc` ("`usb:uvc:<usbDeviceId>`")
 * USB capture devices.
 */
class VideoSourceFactory(
    private val context: Context,
    private val cameraIds: CameraIds,
    private val captureDeviceNames: UsbCaptureDeviceNames = UsbCaptureDeviceNames(UsbDeviceLister { emptyList() }),
    private val usbDeviceOpener: UsbDeviceOpener = NoUsbDeviceOpener,
    private val uvcBridge: UvcNativeBridge = UnavailableUvcNativeBridge,
) {
    /**
     * Lists back/front phone cameras, every external Camera2 id (`camera:uvc:<id>`), and every
     * attached USB capture device (`usb:uvc:<usbDeviceId>`) for Dart's `SourceSelector` to rank
     * and deduplicate.
     */
    fun list(): List<VideoDevice> {
        val devices = mutableListOf<VideoDevice>()
        if (cameraIds.byFacing(CameraCharacteristics.LENS_FACING_BACK) != null) {
            devices.add(VideoDevice(id = "camera:back", kind = VideoDeviceKind.BACK_CAMERA, name = "Back camera"))
        }
        if (cameraIds.byFacing(CameraCharacteristics.LENS_FACING_FRONT) != null) {
            devices.add(VideoDevice(id = "camera:front", kind = VideoDeviceKind.FRONT_CAMERA, name = "Front camera"))
        }
        val captureDevices = captureDeviceNames.all()
        val matched = captureDevices.singleOrNull()
        for (externalId in cameraIds.externalIds()) {
            devices.add(
                VideoDevice(
                    id = "$UVC_DEVICE_PREFIX$externalId",
                    kind = VideoDeviceKind.UVC_CAMERA2,
                    name = matched?.name ?: "USB capture card",
                    vendorId = matched?.vendorId?.toLong(),
                    productId = matched?.productId?.toLong(),
                ),
            )
        }
        for (info in captureDevices) {
            devices.add(
                VideoDevice(
                    id = "$LIBUVC_DEVICE_PREFIX${info.device.deviceId}",
                    kind = VideoDeviceKind.UVC_LIBUVC,
                    name = info.name,
                    vendorId = info.vendorId.toLong(),
                    productId = info.productId.toLong(),
                ),
            )
        }
        return devices
    }

    /**
     * Builds a [VideoSource] for [deviceId]:
     * - `"camera:back"` / `"camera:front"` / `"camera:uvc:<id>"`: a [Camera2Source] (for
     *   `camera:uvc:*`, [onPrepared] opens the external id once the source is running).
     * - `"usb:uvc:<usbDeviceId>"`: a [LibuvcVideoSource] bound to [usbDeviceOpener] and
     *   [uvcBridge], opened once during format negotiation so the USB fd is never double-opened.
     */
    fun create(deviceId: String): VideoSource {
        if (deviceId.startsWith(LIBUVC_DEVICE_PREFIX)) {
            val usbDeviceId =
                deviceId.removePrefix(LIBUVC_DEVICE_PREFIX).toIntOrNull()
                    ?: throw IllegalArgumentException("Invalid libuvc device id: $deviceId")
            return LibuvcVideoSource(
                usbDeviceId = usbDeviceId,
                deviceOpener = usbDeviceOpener,
                nativeBridge = uvcBridge,
            )
        }
        val source = Camera2Source(context)
        when {
            deviceId == "camera:back" -> Unit
            deviceId == "camera:front" -> source.switchCamera()
            deviceId.startsWith(UVC_DEVICE_PREFIX) && deviceId.length > UVC_DEVICE_PREFIX.length -> Unit
            else -> throw IllegalArgumentException("Unknown video device id: $deviceId")
        }
        return source
    }

    /**
     * Opens the external camera id behind [deviceId] on [source], once it is actually running.
     * Called by [io.waddlebot.gazer.pipeline.GazerPipeline.prepare] immediately after a
     * successful `prepareVideo` — RootEncoder's Camera2Source is running by that point. A no-op
     * for phone cameras and [LibuvcVideoSource] (which is already opened via [LibuvcVideoSource.open]).
     */
    fun onPrepared(
        deviceId: String,
        source: VideoSource,
    ) {
        if (deviceId.startsWith(UVC_DEVICE_PREFIX) && source is Camera2Source) {
            source.openCameraId(deviceId.removePrefix(UVC_DEVICE_PREFIX))
        }
    }

    /**
     * Resolves the requested geometry against what [deviceId] can actually deliver for Camera2 and
     * phone-camera sources (stateless — does not open USB hardware). For `usb:uvc:*` sources, use
     * [negotiate] with the live [VideoSource] so negotiation reuses the single opened `libuvc`
     * handle.
     */
    fun negotiate(
        deviceId: String,
        requestedWidth: Long,
        requestedHeight: Long,
        requestedFps: Long,
    ): NegotiatedFormat {
        if (!deviceId.startsWith(UVC_DEVICE_PREFIX)) {
            return NegotiatedFormat(requestedWidth, requestedHeight, requestedFps)
        }
        val cameraId = deviceId.removePrefix(UVC_DEVICE_PREFIX)
        val chosen =
            Camera2FormatNegotiator.negotiate(
                options = cameraIds.streamOptions(cameraId),
                requestedWidth = requestedWidth.toInt(),
                requestedHeight = requestedHeight.toInt(),
                requestedFps = requestedFps.toInt(),
            ) ?: return NegotiatedFormat(requestedWidth, requestedHeight, requestedFps)
        return NegotiatedFormat(chosen.width.toLong(), chosen.height.toLong(), chosen.maxFps.toLong())
    }

    /**
     * Negotiates capture geometry and format for [source]: opens [LibuvcVideoSource] once and
     * surfaces its native `"MJPEG"`/`"YUY2"` format (or [GazerErrorCode.UVC_OPEN_FAILED] /
     * [GazerErrorCode.UVC_NO_USABLE_FORMAT]), and delegates phone/Camera2 sources to the 4-arg
     * [negotiate].
     */
    fun negotiate(
        deviceId: String,
        source: VideoSource,
        requestedWidth: Long,
        requestedHeight: Long,
        requestedFps: Long,
    ): VideoNegotiationResult {
        if (source is LibuvcVideoSource) {
            return when (
                val opened =
                    source.open(
                        requestedWidth = requestedWidth.toInt(),
                        requestedHeight = requestedHeight.toInt(),
                        requestedFps = requestedFps.toInt(),
                    )
            ) {
                is UvcOpenResult.Success ->
                    VideoNegotiationResult.Success(
                        NegotiatedFormat(
                            width = opened.width.toLong(),
                            height = opened.height.toLong(),
                            fps = opened.fps.toLong(),
                            format = opened.format.label,
                        ),
                    )
                is UvcOpenResult.Failure -> VideoNegotiationResult.Failure(opened.error, opened.detail)
            }
        }
        return VideoNegotiationResult.Success(
            negotiate(deviceId, requestedWidth, requestedHeight, requestedFps),
        )
    }
}
