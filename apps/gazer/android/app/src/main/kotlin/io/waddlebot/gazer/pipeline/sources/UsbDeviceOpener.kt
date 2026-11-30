package io.waddlebot.gazer.pipeline.sources

import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbManager
import java.io.Closeable
import java.util.concurrent.atomic.AtomicBoolean

/**
 * An opened Android USB device connection exposing its native file descriptor ([fd]) and an
 * idempotent [close] hook. Callers MUST keep this open for the entire lifetime of any `libuvc`
 * native handle wrapping [fd] and call [close] ONLY AFTER [UvcNativeBridge.close] completes, so
 * `libusb` never operates on a file descriptor Android has already closed.
 */
interface OpenedUsbDevice : Closeable {
    val fd: Int

    override fun close()
}

/**
 * Production [OpenedUsbDevice] wrapping a real [UsbDeviceConnection]. [close] is idempotent so
 * defensive cleanup across error paths and teardown never double-closes the connection.
 */
class UsbConnectionOpenedDevice(
    private val connection: UsbDeviceConnection,
) : OpenedUsbDevice {
    private val closed = AtomicBoolean(false)

    override val fd: Int
        get() = connection.fileDescriptor

    override fun close() {
        if (closed.compareAndSet(false, true)) {
            connection.close()
        }
    }
}

/** Thin seam over [UsbManager.openDevice] so unit tests never require Android USB hardware. */
fun interface UsbDeviceOpener {
    /**
     * Opens the attached USB device matching [usbDeviceId] (Android's `UsbDevice.deviceId`), or
     * returns null if the device is absent, permission is missing, `openDevice` fails, or
     * `fileDescriptor < 0` (closing any partial connection immediately so the fd never leaks).
     */
    fun open(usbDeviceId: Int): OpenedUsbDevice?
}

/** Safe default [UsbDeviceOpener] returning null when libuvc USB opening is not wired. */
object NoUsbDeviceOpener : UsbDeviceOpener {
    override fun open(usbDeviceId: Int): OpenedUsbDevice? = null
}

/**
 * Production [UsbDeviceOpener] backed by [UsbManager]. Checks permission before calling
 * `openDevice` and validates `fileDescriptor >= 0`, closing the connection immediately if the fd
 * is invalid so file descriptors are never leaked.
 */
class UsbManagerDeviceOpener(
    private val usbManager: UsbManager,
) : UsbDeviceOpener {
    override fun open(usbDeviceId: Int): OpenedUsbDevice? {
        val device = usbManager.deviceList.values.firstOrNull { it.deviceId == usbDeviceId } ?: return null
        if (!usbManager.hasPermission(device)) return null
        val connection = usbManager.openDevice(device) ?: return null
        if (connection.fileDescriptor < 0) {
            runCatching { connection.close() }
            return null
        }
        return UsbConnectionOpenedDevice(connection)
    }
}
