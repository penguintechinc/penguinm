package io.waddlebot.gazer.pipeline

import android.content.Context
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCharacteristics
import com.pedro.encoder.input.video.Camera2ApiManager
import com.pedro.encoder.input.video.CameraHelper
import com.pedro.library.view.GlStreamInterface
import io.mockk.Runs
import io.mockk.every
import io.mockk.just
import io.mockk.mockk
import io.mockk.slot
import io.mockk.verify
import io.mockk.verifyOrder
import io.waddlebot.gazer.pipeline.sources.CameraIds
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class PipOverlayControllerTest {
    @Test
    fun `AndroidPipCameraTarget checks availability, opens front or back, restarts if running, and closes`() {
        val context = mockk<Context>(relaxed = true)
        val cameraIds = mockk<CameraIds>()
        val mgr = mockk<Camera2ApiManager>(relaxed = true)
        val st = mockk<SurfaceTexture>(relaxed = true)
        val target = AndroidPipCameraTarget(context, cameraIdsProvider = { cameraIds }, managerFactory = { mgr })

        every { cameraIds.byFacing(CameraCharacteristics.LENS_FACING_FRONT) } returns "1"
        every { cameraIds.byFacing(CameraCharacteristics.LENS_FACING_BACK) } returns null
        assertTrue(target.hasCamera("camera:front"))
        assertFalse(target.hasCamera("camera:back"))
        assertFalse(target.hasCamera("usb:uvc:1"))

        every { cameraIds.byFacing(CameraCharacteristics.LENS_FACING_FRONT) } throws RuntimeException("hal error")
        assertFalse(target.hasCamera("camera:front"))

        every { mgr.isRunning } returns true
        assertTrue(target.open("camera:front", st, 640, 360, 30))
        verifyOrder {
            mgr.closeCamera(true)
            mgr.prepareCamera(st, 640, 360, 30, CameraHelper.Facing.FRONT)
            mgr.openCameraFacing(CameraHelper.Facing.FRONT)
        }

        every { mgr.isRunning } returns false
        assertTrue(target.open("camera:back", st, 640, 360, 30))
        verify { mgr.prepareCamera(st, 640, 360, 30, CameraHelper.Facing.BACK) }
        assertFalse(target.open("invalid", st, 640, 360, 30))

        every { mgr.prepareCamera(any<SurfaceTexture>(), any(), any(), any(), any<CameraHelper.Facing>()) } throws RuntimeException("busy")
        assertFalse(target.open("camera:front", st, 640, 360, 30))

        target.close()
        verify(atLeast = 2) { mgr.closeCamera(true) }
    }

    @Test
    fun `RootEncoderPipFilterTarget installs PipCameraFilterRender and safely delegates status`() {
        val gl = mockk<GlStreamInterface>(relaxed = true)
        val target = RootEncoderPipFilterTarget { gl }

        every { gl.isRunning() } returns true
        every { gl.filtersCount() } returns 1
        assertTrue(target.isGlRunning())
        assertEquals(1, target.filtersCount())

        target.installFilter(640, 360, {}, {})
        verify(exactly = 1) { gl.setFilter(match { it is PipCameraFilterRender }) }

        target.clearFilters()
        verify(exactly = 1) { gl.clearFilters() }

        every { gl.isRunning() } throws RuntimeException("gl dead")
        every { gl.filtersCount() } throws RuntimeException("gl dead")
        assertFalse(target.isGlRunning())
        assertEquals(0, target.filtersCount())
    }

    @Test
    fun `PipOverlayController validates input, opens on surfaceReady, re-arms after filter release, and detaches cleanly`() {
        val camera = mockk<PipCameraTarget>(relaxed = true)
        val filter = mockk<PipFilterTarget>(relaxed = true)
        val readySlot = slot<(SurfaceTexture) -> Unit>()
        val releasedSlot = slot<() -> Unit>()
        every {
            filter.installFilter(any(), any(), capture(readySlot), capture(releasedSlot))
        } just Runs
        every { camera.hasCamera("camera:front") } returns true
        every { camera.hasCamera("camera:back") } returns false
        every { camera.open(any(), any(), any(), any(), any()) } returns true

        val controller = PipOverlayController(camera, filter)
        assertFalse(controller.configure("invalid", 1280, 720, 30))
        assertFalse(controller.configure("camera:front", 0, 720, 30))
        assertFalse(controller.configure("camera:front", 1280, 0, 30))
        assertFalse(controller.configure("camera:front", 1280, 720, 0))
        assertFalse(controller.configure("camera:back", 1280, 720, 30))

        // No-op when not configured.
        controller.ensureArmedBeforeGlStart()
        verify(exactly = 0) { filter.installFilter(any(), any(), any(), any()) }

        assertTrue(controller.configure("camera:front", 1280, 720, 30))
        verify(exactly = 1) { filter.installFilter(640, 360, any(), any()) }

        // Already armed -> ensureArmedBeforeGlStart does not reinstall.
        controller.ensureArmedBeforeGlStart()
        verify(exactly = 1) { filter.installFilter(any(), any(), any(), any()) }

        val st = mockk<SurfaceTexture>(relaxed = true)
        readySlot.captured.invoke(st)
        verify(exactly = 1) { camera.open("camera:front", st, 640, 360, 30) }

        // Preview stop releases filter in READY -> camera closes, and ensureArmedBeforeGlStart re-arms.
        releasedSlot.captured.invoke()
        verify(exactly = 2) { camera.close() } // 1 during configure, 1 on release
        controller.ensureArmedBeforeGlStart()
        verify(exactly = 2) { filter.installFilter(640, 360, any(), any()) }

        // Stale release callback from old generation does nothing.
        val staleReleased = releasedSlot.captured
        assertTrue(controller.configure("camera:front", 1280, 720, 30))
        staleReleased.invoke()

        // If camera.open fails or returns false, camera.close() cleans up.
        every { camera.open(any(), any(), any(), any(), any()) } returns false
        readySlot.captured.invoke(st)
        verify(atLeast = 4) { camera.close() }

        // If detach races while camera.open is running, camera.close() is called immediately on return.
        every { camera.open(any(), any(), any(), any(), any()) } answers {
            controller.detach()
            true
        }
        assertTrue(controller.configure("camera:front", 1280, 720, 30))
        readySlot.captured.invoke(st)
        verify(atLeast = 1) { filter.clearFilters() }

        // Stale surfaceReady after detach never calls camera.open again.
        clearMocksCalls(camera)
        readySlot.captured.invoke(st)
        verify(exactly = 0) { camera.open(any(), any(), any(), any(), any()) }
    }

    private fun clearMocksCalls(target: Any) {
        io.mockk.clearMocks(target, answers = false, childMocks = false)
    }
}
