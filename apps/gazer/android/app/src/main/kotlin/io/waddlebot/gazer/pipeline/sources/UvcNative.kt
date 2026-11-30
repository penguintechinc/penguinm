package io.waddlebot.gazer.pipeline.sources

import android.view.Surface
import androidx.annotation.Keep
import io.waddlebot.gazer.pigeon.GazerErrorCode

/** Negotiated pixel format reported by `libgazer_uvc.so` (matches JNI contract codes 1 and 2). */
enum class UvcPixelFormat(
    val code: Int,
    val label: String,
) {
    MJPEG(1, "MJPEG"),
    YUY2(2, "YUY2"),
    ;

    companion object {
        /** Maps a native format code (`1` = MJPEG, `2` = YUY2) to its enum value, or null if unknown. */
        fun fromCode(code: Int): UvcPixelFormat? = entries.firstOrNull { it.code == code }
    }
}

/** Result of opening and format-negotiating a UVC device through [UvcNativeBridge.open]. */
sealed class UvcOpenResult {
    data class Success(
        val handle: Long,
        val width: Int,
        val height: Int,
        val fps: Int,
        val format: UvcPixelFormat,
    ) : UvcOpenResult()

    data class Failure(
        val error: GazerErrorCode,
        val detail: String,
    ) : UvcOpenResult()

    companion object {
        const val STATUS_OK = 0L
        const val STATUS_OPEN_FAILED = -1L
        const val STATUS_NO_USABLE_FORMAT = -2L
        const val RESULT_ARRAY_SIZE = 6

        /**
         * Parses the 6-element `LongArray` returned by [JniUvcNativeBridge.nativeOpen]:
         * `[statusCode, nativeHandle, negotiatedWidth, negotiatedHeight, negotiatedFps, formatCode]`.
         */
        fun fromNativeArray(raw: LongArray): UvcOpenResult {
            if (raw.size < RESULT_ARRAY_SIZE) {
                return Failure(
                    error = GazerErrorCode.UVC_OPEN_FAILED,
                    detail = "Malformed libuvc open result (length=${raw.size})",
                )
            }
            val status = raw[0]
            return when (status) {
                STATUS_OK -> parseSuccess(raw)
                STATUS_NO_USABLE_FORMAT ->
                    Failure(
                        error = GazerErrorCode.UVC_NO_USABLE_FORMAT,
                        detail = "UVC device reported no usable MJPEG or YUY2 stream format",
                    )
                STATUS_OPEN_FAILED ->
                    Failure(
                        error = GazerErrorCode.UVC_OPEN_FAILED,
                        detail = "libuvc failed to open USB device",
                    )
                else ->
                    Failure(
                        error = GazerErrorCode.UVC_OPEN_FAILED,
                        detail = "libuvc open failed with unexpected status $status",
                    )
            }
        }

        private fun parseSuccess(raw: LongArray): UvcOpenResult {
            val handle = raw[1]
            val width = raw[2].toInt()
            val height = raw[3].toInt()
            val fps = raw[4].toInt()
            val format = UvcPixelFormat.fromCode(raw[5].toInt())
            if (handle == 0L || width <= 0 || height <= 0 || fps <= 0 || format == null) {
                return Failure(
                    error = GazerErrorCode.UVC_OPEN_FAILED,
                    detail = "Invalid libuvc open result fields (handle=$handle, ${width}x$height@$fps, format=${raw[5]})",
                )
            }
            return Success(
                handle = handle,
                width = width,
                height = height,
                fps = fps,
                format = format,
            )
        }
    }
}

/**
 * Kotlin-facing seam over `libgazer_uvc.so` so [LibuvcVideoSource] and [VideoSourceFactory] can
 * be unit-tested on the JVM without loading the Android NDK shared library.
 */
interface UvcNativeBridge {
    fun open(
        fd: Int,
        width: Int,
        height: Int,
        fps: Int,
    ): UvcOpenResult

    fun startStreaming(
        handle: Long,
        surface: Surface,
    ): Boolean

    fun stopStreaming(handle: Long)

    fun close(handle: Long)
}

/**
 * Fail-loud default [UvcNativeBridge] used only when no production JNI bridge is wired (e.g., JVM
 * tests exercising phone/Camera2 paths). Never pretends to succeed.
 */
object UnavailableUvcNativeBridge : UvcNativeBridge {
    override fun open(
        fd: Int,
        width: Int,
        height: Int,
        fps: Int,
    ): UvcOpenResult =
        UvcOpenResult.Failure(
            error = GazerErrorCode.UVC_OPEN_FAILED,
            detail = "libuvc native bridge is not configured",
        )

    override fun startStreaming(
        handle: Long,
        surface: Surface,
    ): Boolean = false

    override fun stopStreaming(handle: Long) = Unit

    override fun close(handle: Long) = Unit
}

/**
 * Production JNI bridge into `libgazer_uvc.so`.
 *
 * Annotated with `@Keep` so R8/ProGuard never strips or renames the class or its four `external`
 * entry points matching `Java_io_waddlebot_gazer_pipeline_sources_JniUvcNativeBridge_*` in
 * `libuvc_bridge.cpp`. Library loading is deferred to [ensureLoaded] on the first native call so
 * constructing this object in JVM unit tests (`GazerFlutterBindingsTest`, `StreamPipelineFactoryTest`)
 * never throws `UnsatisfiedLinkError`.
 */
@Keep
class JniUvcNativeBridge : UvcNativeBridge {
    companion object {
        const val LIBRARY_NAME = "gazer_uvc"

        @Volatile
        private var loaded = false

        /** Loads `libgazer_uvc.so` at most once across the process lifetime. */
        fun ensureLoaded() {
            if (!loaded) {
                synchronized(this) {
                    if (!loaded) {
                        System.loadLibrary(LIBRARY_NAME)
                        loaded = true
                    }
                }
            }
        }
    }

    override fun open(
        fd: Int,
        width: Int,
        height: Int,
        fps: Int,
    ): UvcOpenResult {
        ensureLoaded()
        return UvcOpenResult.fromNativeArray(nativeOpen(fd, width, height, fps))
    }

    override fun startStreaming(
        handle: Long,
        surface: Surface,
    ): Boolean {
        ensureLoaded()
        return nativeStartStreaming(handle, surface) == 0
    }

    override fun stopStreaming(handle: Long) {
        ensureLoaded()
        nativeStopStreaming(handle)
    }

    override fun close(handle: Long) {
        ensureLoaded()
        nativeClose(handle)
    }

    external fun nativeOpen(
        fd: Int,
        width: Int,
        height: Int,
        fps: Int,
    ): LongArray

    external fun nativeStartStreaming(
        handle: Long,
        surface: Surface,
    ): Int

    external fun nativeStopStreaming(handle: Long)

    external fun nativeClose(handle: Long)
}
