package io.waddlebot.gazer

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.hardware.camera2.CameraManager
import android.hardware.usb.UsbManager
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.waddlebot.gazer.pigeon.GazerFlutterApi
import io.waddlebot.gazer.pigeon.GazerHostApi
import io.waddlebot.gazer.pipeline.AndroidPreviewTextureFactory
import io.waddlebot.gazer.pipeline.PreviewTextureManager
import io.waddlebot.gazer.pipeline.sources.AndroidAudioInputDevices
import io.waddlebot.gazer.pipeline.sources.AndroidUsbDevicesGateway
import io.waddlebot.gazer.pipeline.sources.AudioSourceFactory
import io.waddlebot.gazer.pipeline.sources.CameraManagerIds
import io.waddlebot.gazer.pipeline.sources.ContextReceiverRegistrar
import io.waddlebot.gazer.pipeline.sources.JniUvcNativeBridge
import io.waddlebot.gazer.pipeline.sources.UsbCaptureDeviceNames
import io.waddlebot.gazer.pipeline.sources.UsbHotplugController
import io.waddlebot.gazer.pipeline.sources.UsbManagerDeviceLister
import io.waddlebot.gazer.pipeline.sources.UsbManagerDeviceOpener
import io.waddlebot.gazer.pipeline.sources.UsbPermissionCoordinator
import io.waddlebot.gazer.pipeline.sources.VideoSourceFactory
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Resolves the PendingIntent flags for `UsbManager.requestPermission` on [sdkInt]: mutable from
 * Android 12 (S) onward so the OS can populate `UsbManager.EXTRA_PERMISSION_GRANTED` onto the
 * delivered broadcast intent.
 */
internal fun usbPermissionPendingIntentFlags(sdkInt: Int): Int =
    if (sdkInt >= Build.VERSION_CODES.S) {
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
    } else {
        PendingIntent.FLAG_UPDATE_CURRENT
    }

/**
 * Builds the broadcast [PendingIntent] passed to [UsbManager.requestPermission].
 *
 * `setPackage(context.packageName)` plus `FLAG_MUTABLE` (on Android 12+) is load-bearing on
 * Android 14+ (targetSdk 36): `UsbManager` attaches `EXTRA_PERMISSION_GRANTED` to the supplied
 * PendingIntent (which fails silently with `FLAG_IMMUTABLE`), Android 14+ rejects `FLAG_MUTABLE`
 * with an implicit Intent, and `RECEIVER_NOT_EXPORTED` receivers only receive explicit-package
 * app broadcasts.
 */
internal fun buildUsbPermissionPendingIntent(
    context: Context,
    sdkInt: Int = Build.VERSION.SDK_INT,
): PendingIntent =
    PendingIntent.getBroadcast(
        context,
        0,
        Intent(UsbPermissionCoordinator.ACTION_USB_PERMISSION).setPackage(context.packageName),
        usbPermissionPendingIntentFlags(sdkInt),
    )

/**
 * Builds a PigeonHostApiImpl for [flutterEngine]'s Dart<->platform channel and registers it as
 * the GazerHostApi, and (M2) builds + starts the UsbHotplugController that forwards hot-plug
 * events to Dart. Extracted out of MainActivity (controller ruling R11) so this wiring is
 * covered by a plain JVM unit test -- MainActivity itself needs Robolectric/instrumentation to
 * construct and is excluded from JaCoCo (see app/build.gradle.kts).
 */
object GazerFlutterBindings {
    /** The PigeonHostApiImpl installed for the currently-attached engine, if any - retained so [uninstall] can dispose it. */
    private var activeImpl: PigeonHostApiImpl? = null

    /** The hot-plug controller started by [install], if any - retained so [uninstall] can stop it. */
    private var activeHotplug: UsbHotplugController? = null

    /** Scope for forwarding UsbHotplugController's callbacks into GazerFlutterApi's suspend methods; cancelled in [uninstall]. */
    private var hotplugScope: CoroutineScope? = null

    /** Wires PigeonHostApiImpl and the USB hot-plug controller into [flutterEngine] for [context]; safe to call once per engine attach. */
    fun install(
        flutterEngine: FlutterEngine,
        context: Context,
    ) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val flutterApi = GazerFlutterApi(messenger)
        val cameraManager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val usbManager = context.getSystemService(Context.USB_SERVICE) as UsbManager
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

        val captureDeviceNames = UsbCaptureDeviceNames(UsbManagerDeviceLister(usbManager))
        val videoSourceFactory =
            VideoSourceFactory(
                context = context,
                cameraIds = CameraManagerIds(cameraManager),
                captureDeviceNames = captureDeviceNames,
                usbDeviceOpener = UsbManagerDeviceOpener(usbManager),
                uvcBridge = JniUvcNativeBridge(),
            )
        val audioSourceFactory = AudioSourceFactory(AndroidAudioInputDevices(audioManager))
        val receiverRegistrar = ContextReceiverRegistrar(context)
        val usbPermission =
            UsbPermissionCoordinator(
                gateway = AndroidUsbDevicesGateway(usbManager, captureDeviceNames),
                buildPendingIntent = { buildUsbPermissionPendingIntent(context) },
                registerReceiver = receiverRegistrar::register,
                unregisterReceiver = receiverRegistrar::unregister,
            )

        val previewTextures = PreviewTextureManager(AndroidPreviewTextureFactory(flutterEngine.renderer))
        val impl =
            PigeonHostApiImpl(
                context = context,
                flutterApi = flutterApi,
                videoDevices = { videoSourceFactory.list() },
                audioDevices = { audioSourceFactory.list() },
                usbPermission = usbPermission,
                previewTextures = previewTextures,
            )
        activeImpl = impl
        GazerHostApi.setUp(messenger, impl)

        val scope = CoroutineScope(Dispatchers.Main.immediate)
        hotplugScope = scope
        val mainHandler by lazy { Handler(Looper.getMainLooper()) }
        val hotplug =
            UsbHotplugController(
                registrar = receiverRegistrar,
                listVideoDevices = { videoSourceFactory.list() },
                pipeline = { impl.host?.pipeline() },
                onAttached = { device -> scope.launch { flutterApi.onUsbAttached(device) } },
                onDetached = { deviceId -> scope.launch { flutterApi.onUsbDetached(deviceId) } },
                postDelayed = { delayMs, action -> mainHandler.postDelayed(action, delayMs) },
            )
        hotplug.start()
        activeHotplug = hotplug
    }

    /**
     * Detaches GazerHostApi from [flutterEngine]'s channel, stops the hot-plug controller, and
     * disposes the PigeonHostApiImpl installed by [install]. Call from
     * MainActivity.cleanUpFlutterEngine so a torn-down engine's messenger is never used again by
     * a stray callback.
     */
    fun uninstall(flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        GazerHostApi.setUp(messenger, null)
        activeHotplug?.stop()
        activeHotplug = null
        hotplugScope?.cancel()
        hotplugScope = null
        activeImpl?.dispose()
        activeImpl = null
    }
}
