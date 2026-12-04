package io.waddlebot.gazer.pipeline

import android.content.Context
import android.hardware.camera2.CameraManager
import android.hardware.usb.UsbManager
import android.media.AudioManager
import io.mockk.every
import io.mockk.mockk
import io.mockk.verify
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Test

/**
 * buildStreamPipeline resolves its CameraManager, UsbManager, and AudioManager and wires
 * GazerPipeline from a plain [Context] and [RelayPipelineListener] - no real StreamService
 * instance needed - mirroring how GazerFlutterBindings.install is tested, so this wiring is
 * covered without Robolectric.
 */
class StreamPipelineFactoryTest {
    @Test
    fun `builds a GazerPipeline from a mocked context's CameraManager, UsbManager, and AudioManager`() {
        val cameraManager = mockk<CameraManager>(relaxed = true)
        val usbManager = mockk<UsbManager>(relaxed = true)
        val audioManager = mockk<AudioManager>(relaxed = true)
        val context = mockk<Context>(relaxed = true)
        every { context.getSystemService(Context.CAMERA_SERVICE) } returns cameraManager
        every { context.getSystemService(Context.USB_SERVICE) } returns usbManager
        every { context.getSystemService(Context.AUDIO_SERVICE) } returns audioManager

        val pipeline = buildStreamPipeline(context, RelayPipelineListener())

        assertNotNull(pipeline)
        verify { context.getSystemService(Context.CAMERA_SERVICE) }
        verify { context.getSystemService(Context.USB_SERVICE) }
        verify { context.getSystemService(Context.AUDIO_SERVICE) }
    }
}
