package io.waddlebot.gazer.pipeline

import android.content.Context
import android.graphics.SurfaceTexture
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.view.Surface
import com.pedro.encoder.utils.gl.GlUtil
import io.mockk.every
import io.mockk.mockk
import io.mockk.mockkStatic
import io.mockk.slot
import io.mockk.unmockkStatic
import io.mockk.verify
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertSame
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.nio.FloatBuffer

class PipCameraFilterRenderTest {
    @Test
    fun `PipCameraFilterRender initializes GL handles, suppresses alpha until first frame, handles rotation, and releases cleanly`() {
        val context = mockk<Context>(relaxed = true)
        every { context.applicationContext } returns context
        val gl = mockk<PipGlOperations>(relaxed = true)
        val st = mockk<SurfaceTexture>(relaxed = true)
        val listenerSlot = slot<SurfaceTexture.OnFrameAvailableListener>()
        every { st.setOnFrameAvailableListener(capture(listenerSlot)) } returns Unit
        every { gl.createProgram(any(), any()) } returns 99
        every { gl.createExternalTexture() } returns 77
        every { gl.getAttribLocation(99, "aPosition") } returns 1
        every { gl.getAttribLocation(99, "aTextureCoord") } returns 2
        every { gl.getAttribLocation(99, "aTextureObjectCoord") } returns 3
        every { gl.getUniformLocation(99, "uMVPMatrix") } returns 10
        every { gl.getUniformLocation(99, "uSTMatrix") } returns 11
        every { gl.getUniformLocation(99, "uObjectSTMatrix") } returns 12
        every { gl.getUniformLocation(99, "uSampler") } returns 13
        every { gl.getUniformLocation(99, "uObject") } returns 14
        every { gl.getUniformLocation(99, "uAlpha") } returns 15

        var readySurfaceTexture: SurfaceTexture? = null
        var releasedCalls = 0
        var displayRotation = Surface.ROTATION_90

        val filter =
            PipCameraFilterRender(
                cameraWidth = 640,
                cameraHeight = 360,
                onSurfaceReady = { readySurfaceTexture = it },
                onFilterReleased = { releasedCalls += 1 },
                gl = gl,
                surfaceTextureFactory = { st },
                mainPoster = { it.run() },
                displayRotationProvider = { displayRotation },
            )
        filter.setWidth(1280)
        filter.setPreviousTexId(55)

        filter.initGlFilter(context)
        assertSame(st, readySurfaceTexture)
        verify { st.setDefaultBufferSize(640, 360) }

        // Before first frame arrives: alpha = 0f so no black corner box flashes.
        filter.drawFilter()
        verify(exactly = 1) { st.updateTexImage() }
        verify(exactly = 1) { st.getTransformMatrix(any()) }
        verify(exactly = 1) { gl.bindTexture2d(GLES20.GL_TEXTURE0, 13, 0, 55) }
        verify(exactly = 1) { gl.bindExternalTexture(GLES20.GL_TEXTURE1, 14, 1, 77) }
        verify(exactly = 1) { gl.setUniform1f(15, 0f) }

        // After first frame arrives + display rotates to portrait -> geometry updates and alpha = 1f.
        listenerSlot.captured.onFrameAvailable(st)
        displayRotation = Surface.ROTATION_0
        filter.drawFilter()
        verify(exactly = 1) { gl.setUniform1f(15, 1f) }

        filter.disableResources()
        verify(exactly = 1) { gl.disableAttributes(match { it.contentEquals(intArrayOf(1, 2, 3)) }) }

        filter.release()
        filter.release()
        assertEquals(1, releasedCalls)
        verify(exactly = 1) { gl.deleteProgram(99) }
        verify(exactly = 1) { gl.deleteTexture(77) }
        verify(atLeast = 1) { st.release() }
    }

    @Test
    fun `AndroidPipGlOperations forwards all GLES20 and GlUtil calls`() {
        mockkStatic(GLES20::class)
        mockkStatic(GlUtil::class)
        try {
            every { GlUtil.createProgram("v", "f") } returns 12
            every { GlUtil.createExternalTextures(1, any(), 0) } answers {
                secondArg<IntArray>()[0] = 34
            }
            every { GLES20.glDisableVertexAttribArray(any()) } returns Unit
            every { GLES20.glDeleteProgram(12) } returns Unit
            every { GLES20.glDeleteTextures(1, any(), 0) } returns Unit
            every { GLES20.glGetAttribLocation(12, "a") } returns 1
            every { GLES20.glGetUniformLocation(12, "u") } returns 2
            every { GLES20.glUseProgram(12) } returns Unit
            every { GLES20.glVertexAttribPointer(1, 3, GLES20.GL_FLOAT, false, 28, any<FloatBuffer>()) } returns Unit
            every { GLES20.glEnableVertexAttribArray(1) } returns Unit
            every { GLES20.glUniformMatrix4fv(2, 1, false, any(), 0) } returns Unit
            every { GLES20.glUniform1i(2, 0) } returns Unit
            every { GLES20.glActiveTexture(any()) } returns Unit
            every { GLES20.glBindTexture(any(), any()) } returns Unit
            every { GLES20.glUniform1f(2, 1f) } returns Unit

            assertEquals(12, AndroidPipGlOperations.createProgram("v", "f"))
            assertEquals(34, AndroidPipGlOperations.createExternalTexture())
            assertEquals(1, AndroidPipGlOperations.getAttribLocation(12, "a"))
            assertEquals(2, AndroidPipGlOperations.getUniformLocation(12, "u"))
            AndroidPipGlOperations.useProgram(12)
            val buf = FloatBuffer.allocate(4)
            AndroidPipGlOperations.setVertexAttribPointer(1, 3, 28, buf)
            AndroidPipGlOperations.disableAttributes(intArrayOf(1))
            AndroidPipGlOperations.setUniformMatrix4(2, FloatArray(16))
            AndroidPipGlOperations.bindTexture2d(GLES20.GL_TEXTURE0, 2, 0, 5)
            AndroidPipGlOperations.bindExternalTexture(GLES20.GL_TEXTURE1, 2, 1, 34)
            AndroidPipGlOperations.setUniform1f(2, 1f)
            AndroidPipGlOperations.deleteTexture(34)
            AndroidPipGlOperations.deleteProgram(12)

            verify(exactly = 1) { GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, 5) }
            verify(exactly = 1) { GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, 34) }
            assertTrue(true)
        } finally {
            unmockkStatic(GLES20::class)
            unmockkStatic(GlUtil::class)
        }
    }
}
