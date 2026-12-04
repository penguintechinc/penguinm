package io.waddlebot.gazer.pipeline.sources

import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager

private const val USB_CLASS_VIDEO = 14

/**
 * Vendor IDs of known USB capture-card manufacturers -- ported from
 * `flutter_gazer/android/app/src/main/kotlin/io/waddlebot/gazer/UsbCapturePlugin.kt`'s
 * `isVideoDevice()` (Elgato, AVerMedia, Magewell), matching Task 1's usb_device_filter.xml.
 */
private val KNOWN_CAPTURE_VENDOR_IDS = setOf(2893, 1817, 4176)

/** One attached USB device recognized as a UVC-class (or known-vendor) capture card. */
data class UsbCaptureDeviceInfo(
    val name: String,
    val vendorId: Int,
    val productId: Int,
    val device: UsbDevice,
)

/** Thin seam over [UsbManager.getDeviceList] so tests never need a real UsbManager. */
fun interface UsbDeviceLister {
    fun devices(): Collection<UsbDevice>
}

/** Production [UsbDeviceLister] backed by the real [UsbManager]. */
class UsbManagerDeviceLister(
    private val usbManager: UsbManager,
) : UsbDeviceLister {
    override fun devices(): Collection<UsbDevice> = usbManager.deviceList.values
}

/**
 * Recognizes attached USB capture cards (UVC class 14, an interface of that class, or a known
 * vendor ID) and names the current one, for [VideoSourceFactory]'s UVC device listing.
 *
 * Camera2 exposes no public API linking a `LENS_FACING_EXTERNAL` camera id to the specific
 * [UsbDevice] behind it, so [primary] makes a single-capture-card assumption (see Task 3 brief):
 * exactly one match is used for naming every external camera id found; zero or more than one
 * match returns null, and callers fall back to a generic name rather than guessing wrong.
 */
class UsbCaptureDeviceNames(
    private val lister: UsbDeviceLister,
) {
    /** Whether [device] is a recognized UVC-class or known-vendor capture card. */
    fun isCaptureDevice(device: UsbDevice): Boolean {
        if (device.deviceClass == USB_CLASS_VIDEO) return true
        for (i in 0 until device.interfaceCount) {
            if (device.getInterface(i).interfaceClass == USB_CLASS_VIDEO) return true
        }
        return device.vendorId in KNOWN_CAPTURE_VENDOR_IDS
    }

    /** All currently-attached USB capture devices recognized by [isCaptureDevice]. */
    fun all(): List<UsbCaptureDeviceInfo> =
        lister.devices().filter(::isCaptureDevice).map { device ->
            UsbCaptureDeviceInfo(
                name = device.productName?.takeIf { it.isNotBlank() } ?: "USB capture card",
                vendorId = device.vendorId,
                productId = device.productId,
                device = device,
            )
        }

    /** The one currently-attached capture device, or null if none or more than one is attached. */
    fun primary(): UsbCaptureDeviceInfo? = all().singleOrNull()
}
