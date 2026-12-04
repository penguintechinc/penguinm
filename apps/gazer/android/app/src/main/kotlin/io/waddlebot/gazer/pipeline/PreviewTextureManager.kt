package io.waddlebot.gazer.pipeline

import android.graphics.SurfaceTexture
import android.view.Surface
import io.flutter.view.TextureRegistry
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Owns one Flutter preview texture entry and the Android [Surface] backed by its [SurfaceTexture].
 * Calling [release] frees the [Surface] strictly before the underlying Flutter texture entry and
 * is idempotent.
 */
interface PreviewTextureHandle {
    val textureId: Long
    val surface: Surface

    fun release()
}

/**
 * Allocates a sized [PreviewTextureHandle] for the additive live output preview. Injectable seam
 * so [PreviewTextureManager] is unit-tested on the JVM without a real Flutter renderer or EGL
 * surface stack.
 */
fun interface PreviewTextureFactory {
    fun create(
        width: Int,
        height: Int,
    ): PreviewTextureHandle
}

/**
 * Production [PreviewTextureFactory] backed by Flutter's [TextureRegistry]. Sizes the
 * [SurfaceTexture] buffer via `setDefaultBufferSize(width, height)` before wrapping it in a
 * [Surface], and guarantees [Surface.release] runs before [TextureRegistry.SurfaceTextureEntry.release].
 */
class AndroidPreviewTextureFactory(
    private val textureRegistry: TextureRegistry,
    private val surfaceFactory: (SurfaceTexture) -> Surface = { Surface(it) },
) : PreviewTextureFactory {
    override fun create(
        width: Int,
        height: Int,
    ): PreviewTextureHandle {
        val entry = textureRegistry.createSurfaceTexture()
        val surface =
            try {
                val surfaceTexture = entry.surfaceTexture()
                surfaceTexture.setDefaultBufferSize(width, height)
                surfaceFactory(surfaceTexture)
            } catch (t: Throwable) {
                runCatching { entry.release() }
                throw t
            }
        return object : PreviewTextureHandle {
            private val released = AtomicBoolean(false)

            override val textureId: Long = entry.id()
            override val surface: Surface = surface

            override fun release() {
                if (!released.compareAndSet(false, true)) return
                runCatching { surface.release() }
                runCatching { entry.release() }
            }
        }
    }
}

/**
 * Coordinates the lifecycle of Flutter's additive output-preview texture against [GazerPipeline].
 *
 * Guarantees three invariants:
 * 1. [GazerPipeline.detachPreview] always runs strictly before [PreviewTextureHandle.release] so
 *    the encoder's GL pipeline never renders into a freed [Surface].
 * 2. Failed or superseded attachments immediately release their allocated [PreviewTextureHandle]
 *    so no Flutter texture entry leaks.
 * 3. Every pipeline/surface call executes outside [lock] (R28 locking discipline).
 */
class PreviewTextureManager(
    private val textureFactory: PreviewTextureFactory,
) {
    private data class ActivePreview(
        val handle: PreviewTextureHandle,
        val pipeline: GazerPipeline,
    )

    private val lock = Any()
    private var active: ActivePreview? = null
    private var generation = 0L

    /**
     * Detaches any prior preview texture, allocates a fresh [width]x[height] texture handle, and
     * attaches its [Surface] to [pipeline]. Returns the Flutter texture ID on success, or `null`
     * when [pipeline] is null, dimensions are non-positive, or attachment fails.
     */
    fun attach(
        pipeline: GazerPipeline?,
        width: Int,
        height: Int,
    ): Long? {
        if (width <= 0 || height <= 0) return null
        if (pipeline == null) {
            detach(null)
            return null
        }

        val myGeneration: Long
        val previous: ActivePreview?
        synchronized(lock) {
            generation += 1
            myGeneration = generation
            previous = active
            active = null
        }
        detachAndRelease(previous)

        val handle = runCatching { textureFactory.create(width, height) }.getOrNull() ?: return null
        val attached = runCatching { pipeline.attachPreview(handle.surface, width, height) }.getOrElse { false }
        if (!attached) {
            runCatching { handle.release() }
            return null
        }

        val stillCurrent: Boolean
        val hasActiveReplacement: Boolean
        synchronized(lock) {
            stillCurrent = generation == myGeneration
            hasActiveReplacement = active != null
            if (stillCurrent) {
                active = ActivePreview(handle, pipeline)
            }
        }
        if (!stillCurrent) {
            if (!hasActiveReplacement) {
                runCatching { pipeline.detachPreview() }
            }
            runCatching { handle.release() }
            return null
        }
        return handle.textureId
    }

    /**
     * Detaches the active preview surface from its [GazerPipeline] (and from [pipeline] if
     * distinct) strictly before releasing the underlying [PreviewTextureHandle]. Safe to call
     * repeatedly and from any teardown path; never throws.
     */
    fun detach(pipeline: GazerPipeline? = null) {
        val previous: ActivePreview?
        synchronized(lock) {
            generation += 1
            previous = active
            active = null
        }
        val previousPipeline = previous?.pipeline
        if (previousPipeline != null) {
            runCatching { previousPipeline.detachPreview() }
        }
        if (pipeline != null && pipeline !== previousPipeline) {
            runCatching { pipeline.detachPreview() }
        }
        previous?.handle?.let { handle ->
            runCatching { handle.release() }
        }
    }

    private fun detachAndRelease(previous: ActivePreview?) {
        if (previous == null) return
        runCatching { previous.pipeline.detachPreview() }
        runCatching { previous.handle.release() }
    }
}
