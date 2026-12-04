package io.waddlebot.gazer.pipeline.sources

import android.graphics.SurfaceTexture
import android.view.Surface
import com.pedro.encoder.input.sources.OrientationConfig
import com.pedro.encoder.input.sources.OrientationForced
import com.pedro.encoder.input.sources.video.VideoSource
import io.waddlebot.gazer.pigeon.GazerErrorCode

/**
 * Thrown by [LibuvcVideoSource.start] when native `uvc_start_streaming` (or `Surface` creation)
 * fails after an open succeeded, so [io.waddlebot.gazer.pipeline.GazerPipeline.start] aborts
 * loudly with [GazerErrorCode.UVC_OPEN_FAILED] instead of publishing a silent black stream.
 */
class UvcStreamStartException(
    message: String,
    cause: Throwable? = null,
) : IllegalStateException(message, cause)

/**
 * RootEncoder [VideoSource] backed by the native `libgazer_uvc.so` bridge (`libusb` + `libuvc` +
 * `libjpeg-turbo` + `libyuv`) for devices without Android's Camera2 `LENS_FACING_EXTERNAL` HAL.
 *
 * Lifecycle and resource ordering:
 * - [open] opens the [UsbDeviceOpener] connection and calls [UvcNativeBridge.open] once to
 *   negotiate MJPEG/YUY2 geometry before RootEncoder's `prepareVideo` runs. [create] reuses that
 *   pre-opened handle instead of opening the USB device a second time (and falls back to opening
 *   lazily if invoked standalone).
 * - [start] wraps RootEncoder's [SurfaceTexture] in a [Surface] via [surfaceFactory] and passes it
 *   to [UvcNativeBridge.startStreaming] for `ANativeWindow` rendering.
 * - [stop] calls [UvcNativeBridge.stopStreaming] BEFORE releasing the [Surface], so native frame
 *   callbacks never post into a destroyed window.
 * - [release] calls [stop], then [UvcNativeBridge.close], and ONLY AFTER that closes
 *   [OpenedUsbDevice], guaranteeing the USB file descriptor stays valid for the entire native
 *   handle lifetime and never leaks. Both [stop] and [release] are idempotent.
 */
class LibuvcVideoSource(
    private val usbDeviceId: Int,
    private val deviceOpener: UsbDeviceOpener,
    private val nativeBridge: UvcNativeBridge,
    private val surfaceFactory: (SurfaceTexture) -> Surface = { Surface(it) },
) : VideoSource() {
    private val lock = Any()

    private var openedDevice: OpenedUsbDevice? = null
    private var nativeHandle: Long = 0L
    private var activeSurface: Surface? = null
    private var released: Boolean = false

    @Volatile
    private var running: Boolean = false

    @Volatile
    var negotiatedWidth: Int = 0
        private set

    @Volatile
    var negotiatedHeight: Int = 0
        private set

    @Volatile
    var negotiatedFps: Int = 0
        private set

    @Volatile
    var negotiatedFormat: UvcPixelFormat? = null
        private set

    /**
     * Opens the USB capture device and negotiates a supported MJPEG/YUY2 stream mode against the
     * requested dimensions/fps. Idempotent if already open; closes the USB connection immediately on
     * any open or negotiation failure so the file descriptor never leaks.
     */
    fun open(
        requestedWidth: Int,
        requestedHeight: Int,
        requestedFps: Int,
    ): UvcOpenResult {
        synchronized(lock) {
            if (released) {
                return UvcOpenResult.Failure(
                    error = GazerErrorCode.UVC_OPEN_FAILED,
                    detail = "LibuvcVideoSource is already released",
                )
            }
            val existingFormat = negotiatedFormat
            if (nativeHandle != 0L && existingFormat != null) {
                return UvcOpenResult.Success(
                    handle = nativeHandle,
                    width = negotiatedWidth,
                    height = negotiatedHeight,
                    fps = negotiatedFps,
                    format = existingFormat,
                )
            }
        }

        val opened =
            runCatching { deviceOpener.open(usbDeviceId) }.getOrNull()
                ?: return UvcOpenResult.Failure(
                    error = GazerErrorCode.UVC_OPEN_FAILED,
                    detail = "Unable to open USB device $usbDeviceId",
                )

        val result =
            runCatching {
                nativeBridge.open(opened.fd, requestedWidth, requestedHeight, requestedFps)
            }.getOrElse { cause ->
                runCatching { opened.close() }
                return UvcOpenResult.Failure(
                    error = GazerErrorCode.UVC_OPEN_FAILED,
                    detail = "libuvc open threw ${cause::class.java.simpleName}",
                )
            }

        if (result !is UvcOpenResult.Success) {
            runCatching { opened.close() }
            return result
        }

        val abandonedDueToRelease: Boolean
        synchronized(lock) {
            if (released || nativeHandle != 0L) {
                abandonedDueToRelease = true
            } else {
                abandonedDueToRelease = false
                openedDevice = opened
                nativeHandle = result.handle
                negotiatedWidth = result.width
                negotiatedHeight = result.height
                negotiatedFps = result.fps
                negotiatedFormat = result.format
            }
        }
        if (abandonedDueToRelease) {
            runCatching { nativeBridge.close(result.handle) }
            runCatching { opened.close() }
            return UvcOpenResult.Failure(
                error = GazerErrorCode.UVC_OPEN_FAILED,
                detail = "LibuvcVideoSource released while opening USB device $usbDeviceId",
            )
        }
        return result
    }

    override fun create(
        width: Int,
        height: Int,
        fps: Int,
        rotation: Int,
    ): Boolean {
        synchronized(lock) {
            if (released) return false
            if (nativeHandle != 0L) return true
        }
        return open(width, height, fps) is UvcOpenResult.Success
    }

    override fun start(surfaceTexture: SurfaceTexture) {
        this.surfaceTexture = surfaceTexture
        val handleToStart: Long
        val bufferWidth: Int
        val bufferHeight: Int
        synchronized(lock) {
            if (released || running || nativeHandle == 0L) return
            handleToStart = nativeHandle
            bufferWidth = negotiatedWidth
            bufferHeight = negotiatedHeight
        }

        if (bufferWidth > 0 && bufferHeight > 0) {
            surfaceTexture.setDefaultBufferSize(bufferWidth, bufferHeight)
        }
        val surface =
            runCatching { surfaceFactory(surfaceTexture) }.getOrElse { cause ->
                throw UvcStreamStartException("Unable to create Surface for USB device $usbDeviceId", cause)
            }
        var startCause: Throwable? = null
        val started =
            runCatching { nativeBridge.startStreaming(handleToStart, surface) }.getOrElse { cause ->
                startCause = cause
                false
            }
        if (!started) {
            runCatching { surface.release() }
            throw UvcStreamStartException("libuvc startStreaming failed for USB device $usbDeviceId", startCause)
        }

        val racedWithRelease: Boolean
        synchronized(lock) {
            if (released || nativeHandle != handleToStart) {
                racedWithRelease = true
            } else {
                racedWithRelease = false
                activeSurface = surface
                running = true
            }
        }
        if (racedWithRelease) {
            runCatching { nativeBridge.stopStreaming(handleToStart) }
            runCatching { surface.release() }
        }
    }

    override fun stop() {
        val handleToStop: Long
        val surfaceToRelease: Surface?
        synchronized(lock) {
            handleToStop = if (running) nativeHandle else 0L
            surfaceToRelease = activeSurface
            running = false
            activeSurface = null
        }
        if (handleToStop != 0L) {
            runCatching { nativeBridge.stopStreaming(handleToStop) }
        }
        runCatching { surfaceToRelease?.release() }
    }

    override fun release() {
        stop()
        val handleToClose: Long
        val deviceToClose: OpenedUsbDevice?
        synchronized(lock) {
            handleToClose = nativeHandle
            deviceToClose = openedDevice
            nativeHandle = 0L
            openedDevice = null
            released = true
        }
        if (handleToClose != 0L) {
            runCatching { nativeBridge.close(handleToClose) }
        }
        runCatching { deviceToClose?.close() }
    }

    override fun isRunning(): Boolean = running

    /**
     * Forces landscape with zero GL camera-sensor rotation (`cameraOrientation = 0`,
     * `shouldHandleOrientation = false` in RootEncoder's `GlStreamInterface`): libuvc decodes
     * upright RGBA frames directly into the `SurfaceTexture`, unlike phone camera sensors that sit
     * at a 90/270-degree hardware mount angle. Without this override RootEncoder rotates the
     * landscape capture feed sideways via `CameraHelper.getCameraOrientation()`.
     */
    override fun getOrientationConfig(): OrientationConfig = OrientationConfig(forced = OrientationForced.LANDSCAPE)
}
