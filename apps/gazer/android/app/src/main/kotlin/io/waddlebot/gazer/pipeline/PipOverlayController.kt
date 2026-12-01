package io.waddlebot.gazer.pipeline

import android.content.Context
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import com.pedro.encoder.input.video.Camera2ApiManager
import com.pedro.encoder.input.video.CameraHelper
import com.pedro.library.generic.GenericStream
import com.pedro.library.view.GlStreamInterface
import io.waddlebot.gazer.pipeline.sources.CameraIds
import io.waddlebot.gazer.pipeline.sources.CameraManagerIds

/** Abstraction over the Camera2 session backing a PiP overlay surface. */
interface PipCameraTarget {
    fun hasCamera(deviceId: String): Boolean

    fun open(
        deviceId: String,
        surfaceTexture: SurfaceTexture,
        width: Int,
        height: Int,
        fps: Int,
    ): Boolean

    fun close()
}

/** Abstraction over RootEncoder's GL filter chain for adding/clearing the PiP overlay filter. */
interface PipFilterTarget {
    fun installFilter(
        cameraWidth: Int,
        cameraHeight: Int,
        onSurfaceReady: (SurfaceTexture) -> Unit,
        onReleased: () -> Unit,
    )

    fun clearFilters()

    fun isGlRunning(): Boolean

    fun filtersCount(): Int
}

/**
 * Production [PipCameraTarget] backed by RootEncoder's [Camera2ApiManager]. Only opens one
 * facing (`FRONT` or `BACK`) at a time and serializes open/close under [lock].
 */
class AndroidPipCameraTarget(
    private val context: Context,
    private val cameraIdsProvider: () -> CameraIds? = {
        (context.getSystemService(Context.CAMERA_SERVICE) as? CameraManager)?.let(::CameraManagerIds)
    },
    private val managerFactory: (Context) -> Camera2ApiManager = { Camera2ApiManager(it) },
) : PipCameraTarget {
    private val lock = Any()
    private var manager: Camera2ApiManager? = null

    override fun hasCamera(deviceId: String): Boolean {
        val characteristicsFacing =
            when (deviceId) {
                PIP_CAMERA_FRONT_ID -> CameraCharacteristics.LENS_FACING_FRONT
                PIP_CAMERA_BACK_ID -> CameraCharacteristics.LENS_FACING_BACK
                else -> return false
            }
        return runCatching { cameraIdsProvider()?.byFacing(characteristicsFacing) != null }.getOrElse { false }
    }

    override fun open(
        deviceId: String,
        surfaceTexture: SurfaceTexture,
        width: Int,
        height: Int,
        fps: Int,
    ): Boolean {
        val facing = facingFor(deviceId) ?: return false
        return synchronized(lock) {
            runCatching {
                val mgr = getOrCreateManager()
                if (mgr.isRunning) {
                    mgr.closeCamera(true)
                }
                mgr.prepareCamera(surfaceTexture, width, height, fps, facing)
                mgr.openCameraFacing(facing)
                true
            }.getOrElse { false }
        }
    }

    override fun close() {
        synchronized(lock) {
            runCatching { manager?.closeCamera(true) }
        }
    }

    private fun getOrCreateManager(): Camera2ApiManager =
        synchronized(lock) {
            manager ?: managerFactory(context).also { manager = it }
        }

    private fun facingFor(deviceId: String): CameraHelper.Facing? =
        when (deviceId) {
            PIP_CAMERA_FRONT_ID -> CameraHelper.Facing.FRONT
            PIP_CAMERA_BACK_ID -> CameraHelper.Facing.BACK
            else -> null
        }
}

/** Production [PipFilterTarget] backed by [GenericStream.getGlInterface]. */
class RootEncoderPipFilterTarget(
    private val glInterfaceProvider: () -> GlStreamInterface,
) : PipFilterTarget {
    override fun installFilter(
        cameraWidth: Int,
        cameraHeight: Int,
        onSurfaceReady: (SurfaceTexture) -> Unit,
        onReleased: () -> Unit,
    ) {
        glInterfaceProvider().setFilter(
            PipCameraFilterRender(
                cameraWidth = cameraWidth,
                cameraHeight = cameraHeight,
                onSurfaceReady = onSurfaceReady,
                onFilterReleased = onReleased,
            ),
        )
    }

    override fun clearFilters() {
        runCatching { glInterfaceProvider().clearFilters() }
    }

    override fun isGlRunning(): Boolean = runCatching { glInterfaceProvider().isRunning() }.getOrElse { false }

    override fun filtersCount(): Int = runCatching { glInterfaceProvider().filtersCount() }.getOrElse { 0 }
}

/**
 * Coordinates the optional bottom-left Camera2 PiP overlay across GL starts/stops and pipeline
 * teardown. Never holds [lock] across [PipCameraTarget] or [PipFilterTarget] calls (R28).
 */
class PipOverlayController(
    private val cameraTarget: PipCameraTarget,
    private val filterTarget: PipFilterTarget,
) {
    private val lock = Any()
    private var activeConfig: PipOverlayConfig? = null
    private var generation = 0L
    private var filterArmed = false

    /**
     * Validates and arms a PiP overlay for [deviceId] on a [streamWidth]x[streamHeight] stream at
     * [fps]. Returns `false` if [deviceId] is invalid, dimensions/fps are non-positive, or the
     * requested camera is unavailable on the device.
     */
    fun configure(
        deviceId: String,
        streamWidth: Int,
        streamHeight: Int,
        fps: Int,
    ): Boolean {
        if (!isSupportedPipDeviceId(deviceId) || streamWidth <= 0 || streamHeight <= 0 || fps <= 0) {
            return false
        }
        val available = runCatching { cameraTarget.hasCamera(deviceId) }.getOrElse { false }
        if (!available) return false

        val myGeneration: Long
        synchronized(lock) {
            generation += 1
            myGeneration = generation
            activeConfig = PipOverlayConfig(deviceId, streamWidth, streamHeight, fps)
            filterArmed = true
        }
        runCatching { cameraTarget.close() }
        armFilter(PipOverlayConfig(deviceId, streamWidth, streamHeight, fps), myGeneration)
        return true
    }

    /**
     * Re-arms the GL PiP filter before `startPreview` or `startStream` if a previous preview stop
     * cleared `filterRenders` while the pipeline stayed `READY`.
     */
    fun ensureArmedBeforeGlStart() {
        val cfg: PipOverlayConfig?
        val myGeneration: Long
        val shouldArm: Boolean
        synchronized(lock) {
            cfg = activeConfig
            myGeneration = generation
            shouldArm = cfg != null && !filterArmed
            if (shouldArm) filterArmed = true
        }
        if (shouldArm && cfg != null) {
            armFilter(cfg, myGeneration)
        }
    }

    /** Detaches the PiP camera and clears any installed GL filter. Idempotent; never throws. */
    fun detach() {
        synchronized(lock) {
            generation += 1
            activeConfig = null
            filterArmed = false
        }
        runCatching { cameraTarget.close() }
        runCatching { filterTarget.clearFilters() }
    }

    private fun armFilter(
        cfg: PipOverlayConfig,
        filterGeneration: Long,
    ) {
        val (camW, camH) = choosePipCaptureResolution(cfg.streamWidth, cfg.streamHeight)
        runCatching {
            filterTarget.installFilter(
                cameraWidth = camW,
                cameraHeight = camH,
                onSurfaceReady = { surfaceTexture -> handleSurfaceReady(filterGeneration, surfaceTexture) },
                onReleased = { handleFilterReleased(filterGeneration) },
            )
        }
    }

    private fun handleSurfaceReady(
        expectedGeneration: Long,
        surfaceTexture: SurfaceTexture,
    ) {
        val cfg: PipOverlayConfig
        synchronized(lock) {
            val active = activeConfig
            if (active == null || generation != expectedGeneration) return
            cfg = active
        }
        val (camW, camH) = choosePipCaptureResolution(cfg.streamWidth, cfg.streamHeight)
        val opened =
            runCatching {
                cameraTarget.open(cfg.deviceId, surfaceTexture, camW, camH, cfg.fps)
            }.getOrElse { false }
        if (!opened) {
            runCatching { cameraTarget.close() }
            return
        }
        val stillCurrent = synchronized(lock) { activeConfig != null && generation == expectedGeneration }
        if (!stillCurrent) {
            runCatching { cameraTarget.close() }
        }
    }

    private fun handleFilterReleased(releasedGeneration: Long) {
        val shouldClose: Boolean
        synchronized(lock) {
            shouldClose = generation == releasedGeneration
            if (shouldClose) {
                filterArmed = false
            }
        }
        if (shouldClose) {
            runCatching { cameraTarget.close() }
        }
    }
}
