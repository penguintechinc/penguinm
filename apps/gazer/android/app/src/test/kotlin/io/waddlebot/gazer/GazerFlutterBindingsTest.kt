package io.waddlebot.gazer

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.hardware.camera2.CameraManager
import android.hardware.usb.UsbManager
import android.media.AudioManager
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.embedding.engine.renderer.FlutterRenderer
import io.flutter.plugin.common.BinaryMessenger
import io.mockk.every
import io.mockk.mockk
import io.mockk.mockkConstructor
import io.mockk.mockkStatic
import io.mockk.unmockkConstructor
import io.mockk.unmockkStatic
import io.mockk.verify
import org.junit.jupiter.api.Assertions.assertDoesNotThrow
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertSame
import org.junit.jupiter.api.Test

/**
 * GazerFlutterBindings.install is the sole home for MainActivity's real Pigeon wiring (R11):
 * MainActivity itself stays an untestable, JaCoCo-excluded 3-line bridge (Activities need
 * Robolectric/instrumentation to construct), so this plain JVM test is the only coverage for
 * "does installing against a FlutterEngine resolve CameraManager/UsbManager/AudioManager, wire
 * GazerHostApi, and start/stop the UsbHotplugController cleanly without throwing".
 */
class GazerFlutterBindingsTest {
    private fun fakeContext(): Context {
        val context = mockk<Context>(relaxed = true)
        every { context.getSystemService(Context.CAMERA_SERVICE) } returns mockk<CameraManager>(relaxed = true)
        every { context.getSystemService(Context.USB_SERVICE) } returns mockk<UsbManager>(relaxed = true)
        every { context.getSystemService(Context.AUDIO_SERVICE) } returns mockk<AudioManager>(relaxed = true)
        return context
    }

    private fun fakeEngine(): FlutterEngine {
        val messenger = mockk<BinaryMessenger>(relaxed = true)
        val dartExecutor = mockk<DartExecutor>(relaxed = true)
        every { dartExecutor.binaryMessenger } returns messenger
        val renderer = mockk<FlutterRenderer>(relaxed = true)
        val flutterEngine = mockk<FlutterEngine>(relaxed = true)
        every { flutterEngine.dartExecutor } returns dartExecutor
        every { flutterEngine.renderer } returns renderer
        return flutterEngine
    }

    @Test
    fun `install resolves system managers, registers hot-plug, and wires GazerHostApi`() {
        val flutterEngine = fakeEngine()
        val context = fakeContext()

        assertDoesNotThrow { GazerFlutterBindings.install(flutterEngine, context) }

        verify { context.getSystemService(Context.CAMERA_SERVICE) }
        verify { context.getSystemService(Context.USB_SERVICE) }
        verify { context.getSystemService(Context.AUDIO_SERVICE) }
        verify { context.registerReceiver(any(), any()) }
        verify { flutterEngine.dartExecutor }
        verify { flutterEngine.renderer }

        GazerFlutterBindings.uninstall(flutterEngine)
    }

    @Test
    fun `uninstall detaches GazerHostApi and disposes the installed impl without throwing`() {
        val flutterEngine = fakeEngine()
        val context = fakeContext()
        GazerFlutterBindings.install(flutterEngine, context)

        assertDoesNotThrow { GazerFlutterBindings.uninstall(flutterEngine) }

        // install + uninstall each read dartExecutor.binaryMessenger once.
        verify(exactly = 2) { flutterEngine.dartExecutor }
    }

    @Test
    fun `uninstall stops the hot-plug controller`() {
        val flutterEngine = fakeEngine()
        val context = fakeContext()
        GazerFlutterBindings.install(flutterEngine, context)

        GazerFlutterBindings.uninstall(flutterEngine)

        // registerReceiver is called once by install() (the hot-plug controller's start()); a
        // matching unregisterReceiver from uninstall()'s stop() proves the receiver's lifetime is
        // bounded to the engine attach/detach, not leaked for the life of the process.
        verify { context.unregisterReceiver(any()) }
    }

    @Test
    fun `usbPermissionPendingIntentFlags includes FLAG_MUTABLE on Android 12+ and omits it below`() {
        assertEquals(
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
            usbPermissionPendingIntentFlags(Build.VERSION_CODES.S),
        )
        assertEquals(
            PendingIntent.FLAG_UPDATE_CURRENT,
            usbPermissionPendingIntentFlags(Build.VERSION_CODES.R),
        )
    }

    @Test
    fun `buildUsbPermissionPendingIntent targets this package with mutable update-current broadcast on Android 12+`() {
        val context = mockk<Context>(relaxed = true)
        every { context.packageName } returns "io.waddlebot.gazer"
        val expected = mockk<PendingIntent>()
        mockkConstructor(Intent::class)
        mockkStatic(PendingIntent::class)
        try {
            every { anyConstructed<Intent>().setPackage(any()) } answers { self as Intent }
            every { PendingIntent.getBroadcast(any(), any(), any(), any()) } returns expected

            val actual = buildUsbPermissionPendingIntent(context, sdkInt = Build.VERSION_CODES.S)

            assertSame(expected, actual)
            verify { anyConstructed<Intent>().setPackage("io.waddlebot.gazer") }
            verify {
                PendingIntent.getBroadcast(
                    context,
                    0,
                    any(),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
                )
            }
        } finally {
            unmockkStatic(PendingIntent::class)
            unmockkConstructor(Intent::class)
        }
    }
}
