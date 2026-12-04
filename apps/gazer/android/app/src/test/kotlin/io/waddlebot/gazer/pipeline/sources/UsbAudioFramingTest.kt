package io.waddlebot.gazer.pipeline.sources

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class UsbAudioFramingTest {
    @Test
    fun `20ms of 48kHz stereo PCM16 is 3840 bytes`() {
        assertEquals(3840, UsbAudioFraming.chunkByteSize(sampleRate = 48000, channels = 2))
    }

    @Test
    fun `20ms of 48kHz mono PCM16 is 1920 bytes`() {
        assertEquals(1920, UsbAudioFraming.chunkByteSize(sampleRate = 48000, channels = 1))
    }

    @Test
    fun `a shorter chunk duration scales down proportionally`() {
        assertEquals(1920, UsbAudioFraming.chunkByteSize(sampleRate = 48000, channels = 2, chunkMillis = 10L))
    }

    @Test
    fun `result is never zero even for a very low sample rate`() {
        assertEquals(2, UsbAudioFraming.chunkByteSize(sampleRate = 1, channels = 1, chunkMillis = 20L))
    }
}
