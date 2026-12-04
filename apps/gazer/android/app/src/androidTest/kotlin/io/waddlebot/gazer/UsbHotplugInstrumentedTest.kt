package io.waddlebot.gazer

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.camera2.CameraManager
import android.hardware.usb.UsbManager
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import io.waddlebot.gazer.pigeon.VideoDeviceKind
import io.waddlebot.gazer.pipeline.sources.CameraManagerIds
import io.waddlebot.gazer.pipeline.sources.ContextReceiverRegistrar
import io.waddlebot.gazer.pipeline.sources.UsbCaptureDeviceNames
import io.waddlebot.gazer.pipeline.sources.UsbHotplugController
import io.waddlebot.gazer.pipeline.sources.UsbManagerDeviceLister
import io.waddlebot.gazer.pipeline.sources.UsbPermissionCoordinator
import io.waddlebot.gazer.pipeline.sources.VideoSourceFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Instrumented coverage for what a JVM unit test structurally cannot exercise: real
 * Context.registerReceiver/unregisterReceiver (including API 33+ RECEIVER_NOT_EXPORTED), the
 * real Android 14+ explicit-package mutable USB permission PendingIntent, and the emulator's real
 * CameraManager/UsbManager. A real UVC device, its permission dialog, and openCameraId cannot be
 * exercised on any emulator and remain manual-only (README device checklist).
 */
@RunWith(AndroidJUnit4::class)
class UsbHotplugInstrumentedTest {
    private val context: Context = ApplicationProvider.getApplicationContext()

    @Test
    fun usbHotplugControllerStartsAndStopsAgainstRealContext() {
        val controller =
            UsbHotplugController(
                registrar = ContextReceiverRegistrar(context),
                listVideoDevices = { emptyList() },
                pipeline = { null },
                onAttached = {},
                onDetached = {},
                postDelayed = { _, action -> action() },
            )

        controller.start()
        controller.stop()
    }

    @Test
    fun buildUsbPermissionPendingIntentSucceedsOnRealContext() {
        // On Android 14+ (targetSdk 36), creating a mutable PendingIntent with an implicit Intent
        // throws IllegalArgumentException; exercising this on the real emulator verifies our
        // explicit-package PendingIntent construction does not throw.
        assertNotNull(buildUsbPermissionPendingIntent(context))
    }

    @Test
    fun usbPermissionPendingIntentDeliversFillInExtraToNotExportedReceiver() {
        // Mirrors AOSP UsbUserPermissionManager.sendPermissionResult: sends our explicit-package
        // FLAG_MUTABLE PendingIntent with a fill-in EXTRA_PERMISSION_GRANTED=true Intent and
        // proves our RECEIVER_NOT_EXPORTED ContextReceiverRegistrar receives both the broadcast
        // and the populated boolean extra on Android 14-17 (targetSdk 36).
        val registrar = ContextReceiverRegistrar(context)
        val latch = CountDownLatch(1)
        val granted = AtomicBoolean(false)
        val receiver =
            object : BroadcastReceiver() {
                override fun onReceive(
                    ctx: Context,
                    intent: Intent,
                ) {
                    if (intent.action == UsbPermissionCoordinator.ACTION_USB_PERMISSION) {
                        granted.set(intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false))
                        latch.countDown()
                    }
                }
            }
        registrar.register(receiver, IntentFilter(UsbPermissionCoordinator.ACTION_USB_PERMISSION))
        try {
            val pendingIntent = buildUsbPermissionPendingIntent(context)
            val fillIn = Intent().putExtra(UsbManager.EXTRA_PERMISSION_GRANTED, true)
            pendingIntent.send(context, 0, fillIn)

            assertTrue("expected ACTION_USB_PERMISSION broadcast within 5s", latch.await(5, TimeUnit.SECONDS))
            assertTrue("expected fill-in EXTRA_PERMISSION_GRANTED=true to survive PendingIntent delivery", granted.get())
        } finally {
            registrar.unregister(receiver)
        }
    }

    @Test
    fun emulatorCameraManagerReportsNoExternalCamera() {
        val cameraManager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val ids = CameraManagerIds(cameraManager)

        val externalIds = ids.externalIds()

        // Documents, rather than assumes, the M2 spec's own caveat: hw.camera.back=webcam0 (or
        // any other emulator camera config) is not a Camera2-external/UVC device, so this list
        // is empty on every CI/local emulator -- VideoSourceFactory.list() therefore never
        // surfaces a UVC entry here, which is the correct "no capture card attached" behaviour.
        assertEquals(emptyList<String>(), externalIds)
    }

    @Test
    fun videoSourceFactoryListNeverIncludesUvcDeviceOnEmulator() {
        val cameraManager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val usbManager = context.getSystemService(Context.USB_SERVICE) as UsbManager
        val factory =
            VideoSourceFactory(
                context,
                CameraManagerIds(cameraManager),
                UsbCaptureDeviceNames(UsbManagerDeviceLister(usbManager)),
            )

        val devices = factory.list()

        assertTrue(devices.none { it.kind == VideoDeviceKind.UVC_CAMERA2 })
    }

    @Test
    fun noUsbCaptureDeviceMatchedOnEmulator() {
        val usbManager = context.getSystemService(Context.USB_SERVICE) as UsbManager
        val names = UsbCaptureDeviceNames(UsbManagerDeviceLister(usbManager))

        assertNull(names.primary())
    }
}
