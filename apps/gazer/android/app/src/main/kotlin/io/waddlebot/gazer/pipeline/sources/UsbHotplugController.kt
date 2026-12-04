package io.waddlebot.gazer.pipeline.sources

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbManager
import android.os.Build
import io.waddlebot.gazer.pigeon.GazerErrorCode
import io.waddlebot.gazer.pigeon.VideoDevice
import io.waddlebot.gazer.pigeon.VideoDeviceKind
import io.waddlebot.gazer.pipeline.GazerPipeline

/** Thin seam over [Context.registerReceiver]/[Context.unregisterReceiver] so [UsbHotplugControllerTest] never needs a real Context. */
interface ReceiverRegistrar {
    fun register(
        receiver: BroadcastReceiver,
        filter: IntentFilter,
    )

    fun unregister(receiver: BroadcastReceiver)
}

/** Production [ReceiverRegistrar], honouring Android 13+'s mandatory exported-flag argument. */
class ContextReceiverRegistrar(
    private val context: Context,
) : ReceiverRegistrar {
    override fun register(
        receiver: BroadcastReceiver,
        filter: IntentFilter,
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            context.registerReceiver(receiver, filter)
        }
    }

    override fun unregister(receiver: BroadcastReceiver) {
        context.unregisterReceiver(receiver)
    }
}

/**
 * Detects USB capture-card attach/detach while the Flutter engine is alive and forwards the two
 * Pigeon hot-plug events (`onUsbAttached`/`onUsbDetached`) for BOTH Camera2 external
 * (`camera:uvc:*`, [VideoDeviceKind.UVC_CAMERA2]) and libuvc (`usb:uvc:*`,
 * [VideoDeviceKind.UVC_LIBUVC]) devices -- registered/torn down alongside `PigeonHostApiImpl` by
 * `GazerFlutterBindings`, never manifest-static.
 *
 * Attach timing (M2 + M3): `usb:uvc:*` (`UVC_LIBUVC`) devices are backed directly by `UsbManager`,
 * so they are already present the instant `ACTION_USB_DEVICE_ATTACHED` arrives and are reported
 * immediately without waiting -- letting Dart's `SourceSelector` start its 3 s Camera2 wait (or
 * switch immediately under `forceLibuvc`) without losing non-Camera2 devices. A delayed settle
 * pass still runs after [ATTACH_SETTLE_DELAY_MS] so Camera2-external (`UVC_CAMERA2`) devices
 * that surface slightly after the USB broadcast are also emitted, without duplicating any device
 * already reported.
 *
 * A detach matching [GazerPipeline.activeVideoDeviceId] (whether `camera:uvc:*` OR `usb:uvc:*`)
 * is additionally reported as a terminal `GazerErrorCode.USB_DETACHED` pipeline error via
 * [GazerPipeline.reportExternalFailure].
 */
class UsbHotplugController(
    private val registrar: ReceiverRegistrar,
    private val listVideoDevices: () -> List<VideoDevice>,
    private val pipeline: () -> GazerPipeline?,
    private val onAttached: (VideoDevice) -> Unit,
    private val onDetached: (String) -> Unit,
    private val postDelayed: (Long, () -> Unit) -> Unit,
) {
    private companion object {
        /** Camera2 can take a moment to surface a newly attached external camera id after the USB broadcast; re-listing immediately can miss it. */
        const val ATTACH_SETTLE_DELAY_MS = 1_500L
    }

    @Volatile
    private var started = false
    private var knownUvcIds: Set<String> = emptySet()

    private val receiver =
        object : BroadcastReceiver() {
            override fun onReceive(
                context: Context,
                intent: Intent,
            ) {
                when (intent.action) {
                    UsbManager.ACTION_USB_DEVICE_ATTACHED -> handleAttach()
                    UsbManager.ACTION_USB_DEVICE_DETACHED -> handleDetach()
                }
            }
        }

    /** Registers the receiver and snapshots the currently-known UVC device ids; call once, when the engine attaches. */
    fun start() {
        started = true
        knownUvcIds = uvcIds(listVideoDevices())
        val filter =
            IntentFilter().apply {
                addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
                addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
            }
        registrar.register(receiver, filter)
    }

    /** Unregisters the receiver; call once, when the engine detaches. */
    fun stop() {
        started = false
        registrar.unregister(receiver)
    }

    private fun handleAttach() {
        val immediate = listVideoDevices()
        val newlyAttachedLibuvc =
            immediate.filter { it.kind == VideoDeviceKind.UVC_LIBUVC && it.id !in knownUvcIds }
        if (newlyAttachedLibuvc.isNotEmpty()) {
            knownUvcIds = knownUvcIds + newlyAttachedLibuvc.map { it.id }
            newlyAttachedLibuvc.forEach(onAttached)
        }
        postDelayed(ATTACH_SETTLE_DELAY_MS) {
            if (!started) return@postDelayed
            val current = listVideoDevices()
            val currentIds = uvcIds(current)
            val newlyAttached = current.filter { it.id in currentIds && it.id !in knownUvcIds }
            knownUvcIds = currentIds
            newlyAttached.forEach(onAttached)
        }
    }

    private fun handleDetach() {
        val currentIds = uvcIds(listVideoDevices())
        val removed = knownUvcIds - currentIds
        knownUvcIds = currentIds
        removed.forEach { deviceId ->
            val active = pipeline()
            if (active?.activeVideoDeviceId == deviceId) {
                active.reportExternalFailure(GazerErrorCode.USB_DETACHED, "USB capture device detached: $deviceId")
            }
            onDetached(deviceId)
        }
    }

    private fun isUvcKind(kind: VideoDeviceKind): Boolean = kind == VideoDeviceKind.UVC_CAMERA2 || kind == VideoDeviceKind.UVC_LIBUVC

    private fun uvcIds(devices: List<VideoDevice>): Set<String> = devices.filter { isUvcKind(it.kind) }.map { it.id }.toSet()
}
