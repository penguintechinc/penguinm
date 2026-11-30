package io.waddlebot.gazer.pipeline.sources

import android.annotation.SuppressLint
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import com.pedro.encoder.Frame
import com.pedro.encoder.input.audio.GetMicrophoneData
import com.pedro.encoder.input.sources.audio.AudioSource
import com.pedro.encoder.input.sources.audio.MicrophoneSource
import io.waddlebot.gazer.pigeon.AudioDevice
import io.waddlebot.gazer.pigeon.AudioDeviceKind
import java.util.concurrent.atomic.AtomicBoolean

/** Thin seam over [AudioManager] so tests never need a real one. */
fun interface AudioInputDevices {
    /** The attached USB audio input device, if any exposes one right now. */
    fun usbInputDevice(): AudioDeviceInfo?
}

/** Default [AudioInputDevices]: reports no USB input ever -- every M1 `AudioSourceFactory()` call site keeps working unchanged. */
object NoUsbInput : AudioInputDevices {
    override fun usbInputDevice(): AudioDeviceInfo? = null
}

/** Production [AudioInputDevices] backed by the real [AudioManager]. */
class AndroidAudioInputDevices(
    private val audioManager: AudioManager,
) : AudioInputDevices {
    override fun usbInputDevice(): AudioDeviceInfo? =
        audioManager.getDevices(AudioManager.GET_DEVICES_INPUTS).firstOrNull {
            it.type == AudioDeviceInfo.TYPE_USB_DEVICE || it.type == AudioDeviceInfo.TYPE_USB_HEADSET
        }
}

/** Pure PCM16 chunk-size arithmetic, extracted out of [UsbAudioSource] so it is unit-testable without a real `AudioRecord`. */
object UsbAudioFraming {
    /** Bytes in one [chunkMillis] chunk of PCM16 audio at [sampleRate]/[channels]; never zero. */
    fun chunkByteSize(
        sampleRate: Int,
        channels: Int,
        chunkMillis: Long = 20L,
    ): Int {
        val samplesPerChunk = (sampleRate * chunkMillis / 1000L).toInt().coerceAtLeast(1)
        return samplesPerChunk * channels * 2 // PCM16 = 2 bytes/sample
    }
}

/**
 * Lists and creates RootEncoder [AudioSource]s: phone mic, USB audio (M2, when the OS reports a
 * USB input device), or synthesized silence.
 */
class AudioSourceFactory(
    private val audioInputDevices: AudioInputDevices = NoUsbInput,
) {
    /** Lists mic, USB audio (if present), then silence -- always in that order. */
    fun list(): List<AudioDevice> {
        val devices =
            mutableListOf(
                AudioDevice(id = "audio:mic", kind = AudioDeviceKind.MIC, name = "Phone microphone"),
            )
        if (audioInputDevices.usbInputDevice() != null) {
            devices.add(AudioDevice(id = "audio:usb", kind = AudioDeviceKind.USB_AUDIO, name = "USB audio"))
        }
        devices.add(AudioDevice(id = "audio:silence", kind = AudioDeviceKind.SILENCE, name = "Silence"))
        return devices
    }

    /** Builds the [AudioSource] for [deviceId]. */
    fun create(deviceId: String): AudioSource =
        when (deviceId) {
            "audio:mic" -> MicrophoneSource()
            "audio:usb" -> UsbAudioSource(audioInputDevices.usbInputDevice())
            "audio:silence" -> SilenceAudioSource()
            else -> throw IllegalArgumentException("Unknown audio device id: $deviceId")
        }
}

/**
 * [AudioSource] capturing from a USB Audio Class input via [AudioRecord.setPreferredDevice] --
 * spec: "AudioRecord.setPreferredDevice(TYPE_USB_DEVICE/TYPE_USB_HEADSET), 48 kHz PCM16, custom
 * AudioSource via GetMicrophoneData.inputPCMData(Frame)". [preferredDevice] is resolved once, at
 * `AudioSourceFactory.create` time; if it is null (the device was unplugged between `list()` and
 * `create()`, or `AudioSourceFactory`'s default `NoUsbInput` seam is in use) capture proceeds on
 * whatever the OS routes by default rather than failing outright -- the failure that actually
 * matters (no usable audio device at all) already surfaces via `create()`'s own return value
 * below.
 *
 * Cannot run on the JVM unit-test target: `AudioRecord.Builder().build()` requires a real audio
 * HAL. Narrowly JaCoCo-excluded (this task's `build.gradle.kts` change), same precedent as
 * `RootEncoderEngine` (M1) -- its buffer-size arithmetic is `UsbAudioFraming`, tested separately;
 * its actual capture behaviour is manual-only (README device checklist, Task 16), since CI's
 * emulator has no attachable USB audio device.
 */
class UsbAudioSource(
    private val preferredDevice: AudioDeviceInfo?,
) : AudioSource() {
    private companion object {
        const val CHUNK_MILLIS = 20L
    }

    private var audioRecord: AudioRecord? = null
    private val running = AtomicBoolean(false)
    private var thread: Thread? = null
    private var configuredSampleRate = 0
    private var configuredChannels = 0

    // RECORD_AUDIO is enforced by Dart's PermissionGate before prepare() runs; a revoked or
    // missing grant throws SecurityException out of AudioRecord.Builder.build(), which is caught
    // below and surfaced as a failed audio prepare.
    @SuppressLint("MissingPermission")
    override fun create(
        sampleRate: Int,
        isStereo: Boolean,
        echoCanceler: Boolean,
        noiseSuppressor: Boolean,
    ): Boolean {
        configuredSampleRate = sampleRate
        configuredChannels = if (isStereo) 2 else 1
        val channelConfig = if (isStereo) AudioFormat.CHANNEL_IN_STEREO else AudioFormat.CHANNEL_IN_MONO
        val minBufferSize = AudioRecord.getMinBufferSize(sampleRate, channelConfig, AudioFormat.ENCODING_PCM_16BIT)
        if (minBufferSize <= 0) return false
        val record =
            try {
                AudioRecord
                    .Builder()
                    .setAudioSource(MediaRecorder.AudioSource.DEFAULT)
                    .setAudioFormat(
                        AudioFormat
                            .Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(sampleRate)
                            .setChannelMask(channelConfig)
                            .build(),
                    ).setBufferSizeInBytes(minBufferSize * 2)
                    .build()
            } catch (_: Exception) {
                return false
            }
        if (record.state != AudioRecord.STATE_INITIALIZED) {
            record.release()
            return false
        }
        preferredDevice?.let { record.preferredDevice = it }
        audioRecord = record
        return true
    }

    override fun start(getMicrophoneData: GetMicrophoneData) {
        this.getMicrophoneData = getMicrophoneData
        val record = audioRecord ?: return
        if (isRunning()) return
        running.set(true)
        if (runCatching { record.startRecording() }.isFailure) {
            running.set(false)
            return
        }
        val bufferSize = UsbAudioFraming.chunkByteSize(configuredSampleRate, configuredChannels, CHUNK_MILLIS)
        val sink = getMicrophoneData
        thread =
            Thread({
                val buffer = ByteArray(bufferSize)
                while (running.get()) {
                    val read = record.read(buffer, 0, buffer.size)
                    if (read > 0) {
                        sink.inputPCMData(Frame(buffer, 0, read, System.nanoTime() / 1000))
                    } else if (read < 0) {
                        // Negative codes (ERROR_DEAD_OBJECT on USB unplug, ERROR_INVALID_OPERATION,
                        // ERROR_BAD_VALUE) are terminal for this AudioRecord -- exit instead of
                        // spinning at 100% CPU.
                        running.set(false)
                        break
                    }
                }
            }, "gazer-usb-audio").apply {
                isDaemon = true
                start()
            }
    }

    override fun stop() {
        running.set(false)
        // Stop AudioRecord before joining the capture thread so any blocking record.read() unblocks
        // immediately instead of timing out the join and racing release().
        val record = audioRecord
        if (record != null && record.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
            runCatching { record.stop() }
        }
        thread?.join(CHUNK_MILLIS * 4)
        thread = null
    }

    override fun isRunning(): Boolean = running.get()

    override fun release() {
        stop()
        runCatching { audioRecord?.release() }
        audioRecord = null
    }
}

/**
 * [AudioSource] that feeds zeroed PCM16 frames at the configured sample rate instead of reading
 * a microphone - selected by the user for streams that should carry no live audio. Runs its own
 * daemon thread so it behaves like every other AudioSource: start() returns immediately and
 * frames arrive asynchronously via [GetMicrophoneData].
 */
class SilenceAudioSource : AudioSource() {
    private companion object {
        const val CHUNK_MILLIS = 20L
    }

    private val running = AtomicBoolean(false)
    private var thread: Thread? = null

    override fun create(
        sampleRate: Int,
        isStereo: Boolean,
        echoCanceler: Boolean,
        noiseSuppressor: Boolean,
    ): Boolean = true

    override fun start(getMicrophoneData: GetMicrophoneData) {
        this.getMicrophoneData = getMicrophoneData
        if (isRunning()) return
        running.set(true)
        val channels = if (isStereo) 2 else 1
        val samplesPerChunk = (sampleRate * CHUNK_MILLIS / 1000L).toInt().coerceAtLeast(1)
        val bufferSize = samplesPerChunk * channels * 2 // PCM16 = 2 bytes/sample
        val silence = ByteArray(bufferSize)
        val sink = getMicrophoneData
        thread =
            Thread({
                while (running.get()) {
                    sink.inputPCMData(Frame(silence, 0, silence.size, System.nanoTime() / 1000))
                    try {
                        Thread.sleep(CHUNK_MILLIS)
                    } catch (_: InterruptedException) {
                        return@Thread
                    }
                }
            }, "gazer-silence-audio").apply {
                isDaemon = true
                start()
            }
    }

    override fun stop() {
        running.set(false)
        thread?.interrupt()
        thread?.join(CHUNK_MILLIS * 2)
        thread = null
    }

    override fun isRunning(): Boolean = running.get()

    override fun release() = Unit
}
