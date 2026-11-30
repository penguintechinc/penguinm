package io.waddlebot.gazer.pipeline

import android.graphics.SurfaceTexture
import android.view.Surface
import io.flutter.view.TextureRegistry
import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import io.mockk.verifyOrder
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertSame
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Test

/**
 * Unit tests for [AndroidPreviewTextureFactory] and [PreviewTextureManager]: covers buffer sizing
 * order, strict detach-before-release ordering (EGL safety), zero-leak teardown on failure or
 * supersession, and R28 lock-free reentrancy under concurrent detach/attach.
 */
class PreviewTextureManagerTest {
    private fun fakeHandle(id: Long): Pair<PreviewTextureHandle, Surface> {
        val surface = mockk<Surface>(relaxed = true)
        val handle = mockk<PreviewTextureHandle>(relaxed = true)
        every { handle.textureId } returns id
        every { handle.surface } returns surface
        return handle to surface
    }

    @Test
    fun `AndroidPreviewTextureFactory sets default buffer size before creating Surface and releases Surface before entry`() {
        val registry = mockk<TextureRegistry>()
        val entry = mockk<TextureRegistry.SurfaceTextureEntry>(relaxed = true)
        val surfaceTexture = mockk<SurfaceTexture>(relaxed = true)
        val surface = mockk<Surface>(relaxed = true)
        val surfaceFactory = mockk<(SurfaceTexture) -> Surface>()
        every { registry.createSurfaceTexture() } returns entry
        every { entry.surfaceTexture() } returns surfaceTexture
        every { entry.id() } returns 42L
        every { surfaceFactory.invoke(surfaceTexture) } returns surface

        val handle = AndroidPreviewTextureFactory(registry, surfaceFactory).create(1280, 720)

        assertEquals(42L, handle.textureId)
        assertSame(surface, handle.surface)
        verifyOrder {
            registry.createSurfaceTexture()
            entry.surfaceTexture()
            surfaceTexture.setDefaultBufferSize(1280, 720)
            surfaceFactory.invoke(surfaceTexture)
        }

        handle.release()
        handle.release()

        verifyOrder {
            surface.release()
            entry.release()
        }
        verify(exactly = 1) { surface.release() }
        verify(exactly = 1) { entry.release() }
    }

    @Test
    fun `AndroidPreviewTextureFactory releases entry when Surface creation throws`() {
        val registry = mockk<TextureRegistry>()
        val entry = mockk<TextureRegistry.SurfaceTextureEntry>(relaxed = true)
        val surfaceTexture = mockk<SurfaceTexture>(relaxed = true)
        every { registry.createSurfaceTexture() } returns entry
        every { entry.surfaceTexture() } returns surfaceTexture

        val factory =
            AndroidPreviewTextureFactory(registry) {
                throw IllegalStateException("surface failed")
            }

        assertThrows(IllegalStateException::class.java) { factory.create(640, 360) }
        verify(exactly = 1) { entry.release() }
    }

    @Test
    fun `AndroidPreviewTextureFactory still releases entry when surface release throws`() {
        val registry = mockk<TextureRegistry>()
        val entry = mockk<TextureRegistry.SurfaceTextureEntry>(relaxed = true)
        val surfaceTexture = mockk<SurfaceTexture>(relaxed = true)
        val surface = mockk<Surface>(relaxed = true)
        every { registry.createSurfaceTexture() } returns entry
        every { entry.surfaceTexture() } returns surfaceTexture
        every { entry.id() } returns 9L
        every { surface.release() } throws RuntimeException("egl dead")

        val handle = AndroidPreviewTextureFactory(registry) { surface }.create(640, 360)
        handle.release()

        verify(exactly = 1) { entry.release() }
    }

    @Test
    fun `AndroidPreviewTextureFactory default surface factory allocates a Surface on JVM stubs`() {
        val registry = mockk<TextureRegistry>()
        val entry = mockk<TextureRegistry.SurfaceTextureEntry>(relaxed = true)
        val surfaceTexture = mockk<SurfaceTexture>(relaxed = true)
        every { registry.createSurfaceTexture() } returns entry
        every { entry.surfaceTexture() } returns surfaceTexture
        every { entry.id() } returns 77L

        val handle = AndroidPreviewTextureFactory(registry).create(640, 360)

        assertEquals(77L, handle.textureId)
        assertNotNull(handle.surface)
        handle.release()
        verify(exactly = 1) { entry.release() }
    }

    @Test
    fun `attach creates a handle, attaches its surface to the pipeline, and returns the texture id`() {
        val (handle, surface) = fakeHandle(11L)
        val pipeline = mockk<GazerPipeline>(relaxed = true)
        every { pipeline.attachPreview(surface, 960, 540) } returns true
        val manager = PreviewTextureManager { _, _ -> handle }

        val id = manager.attach(pipeline, 960, 540)

        assertEquals(11L, id)
        verify(exactly = 1) { pipeline.attachPreview(surface, 960, 540) }
        verify(exactly = 0) { handle.release() }
    }

    @Test
    fun `attach rejects non-positive dimensions without allocating a texture`() {
        val factory = mockk<PreviewTextureFactory>()
        val pipeline = mockk<GazerPipeline>(relaxed = true)
        val manager = PreviewTextureManager(factory)

        assertNull(manager.attach(pipeline, 0, 540))
        assertNull(manager.attach(pipeline, 960, 0))
        assertNull(manager.attach(pipeline, -10, 540))
        assertNull(manager.attach(pipeline, 960, -1))
        verify(exactly = 0) { factory.create(any(), any()) }
        verify(exactly = 0) { pipeline.attachPreview(any(), any(), any()) }
    }

    @Test
    fun `attach with null pipeline detaches and releases any prior handle and returns null`() {
        val (handle, surface) = fakeHandle(12L)
        val pipeline = mockk<GazerPipeline>(relaxed = true)
        every { pipeline.attachPreview(surface, 640, 360) } returns true
        val factory = mockk<PreviewTextureFactory>()
        every { factory.create(640, 360) } returns handle
        val manager = PreviewTextureManager(factory)

        assertEquals(12L, manager.attach(pipeline, 640, 360))
        assertNull(manager.attach(null, 640, 360))

        verifyOrder {
            pipeline.detachPreview()
            handle.release()
        }
        verify(exactly = 1) { factory.create(any(), any()) }
    }

    @Test
    fun `attach releases handle immediately when pipeline rejects preview attachment`() {
        val (handle, surface) = fakeHandle(13L)
        val pipeline = mockk<GazerPipeline>(relaxed = true)
        every { pipeline.attachPreview(surface, 640, 360) } returns false
        val manager = PreviewTextureManager { _, _ -> handle }

        assertNull(manager.attach(pipeline, 640, 360))
        verify(exactly = 1) { handle.release() }
    }

    @Test
    fun `attach releases handle immediately when pipeline attachPreview throws`() {
        val (handle, surface) = fakeHandle(14L)
        val pipeline = mockk<GazerPipeline>(relaxed = true)
        every { pipeline.attachPreview(surface, 640, 360) } throws IllegalStateException("gl error")
        val manager = PreviewTextureManager { _, _ -> handle }

        assertNull(manager.attach(pipeline, 640, 360))
        verify(exactly = 1) { handle.release() }
    }

    @Test
    fun `attach returns null when texture factory throws`() {
        val pipeline = mockk<GazerPipeline>(relaxed = true)
        val manager = PreviewTextureManager { _, _ -> throw RuntimeException("renderer detached") }

        assertNull(manager.attach(pipeline, 640, 360))
        verify(exactly = 0) { pipeline.attachPreview(any(), any(), any()) }
    }

    @Test
    fun `detach always calls pipeline detachPreview strictly before handle release and is idempotent`() {
        val (handle, surface) = fakeHandle(15L)
        val pipeline = mockk<GazerPipeline>(relaxed = true)
        every { pipeline.attachPreview(surface, 1280, 720) } returns true
        val manager = PreviewTextureManager { _, _ -> handle }

        assertEquals(15L, manager.attach(pipeline, 1280, 720))
        manager.detach(pipeline)
        manager.detach(pipeline)

        verifyOrder {
            pipeline.detachPreview()
            handle.release()
        }
        verify(exactly = 1) { handle.release() }
    }

    @Test
    fun `detach with null pipeline still detaches the stored pipeline before releasing handle`() {
        val (handle, surface) = fakeHandle(16L)
        val pipeline = mockk<GazerPipeline>(relaxed = true)
        every { pipeline.attachPreview(surface, 640, 360) } returns true
        val manager = PreviewTextureManager { _, _ -> handle }

        assertEquals(16L, manager.attach(pipeline, 640, 360))
        manager.detach(null)
        manager.detach(null)

        verifyOrder {
            pipeline.detachPreview()
            handle.release()
        }
        verify(exactly = 1) { pipeline.detachPreview() }
        verify(exactly = 1) { handle.release() }
    }

    @Test
    fun `detach with a distinct pipeline detaches both stored and supplied pipelines before releasing handle`() {
        val (handle, surface) = fakeHandle(17L)
        val oldPipeline = mockk<GazerPipeline>(relaxed = true)
        val newPipeline = mockk<GazerPipeline>(relaxed = true)
        every { oldPipeline.attachPreview(surface, 640, 360) } returns true
        val manager = PreviewTextureManager { _, _ -> handle }

        assertEquals(17L, manager.attach(oldPipeline, 640, 360))
        manager.detach(newPipeline)

        verifyOrder {
            oldPipeline.detachPreview()
            newPipeline.detachPreview()
            handle.release()
        }
    }

    @Test
    fun `re-attaching detaches and releases the prior handle before attaching the replacement`() {
        val (handle1, surface1) = fakeHandle(21L)
        val (handle2, surface2) = fakeHandle(22L)
        val handles = ArrayDeque(listOf(handle1, handle2))
        val pipeline = mockk<GazerPipeline>(relaxed = true)
        every { pipeline.attachPreview(surface1, 640, 360) } returns true
        every { pipeline.attachPreview(surface2, 1280, 720) } returns true
        val manager = PreviewTextureManager { _, _ -> handles.removeFirst() }

        assertEquals(21L, manager.attach(pipeline, 640, 360))
        assertEquals(22L, manager.attach(pipeline, 1280, 720))

        verifyOrder {
            pipeline.attachPreview(surface1, 640, 360)
            pipeline.detachPreview()
            handle1.release()
            pipeline.attachPreview(surface2, 1280, 720)
        }
        verify(exactly = 0) { handle2.release() }
    }

    @Test
    fun `concurrent detach during attach detaches and releases the in-flight handle and returns null`() {
        val (handle, surface) = fakeHandle(31L)
        val pipeline = mockk<GazerPipeline>(relaxed = true)
        val manager = PreviewTextureManager { _, _ -> handle }
        every { pipeline.attachPreview(surface, 640, 360) } answers {
            manager.detach(pipeline)
            true
        }

        assertNull(manager.attach(pipeline, 640, 360))
        verifyOrder {
            pipeline.attachPreview(surface, 640, 360)
            pipeline.detachPreview()
            handle.release()
        }
    }

    @Test
    fun `concurrent replacement attach during attach releases stale handle without detaching the active replacement`() {
        val (handle1, surface1) = fakeHandle(41L)
        val (handle2, surface2) = fakeHandle(42L)
        val handles = ArrayDeque(listOf(handle1, handle2))
        val pipeline = mockk<GazerPipeline>(relaxed = true)
        val manager = PreviewTextureManager { _, _ -> handles.removeFirst() }
        every { pipeline.attachPreview(surface2, 1280, 720) } returns true
        every { pipeline.attachPreview(surface1, 640, 360) } answers {
            assertEquals(42L, manager.attach(pipeline, 1280, 720))
            true
        }

        assertNull(manager.attach(pipeline, 640, 360))
        verify(exactly = 1) { handle1.release() }
        verify(exactly = 0) { handle2.release() }
        verify(exactly = 0) { pipeline.detachPreview() }
    }
}
