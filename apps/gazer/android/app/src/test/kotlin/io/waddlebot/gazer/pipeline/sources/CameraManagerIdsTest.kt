package io.waddlebot.gazer.pipeline.sources

import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.hardware.camera2.params.StreamConfigurationMap
import android.util.Range
import android.util.Size
import io.mockk.every
import io.mockk.mockk
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test

/**
 * CameraManagerIds is the production [CameraIds] backed by the real [CameraManager] -
 * VideoSourceFactoryTest only ever exercises the fake implementation, so this covers the real
 * one directly with a mocked CameraManager/CameraCharacteristics (no hardware needed).
 */
class CameraManagerIdsTest {
    private fun fakeSize(
        width: Int,
        height: Int,
    ): Size =
        mockk<Size>().apply {
            every { getWidth() } returns width
            every { getHeight() } returns height
        }

    private fun fakeFpsRange(upper: Int): Range<Int> =
        mockk<Range<Int>>().apply {
            every { getUpper() } returns upper
        }

    @Test
    fun `byFacing returns the id whose characteristics match the requested facing`() {
        val backCharacteristics = mockk<CameraCharacteristics>()
        every { backCharacteristics.get(CameraCharacteristics.LENS_FACING) } returns CameraCharacteristics.LENS_FACING_BACK
        val frontCharacteristics = mockk<CameraCharacteristics>()
        every { frontCharacteristics.get(CameraCharacteristics.LENS_FACING) } returns CameraCharacteristics.LENS_FACING_FRONT

        val cameraManager = mockk<CameraManager>()
        every { cameraManager.cameraIdList } returns arrayOf("0", "1")
        every { cameraManager.getCameraCharacteristics("0") } returns backCharacteristics
        every { cameraManager.getCameraCharacteristics("1") } returns frontCharacteristics

        val ids = CameraManagerIds(cameraManager)

        assertEquals("0", ids.byFacing(CameraCharacteristics.LENS_FACING_BACK))
        assertEquals("1", ids.byFacing(CameraCharacteristics.LENS_FACING_FRONT))
    }

    @Test
    fun `byFacing returns null when no camera matches the requested facing`() {
        val characteristics = mockk<CameraCharacteristics>()
        every { characteristics.get(CameraCharacteristics.LENS_FACING) } returns CameraCharacteristics.LENS_FACING_BACK

        val cameraManager = mockk<CameraManager>()
        every { cameraManager.cameraIdList } returns arrayOf("0")
        every { cameraManager.getCameraCharacteristics("0") } returns characteristics

        val ids = CameraManagerIds(cameraManager)

        assertNull(ids.byFacing(CameraCharacteristics.LENS_FACING_FRONT))
    }

    @Test
    fun `an unavailable camera service reports no camera rather than throwing to Dart`() {
        // This feeds listVideoDevices(), a non-suspend Pigeon method: an escaping
        // CameraAccessException (camera service down, or camera disabled by device policy) would
        // reach Dart as a PlatformException on a plain device-list query.
        val cameraManager = mockk<CameraManager>()
        every { cameraManager.cameraIdList } throws CameraAccessException(CameraAccessException.CAMERA_DISABLED)

        val ids = CameraManagerIds(cameraManager)

        // An escaping CameraAccessException fails this test on its own - that was the old behavior.
        assertNull(ids.byFacing(CameraCharacteristics.LENS_FACING_BACK))
    }

    @Test
    fun `a camera whose characteristics cannot be read is skipped rather than throwing`() {
        val cameraManager = mockk<CameraManager>()
        every { cameraManager.cameraIdList } returns arrayOf("0")
        every { cameraManager.getCameraCharacteristics("0") } throws CameraAccessException(CameraAccessException.CAMERA_ERROR)

        val ids = CameraManagerIds(cameraManager)

        // An escaping CameraAccessException fails this test on its own - that was the old behavior.
        assertNull(ids.byFacing(CameraCharacteristics.LENS_FACING_BACK))
    }

    @Test
    fun `externalIds returns every camera id with LENS_FACING_EXTERNAL`() {
        val back = mockk<CameraCharacteristics>()
        every { back.get(CameraCharacteristics.LENS_FACING) } returns CameraCharacteristics.LENS_FACING_BACK
        val external1 = mockk<CameraCharacteristics>()
        every { external1.get(CameraCharacteristics.LENS_FACING) } returns CameraCharacteristics.LENS_FACING_EXTERNAL
        val external2 = mockk<CameraCharacteristics>()
        every { external2.get(CameraCharacteristics.LENS_FACING) } returns CameraCharacteristics.LENS_FACING_EXTERNAL

        val cameraManager = mockk<CameraManager>()
        every { cameraManager.cameraIdList } returns arrayOf("0", "2", "3")
        every { cameraManager.getCameraCharacteristics("0") } returns back
        every { cameraManager.getCameraCharacteristics("2") } returns external1
        every { cameraManager.getCameraCharacteristics("3") } returns external2

        assertEquals(listOf("2", "3"), CameraManagerIds(cameraManager).externalIds())
    }

    @Test
    fun `externalIds returns empty list when camera service throws CameraAccessException`() {
        val cameraManager = mockk<CameraManager>()
        every { cameraManager.cameraIdList } throws CameraAccessException(CameraAccessException.CAMERA_DISABLED)

        assertEquals(emptyList<String>(), CameraManagerIds(cameraManager).externalIds())
    }

    @Test
    fun `streamOptions maps SurfaceTexture output sizes with the maximum target fps`() {
        val configMap = mockk<StreamConfigurationMap>()
        every { configMap.getOutputSizes(SurfaceTexture::class.java) } returns
            arrayOf(fakeSize(1920, 1080), fakeSize(1280, 720))
        // android.jar JVM stubs initialize all CameraCharacteristics.Key constants to null, so two
        // separate every { get(KEY) } stubs collide on key == null; returnsMany supplies the
        // StreamConfigurationMap first and CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES second.
        val characteristics = mockk<CameraCharacteristics>()
        every { characteristics.get(any<CameraCharacteristics.Key<Any>>()) } returnsMany
            listOf<Any?>(configMap, arrayOf(fakeFpsRange(30), fakeFpsRange(60)))

        val cameraManager = mockk<CameraManager>()
        every { cameraManager.getCameraCharacteristics("2") } returns characteristics

        assertEquals(
            listOf(CameraStreamOption(1920, 1080, 60), CameraStreamOption(1280, 720, 60)),
            CameraManagerIds(cameraManager).streamOptions("2"),
        )
    }

    @Test
    fun `streamOptions defaults maxFps to 30 when target fps ranges are null or empty`() {
        val configMap = mockk<StreamConfigurationMap>()
        every { configMap.getOutputSizes(SurfaceTexture::class.java) } returns arrayOf(fakeSize(1280, 720))
        val nullFpsChars = mockk<CameraCharacteristics>()
        every { nullFpsChars.get(any<CameraCharacteristics.Key<Any>>()) } returnsMany listOf<Any?>(configMap, null)

        val emptyFpsChars = mockk<CameraCharacteristics>()
        every { emptyFpsChars.get(any<CameraCharacteristics.Key<Any>>()) } returnsMany
            listOf<Any?>(configMap, emptyArray<Range<Int>>())

        val cameraManager = mockk<CameraManager>()
        every { cameraManager.getCameraCharacteristics("2") } returns nullFpsChars
        every { cameraManager.getCameraCharacteristics("3") } returns emptyFpsChars

        val ids = CameraManagerIds(cameraManager)
        assertEquals(listOf(CameraStreamOption(1280, 720, 30)), ids.streamOptions("2"))
        assertEquals(listOf(CameraStreamOption(1280, 720, 30)), ids.streamOptions("3"))
    }

    @Test
    fun `streamOptions returns empty list when stream configuration map or output sizes are null`() {
        val noMap = mockk<CameraCharacteristics>()
        every { noMap.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP) } returns null

        val emptyMap = mockk<StreamConfigurationMap>()
        every { emptyMap.getOutputSizes(SurfaceTexture::class.java) } returns null
        val noSizes = mockk<CameraCharacteristics>()
        every { noSizes.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP) } returns emptyMap

        val cameraManager = mockk<CameraManager>()
        every { cameraManager.getCameraCharacteristics("2") } returns noMap
        every { cameraManager.getCameraCharacteristics("3") } returns noSizes

        val ids = CameraManagerIds(cameraManager)
        assertEquals(emptyList<CameraStreamOption>(), ids.streamOptions("2"))
        assertEquals(emptyList<CameraStreamOption>(), ids.streamOptions("3"))
    }

    @Test
    fun `streamOptions returns empty list on CameraAccessException`() {
        val cameraManager = mockk<CameraManager>()
        every { cameraManager.getCameraCharacteristics("2") } throws CameraAccessException(CameraAccessException.CAMERA_DISCONNECTED)

        assertEquals(emptyList<CameraStreamOption>(), CameraManagerIds(cameraManager).streamOptions("2"))
    }
}
