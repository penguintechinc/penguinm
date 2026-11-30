package io.waddlebot.gazer.pipeline.sources

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Thin seam over [UsbManager] so [UsbPermissionCoordinatorTest] never needs a real Context.
 * [deviceFor] resolves a Camera2 external camera id to its backing [UsbDevice] via
 * [UsbCaptureDeviceNames]'s single-capture-card match (M2) -- Camera2 exposes no public API
 * linking a camera id to the USB device behind it. [deviceByUsbId] resolves a `"usb:uvc:<id>"`
 * libuvc device id directly by [UsbDevice.getDeviceId] (M3).
 */
interface UsbDevicesGateway {
    fun deviceFor(cameraId: String): UsbDevice?

    /** Resolves an attached [UsbDevice] directly by its Android [UsbDevice.getDeviceId]. */
    fun deviceByUsbId(usbDeviceId: Int): UsbDevice? = null

    fun hasPermission(device: UsbDevice): Boolean

    fun requestPermission(
        device: UsbDevice,
        pendingIntent: PendingIntent,
    )
}

/** Production [UsbDevicesGateway] backed by the real [UsbManager] and [UsbCaptureDeviceNames]. */
class AndroidUsbDevicesGateway(
    private val usbManager: UsbManager,
    private val captureDeviceNames: UsbCaptureDeviceNames,
) : UsbDevicesGateway {
    override fun deviceFor(cameraId: String): UsbDevice? = captureDeviceNames.primary()?.device

    override fun deviceByUsbId(usbDeviceId: Int): UsbDevice? = usbManager.deviceList.values.firstOrNull { it.deviceId == usbDeviceId }

    override fun hasPermission(device: UsbDevice): Boolean = usbManager.hasPermission(device)

    override fun requestPermission(
        device: UsbDevice,
        pendingIntent: PendingIntent,
    ) {
        usbManager.requestPermission(device, pendingIntent)
    }
}

/**
 * Real Pigeon `requestUsbPermission(deviceId)` implementation. Resolves `"camera:uvc:<id>"` (M2)
 * or `"usb:uvc:<usbDeviceId>"` (M3) to its backing [UsbDevice] via [gateway], short-circuits if
 * already granted, otherwise shows Android's system permission dialog and suspends on the
 * `ACTION_USB_PERMISSION` result broadcast (or [timeoutMs]).
 *
 * [registerReceiver]/[unregisterReceiver]/[buildPendingIntent] are injected function seams over
 * `Context`-bound calls (rather than holding a `Context` field) so every decision this class
 * makes -- already-granted short circuit, unknown device, timeout, granted/denied -- is
 * unit-testable with a synchronously-completing fake registration; only
 * [io.waddlebot.gazer.GazerFlutterBindings]' real wiring touches an actual Context.
 *
 * Two outcomes only, never a third "permanently denied": UsbManager exposes no queryable
 * "don't ask again" signal.
 */
class UsbPermissionCoordinator(
    private val gateway: UsbDevicesGateway,
    private val buildPendingIntent: () -> PendingIntent,
    private val registerReceiver: (BroadcastReceiver, IntentFilter) -> Unit,
    private val unregisterReceiver: (BroadcastReceiver) -> Unit,
    private val timeoutMs: Long = DEFAULT_TIMEOUT_MS,
) {
    companion object {
        const val DEFAULT_TIMEOUT_MS = 15_000L
        const val ACTION_USB_PERMISSION = "io.waddlebot.gazer.action.USB_PERMISSION"
    }

    /**
     * Requests permission for [deviceId]; returns false for anything not a `"camera:uvc:<id>"` or
     * `"usb:uvc:<usbDeviceId>"` id, an unresolvable device, denial, or timeout.
     */
    suspend fun request(deviceId: String): Boolean {
        val device =
            when {
                deviceId.startsWith(UVC_DEVICE_PREFIX) -> {
                    gateway.deviceFor(deviceId.removePrefix(UVC_DEVICE_PREFIX))
                }
                deviceId.startsWith(LIBUVC_DEVICE_PREFIX) -> {
                    val usbId = deviceId.removePrefix(LIBUVC_DEVICE_PREFIX).toIntOrNull() ?: return false
                    gateway.deviceByUsbId(usbId)
                }
                else -> return false
            } ?: return false
        if (gateway.hasPermission(device)) return true

        val result = CompletableDeferred<Boolean>()
        val receiver =
            object : BroadcastReceiver() {
                override fun onReceive(
                    context: Context,
                    intent: Intent,
                ) {
                    if (intent.action != ACTION_USB_PERMISSION) return
                    val granted =
                        intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false) ||
                            gateway.hasPermission(device)
                    result.complete(granted)
                }
            }
        registerReceiver(receiver, IntentFilter(ACTION_USB_PERMISSION))
        return try {
            gateway.requestPermission(device, buildPendingIntent())
            withTimeoutOrNull(timeoutMs) { result.await() } ?: false
        } finally {
            unregisterReceiver(receiver)
        }
    }
}
