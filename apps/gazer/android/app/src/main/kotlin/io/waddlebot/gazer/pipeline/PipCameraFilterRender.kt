package io.waddlebot.gazer.pipeline

import android.content.Context
import android.graphics.SurfaceTexture
import android.hardware.display.DisplayManager
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.opengl.Matrix
import android.os.Handler
import android.os.Looper
import android.view.Display
import com.pedro.encoder.input.gl.render.filters.BaseFilterRender
import com.pedro.encoder.utils.gl.GlUtil
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer

/**
 * Abstraction over OpenGL ES / [GlUtil] calls made by [PipCameraFilterRender], allowing full JVM
 * unit-testing of program compilation, attribute/uniform binding, texture transform updates, and
 * release without requiring a live EGL context.
 */
interface PipGlOperations {
    fun createProgram(
        vertexShader: String,
        fragmentShader: String,
    ): Int

    fun deleteProgram(program: Int)

    fun createExternalTexture(): Int

    fun deleteTexture(textureId: Int)

    fun getAttribLocation(
        program: Int,
        name: String,
    ): Int

    fun getUniformLocation(
        program: Int,
        name: String,
    ): Int

    fun useProgram(program: Int)

    fun setVertexAttribPointer(
        location: Int,
        size: Int,
        strideBytes: Int,
        buffer: FloatBuffer,
    )

    fun disableAttributes(locations: IntArray)

    fun setUniformMatrix4(
        location: Int,
        matrix: FloatArray,
    )

    fun bindTexture2d(
        unit: Int,
        uniformLocation: Int,
        samplerIndex: Int,
        textureId: Int,
    )

    fun bindExternalTexture(
        unit: Int,
        uniformLocation: Int,
        samplerIndex: Int,
        textureId: Int,
    )

    fun setUniform1f(
        location: Int,
        value: Float,
    )
}

/** Production [PipGlOperations] delegating directly to Android's [GLES20] and [GlUtil]. */
object AndroidPipGlOperations : PipGlOperations {
    override fun createProgram(
        vertexShader: String,
        fragmentShader: String,
    ): Int = GlUtil.createProgram(vertexShader, fragmentShader)

    override fun deleteProgram(program: Int) {
        GLES20.glDeleteProgram(program)
    }

    override fun createExternalTexture(): Int {
        val ids = IntArray(1)
        GlUtil.createExternalTextures(1, ids, 0)
        return ids[0]
    }

    override fun deleteTexture(textureId: Int) {
        GLES20.glDeleteTextures(1, intArrayOf(textureId), 0)
    }

    override fun getAttribLocation(
        program: Int,
        name: String,
    ): Int = GLES20.glGetAttribLocation(program, name)

    override fun getUniformLocation(
        program: Int,
        name: String,
    ): Int = GLES20.glGetUniformLocation(program, name)

    override fun useProgram(program: Int) {
        GLES20.glUseProgram(program)
    }

    override fun setVertexAttribPointer(
        location: Int,
        size: Int,
        strideBytes: Int,
        buffer: FloatBuffer,
    ) {
        GLES20.glVertexAttribPointer(location, size, GLES20.GL_FLOAT, false, strideBytes, buffer)
        GLES20.glEnableVertexAttribArray(location)
    }

    override fun disableAttributes(locations: IntArray) {
        GlUtil.disableResources(*locations)
    }

    override fun setUniformMatrix4(
        location: Int,
        matrix: FloatArray,
    ) {
        GLES20.glUniformMatrix4fv(location, 1, false, matrix, 0)
    }

    override fun bindTexture2d(
        unit: Int,
        uniformLocation: Int,
        samplerIndex: Int,
        textureId: Int,
    ) {
        GLES20.glUniform1i(uniformLocation, samplerIndex)
        GLES20.glActiveTexture(unit)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, textureId)
    }

    override fun bindExternalTexture(
        unit: Int,
        uniformLocation: Int,
        samplerIndex: Int,
        textureId: Int,
    ) {
        GLES20.glUniform1i(uniformLocation, samplerIndex)
        GLES20.glActiveTexture(unit)
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, textureId)
    }

    override fun setUniform1f(
        location: Int,
        value: Float,
    ) {
        GLES20.glUniform1f(location, value)
    }
}

/**
 * RootEncoder [BaseFilterRender] compositing an external OES [SurfaceTexture] feed from a phone
 * camera into the bottom-left corner of the primary UVC stream FBO.
 *
 * Uses a dedicated `uObjectSTMatrix` uniform populated from [SurfaceTexture.getTransformMatrix] so
 * Camera2 HAL sensor orientation is honored without distorting the background UVC coordinates, and
 * suppresses alpha until the first Camera2 frame arrives so no black corner box flashes during open.
 */
class PipCameraFilterRender(
    private val cameraWidth: Int,
    private val cameraHeight: Int,
    private val onSurfaceReady: (SurfaceTexture) -> Unit,
    private val onFilterReleased: () -> Unit,
    private val gl: PipGlOperations = AndroidPipGlOperations,
    private val surfaceTextureFactory: (Int) -> SurfaceTexture = { SurfaceTexture(it) },
    private val mainPoster: (Runnable) -> Unit = { Handler(Looper.getMainLooper()).post(it) },
    private val displayRotationProvider: (Context) -> Int = { ctx ->
        ctx.getSystemService(DisplayManager::class.java)?.getDisplay(Display.DEFAULT_DISPLAY)?.rotation ?: 0
    },
) : BaseFilterRender() {
    companion object {
        private const val VERTEX_STRIDE_FLOATS = 7
        private const val VERTEX_STRIDE_BYTES = VERTEX_STRIDE_FLOATS * Float.SIZE_BYTES

        private const val VERTEX_SHADER =
            """
            attribute vec4 aPosition;
            attribute vec4 aTextureCoord;
            attribute vec4 aTextureObjectCoord;
            uniform mat4 uMVPMatrix;
            uniform mat4 uSTMatrix;
            uniform mat4 uObjectSTMatrix;
            varying vec2 vTextureCoord;
            varying vec2 vTextureObjectCoord;
            void main() {
              gl_Position = uMVPMatrix * aPosition;
              vTextureCoord = (uSTMatrix * aTextureCoord).xy;
              vTextureObjectCoord = (uObjectSTMatrix * aTextureObjectCoord).xy;
            }
            """

        private const val FRAGMENT_SHADER =
            """
            #extension GL_OES_EGL_image_external : require
            precision mediump float;
            uniform samplerExternalOES uObject;
            uniform sampler2D uSampler;
            uniform float uAlpha;
            varying vec2 vTextureCoord;
            varying vec2 vTextureObjectCoord;
            void main() {
              vec4 color = texture2D(uSampler, vTextureCoord);
              if (vTextureObjectCoord.x < 0.0 || vTextureObjectCoord.x > 1.0 ||
                  vTextureObjectCoord.y < 0.0 || vTextureObjectCoord.y > 1.0) {
                gl_FragColor = color;
              } else {
                vec4 surfaceColor = texture2D(uObject, vTextureObjectCoord);
                gl_FragColor = mix(color, surfaceColor, surfaceColor.a * uAlpha);
              }
            }
            """
    }

    private var program = -1
    private var aPositionHandle = -1
    private var aTextureHandle = -1
    private var aTextureObjectHandle = -1
    private var uMvpMatrixHandle = -1
    private var uStMatrixHandle = -1
    private var uObjectStMatrixHandle = -1
    private var uSamplerHandle = -1
    private var uObjectHandle = -1
    private var uAlphaHandle = -1

    private var externalTextureId = -1
    private var surfaceTexture: SurfaceTexture? = null
    private var appContext: Context? = null
    private var lastClockwiseDegrees = Int.MIN_VALUE

    @Volatile
    private var hasFrame = false

    @Volatile
    private var released = false

    private val objectStMatrix = FloatArray(16)
    private val vertexBuffer: FloatBuffer =
        ByteBuffer
            .allocateDirect(4 * VERTEX_STRIDE_BYTES)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()

    init {
        Matrix.setIdentityM(MVPMatrix, 0)
        Matrix.setIdentityM(STMatrix, 0)
        Matrix.setIdentityM(objectStMatrix, 0)
        updateGeometry(16, 9, 0)
    }

    public override fun initGlFilter(context: Context) {
        appContext = context.applicationContext ?: context
        program = gl.createProgram(VERTEX_SHADER.trimIndent(), FRAGMENT_SHADER.trimIndent())
        aPositionHandle = gl.getAttribLocation(program, "aPosition")
        aTextureHandle = gl.getAttribLocation(program, "aTextureCoord")
        aTextureObjectHandle = gl.getAttribLocation(program, "aTextureObjectCoord")
        uMvpMatrixHandle = gl.getUniformLocation(program, "uMVPMatrix")
        uStMatrixHandle = gl.getUniformLocation(program, "uSTMatrix")
        uObjectStMatrixHandle = gl.getUniformLocation(program, "uObjectSTMatrix")
        uSamplerHandle = gl.getUniformLocation(program, "uSampler")
        uObjectHandle = gl.getUniformLocation(program, "uObject")
        uAlphaHandle = gl.getUniformLocation(program, "uAlpha")

        externalTextureId = gl.createExternalTexture()
        hasFrame = false
        val st =
            surfaceTextureFactory(externalTextureId).apply {
                setDefaultBufferSize(cameraWidth, cameraHeight)
                setOnFrameAvailableListener { hasFrame = true }
            }
        surfaceTexture = st
        updateGeometryForDisplay()
        mainPoster(Runnable { onSurfaceReady(st) })
    }

    public override fun drawFilter() {
        val st = surfaceTexture
        if (st != null) {
            st.updateTexImage()
            st.getTransformMatrix(objectStMatrix)
        }
        updateGeometryForDisplay()

        gl.useProgram(program)
        vertexBuffer.position(0)
        gl.setVertexAttribPointer(aPositionHandle, 3, VERTEX_STRIDE_BYTES, vertexBuffer)
        vertexBuffer.position(3)
        gl.setVertexAttribPointer(aTextureHandle, 2, VERTEX_STRIDE_BYTES, vertexBuffer)
        vertexBuffer.position(5)
        gl.setVertexAttribPointer(aTextureObjectHandle, 2, VERTEX_STRIDE_BYTES, vertexBuffer)

        gl.setUniformMatrix4(uMvpMatrixHandle, MVPMatrix)
        gl.setUniformMatrix4(uStMatrixHandle, STMatrix)
        gl.setUniformMatrix4(uObjectStMatrixHandle, objectStMatrix)

        gl.bindTexture2d(GLES20.GL_TEXTURE0, uSamplerHandle, 0, previousTexId)
        gl.bindExternalTexture(GLES20.GL_TEXTURE1, uObjectHandle, 1, externalTextureId)
        gl.setUniform1f(uAlphaHandle, if (hasFrame && externalTextureId != -1) 1f else 0f)
    }

    public override fun disableResources() {
        gl.disableAttributes(intArrayOf(aPositionHandle, aTextureHandle, aTextureObjectHandle))
    }

    override fun release() {
        if (program != -1) {
            gl.deleteProgram(program)
            program = -1
        }
        if (externalTextureId != -1) {
            gl.deleteTexture(externalTextureId)
            externalTextureId = -1
        }
        hasFrame = false
        runCatching { surfaceTexture?.setOnFrameAvailableListener(null) }
        runCatching { surfaceTexture?.release() }
        surfaceTexture = null
        if (!released) {
            released = true
            onFilterReleased()
        }
    }

    private fun updateGeometryForDisplay() {
        val ctx = appContext ?: return
        val cw = cameraClockwiseRotation(displayRotationProvider(ctx))
        if (cw != lastClockwiseDegrees) {
            updateGeometry(width.coerceAtLeast(1), height.coerceAtLeast(1), cw)
        }
    }

    private fun updateGeometry(
        streamWidth: Int,
        streamHeight: Int,
        clockwiseDegrees: Int,
    ) {
        lastClockwiseDegrees = clockwiseDegrees
        val rect =
            computeBottomLeftPipRect(
                streamWidth = streamWidth,
                streamHeight = streamHeight,
                cameraWidth = cameraWidth,
                cameraHeight = cameraHeight,
                clockwiseDegrees = clockwiseDegrees,
            )
        val vertices = buildPipQuadVertices(rect, clockwiseDegrees)
        vertexBuffer.position(0)
        vertexBuffer.put(vertices)
        vertexBuffer.position(0)
    }
}
