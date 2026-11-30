package io.waddlebot.gazer.pipeline.sources

import android.media.AudioDeviceInfo
import android.media.AudioManager
import com.pedro.encoder.input.sources.audio.MicrophoneSource
import io.mockk.every
import io.mockk.mockk
import io.waddlebot.gazer.pigeon.AudioDeviceKind
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertSame
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class AudioSourceFactoryTest {
    @Test
    fun `list returns mic and silence`() {
        val devices = AudioSourceFactory().list()

        assertEquals(2, devices.size)
        assertEquals("audio:mic", devices[0].id)
        assertEquals(AudioDeviceKind.MIC, devices[0].kind)
        assertEquals("audio:silence", devices[1].id)
        assertEquals(AudioDeviceKind.SILENCE, devices[1].kind)
    }

    @Test
    fun `create builds a MicrophoneSource for audio-mic`() {
        val source = AudioSourceFactory().create("audio:mic")

        assertTrue(source is MicrophoneSource)
    }

    @Test
    fun `create builds a SilenceAudioSource for audio-silence`() {
        val source = AudioSourceFactory().create("audio:silence")

        assertTrue(source is SilenceAudioSource)
    }

    @Test
    fun `create rejects an unknown device id`() {
        assertThrows(IllegalArgumentException::class.java) { AudioSourceFactory().create("audio:unknown") }
    }

    @Test
    fun `list includes USB audio between mic and silence when a USB input device is present`() {
        val devices = AudioSourceFactory(audioInputDevices = { mockk<AudioDeviceInfo>(relaxed = true) }).list()

        assertEquals(3, devices.size)
        assertEquals("audio:mic", devices[0].id)
        assertEquals("audio:usb", devices[1].id)
        assertEquals(AudioDeviceKind.USB_AUDIO, devices[1].kind)
        assertEquals("audio:silence", devices[2].id)
    }

    @Test
    fun `create builds a UsbAudioSource for audio-usb`() {
        val source = AudioSourceFactory(audioInputDevices = { mockk<AudioDeviceInfo>(relaxed = true) }).create("audio:usb")

        assertTrue(source is UsbAudioSource)
    }

    @Test
    fun `AndroidAudioInputDevices returns a TYPE_USB_DEVICE input when attached`() {
        val mic = mockk<AudioDeviceInfo> { every { type } returns AudioDeviceInfo.TYPE_BUILTIN_MIC }
        val usb = mockk<AudioDeviceInfo> { every { type } returns AudioDeviceInfo.TYPE_USB_DEVICE }
        val audioManager =
            mockk<AudioManager> {
                every { getDevices(AudioManager.GET_DEVICES_INPUTS) } returns arrayOf(mic, usb)
            }

        assertSame(usb, AndroidAudioInputDevices(audioManager).usbInputDevice())
    }

    @Test
    fun `AndroidAudioInputDevices returns a TYPE_USB_HEADSET input when attached`() {
        val headset = mockk<AudioDeviceInfo> { every { type } returns AudioDeviceInfo.TYPE_USB_HEADSET }
        val audioManager =
            mockk<AudioManager> {
                every { getDevices(AudioManager.GET_DEVICES_INPUTS) } returns arrayOf(headset)
            }

        assertSame(headset, AndroidAudioInputDevices(audioManager).usbInputDevice())
    }

    @Test
    fun `AndroidAudioInputDevices returns null when no USB audio input is attached`() {
        val mic = mockk<AudioDeviceInfo> { every { type } returns AudioDeviceInfo.TYPE_BUILTIN_MIC }
        val audioManager =
            mockk<AudioManager> {
                every { getDevices(AudioManager.GET_DEVICES_INPUTS) } returns arrayOf(mic)
            }

        assertNull(AndroidAudioInputDevices(audioManager).usbInputDevice())
    }
}
